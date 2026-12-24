extends RefCounted
## X4. The only ordering decisions here are time and explicit causality.
## Domain choices and disagreements are resolved by the owners, never by queue order.
# Required consequences share a cut. Notifications see only the closed result.
var issue := ""
var _responders := []
var _distributors := []
var _limits := []
var _unsettled := false

func before_observation(worker) -> void:
	_responders.append(worker)

func _respond() -> bool:
	var stages := _distributors+_responders
	var pending := stages.duplicate()
	while not pending.is_empty():
		var worker = pending.pop_front()
		var cut: Dictionary = _world.cursor()
		var batch: Dictionary = worker.distribute(cut) if pending.size()>=_responders.size() else worker.collect_due(cut)
		var groups: Array = batch.get("groups",[])
		if not groups.is_empty():
			var receipts: Dictionary = _world.publish(groups)
			# These workers rebuild pending items from unacknowledged facts.
			# Only confirmed groups advance their local cursors.
			for draft in receipts.keys():
				if receipts[draft].get("deferred",false):
					receipts.erase(draft)
			var problem: String = worker.applied(receipts)
			if _physical_fault():
				_unsettled = true
				return false
			if not problem.is_empty():
				batch.error = problem
			elif _world.cursor().seq == cut.seq:
				batch.error = "no_progress"
		if batch.get("again",false) and not batch.has("error"):
			if _world.cursor().seq==cut.seq:
				batch.error = "no_progress"
			else:
				pending = stages.duplicate()
		if batch.has("error"):
			fault = "required/"+batch.error
			_unsettled = true
			return false
	_unsettled = false
	fault = ""
	return true

var _time_observers := []
var _settled_observers := []
var _optional := []
var _next_observer := 0
var _round_id := 0
var _legacy := false
var _blocked := false
var _deferred := {}
var fault := ""

var _registration := []
var _barriers := {}
var _collect := false

func after_settlement(observer: Callable, name := "", follows := "", final := false) -> void:
	_registration.append({"key":name,"after":follows,"callable":observer,"final":final})

func resolve_observers() -> String:
	var keys := {}
	var follows := {}
	for item in _registration:
		if item.key!="":
			if keys.has(item.key): return "duplicate_observer/"+item.key
			keys[item.key] = item
		if item.after!="":
			if follows.has(item.after): return "ambiguous_observer/"+item.after
			follows[item.after] = item
	for source in follows:
		if not keys.has(source): return "missing_observer/"+source
	for item in _registration:
		if item.after!="": continue
		var entry: Dictionary = item
		while not entry.is_empty():
			_settled_observers.append(entry.callable)
			if entry.final: _barriers[_settled_observers.size()] = true
			entry = follows.get(entry.key,{})
	if _settled_observers.size()!=_registration.size(): return "cyclic_observers"
	_registration.clear()
	return ""

func request_round(successor := false) -> void:
	if not _closed and not _preparing and (successor or not _inside or _barriers.has(_next_observer+1)): _collect = true

func _notify_settled() -> bool:
	while _next_observer < _settled_observers.size():
		fault = _settled_observers[_next_observer].call(_world.cursor(), _round_id)
		if not fault.is_empty():
			_blocked = true
			return false
		_next_observer += 1
		if _barriers.has(_next_observer) and (_collect or _required_now() or not _active(_point).is_empty()):
			_next_observer = 0
			_blocked = false
			return true
	_next_observer = 0
	_blocked = false
	for observer in _optional:
		var reason: String = observer.observe.call(_world.cursor(),_round_id)
		if reason != "": observer.failed.call(reason)
	return true

var _generation := {}
var _jobs := {}
var _last_progress := {}
var _owners := {}
var _world
var _point := 0
var _contacts := {}
var _closed := false
var _inside := false
var _feedback := {}
var _preparing := false
var _run: String

func _init(world, instance: String) -> void:
	_world = world
	_run = instance

func predates_observers() -> bool:
	return _legacy

func on_boundary(observer: Callable) -> void:
	_time_observers.append(observer)

func bind(owner: String, service):
	if _closed or _owners.has(owner):
		issue = "duplicate_work/" + owner
		return null
	_owners[owner] = service
	return Channel.new(self, owner, _run)

class Channel:
	var _agenda: WeakRef
	var _owner: String
	var _instance: String

	func _init(queue, owner: String, instance: String) -> void:
		_agenda = weakref(queue)
		_owner = owner
		_instance = instance

	func plan(id: String, previous: int, due: int, payload: Dictionary, continuous := false, condition := "") -> Dictionary:
		var queue = _agenda.get_ref()
		if queue == null:
			return {"status": "obsolete"}
		return queue.schedule(_owner, id, previous, due, payload, continuous, condition)

	func cancel(ticket: Dictionary) -> String:
		var queue = _agenda.get_ref()
		if queue == null or ticket.get("run") != _instance:
			return "obsolete"
		return queue.cancel(_owner, ticket.id, ticket.generation) if ticket.get("owner") == _owner else "obsolete"

	func wake(ticket: Dictionary, condition: String, source: String) -> int:
		var queue = _agenda.get_ref()
		if queue == null or ticket.get("run") != _instance:
			return 0
		return queue.notify_owner(_owner, ticket, condition, source)

	# The owner keeps the result and its authority. The queue sees only a receipt
	# and the earliest allowed simulation instant, including time left at pause.
	func await_result(id: String, previous: int, condition: String, payload: Dictionary, deadline := -1) -> Dictionary:
		if condition.is_empty(): return {"status":"missing_condition"}
		return plan(id,previous,deadline,payload,false,condition)

	func supply(ticket: Dictionary, condition: String, receipt: String, eligible_at: int) -> String:
		var queue = _agenda.get_ref()
		if queue == null or queue._closed or ticket.get("run") != _instance or ticket.get("owner") != _owner:
			return "obsolete"
		if queue._preparing or not queue._world.running(): return "unavailable"
		var key: String = queue._key(_owner,ticket.id)
		var job: Dictionary = queue._jobs.get(key,{})
		if job.get("generation") != ticket.get("generation") or queue._deferred.has(key): return "obsolete"
		if receipt == "" or condition == "" or job.condition != condition: return "unrelated"
		if job.has("trigger"): return "duplicate" if job.trigger == receipt else "obsolete"
		var edge := maxi(eligible_at,queue._point)
		if job.due >= 0 and edge > job.due: return "late"
		if edge == queue._point and queue._inside and queue._last_progress.get(key) == edge: return "no_progress"
		job.trigger = receipt
		job.due = edge
		return "accepted"

	# Recovery must reconcile missing as well as extra owner work.
	func pending_work() -> Dictionary:
		var queue = _agenda.get_ref()
		var own := {}
		if queue != null:
			for job in queue._jobs.values():
				if job.owner == _owner:
					own[job.id] = job.duplicate(true)
		return own

	func result(id: String) -> Dictionary:
		var queue = _agenda.get_ref()
		if queue == null:
			return {"status": "obsolete"}
		return queue.outcome(_owner, id)

	# A deadline is a request for the next cut. Replacing it requires the observed generation.
	func revise(id: String, previous: int, due: int, payload: Dictionary = {}, earlier := false) -> Dictionary:
		var current := result(id)
		if current.status == "obsolete" or current.get("generation",0) != previous:
			return {"status":"obsolete"}
		if due < 0:
			if current.status == "pending" and cancel(current) != "cancelled": return {"status":"obsolete"}
			return {"status":"cancelled"}
		if current.status == "pending" and (current.due == due or (earlier and current.due < due)):
			return {"status":"scheduled","id":id,"generation":previous,"run":_instance,"owner":_owner}
		return plan(id,previous,due,payload)

	func earlier(id: String, due: int, payload: Dictionary = {}) -> Dictionary:
		return revise(id,result(id).get("generation",0),due,payload,true)

func _key(owner: String, id: String) -> String:
	return JSON.stringify([owner, id])

func schedule(owner: String, id: String, prior: int, due: int, data: Dictionary, continuous: bool, condition: String) -> Dictionary:
	var key := _key(owner, id)
	if _closed or not _owners.has(owner):
		return {"status": "obsolete"}
	if _preparing or _deferred.has(key) or not _world.running() or id.is_empty() or not _world.persistable(data) or (continuous and due <= _point):
		return {"status": "unavailable"}
	if prior != _generation.get(key, 0):
		return {"status": "obsolete"}
	if due < _point and (due != -1 or condition.is_empty()):
		return {"status": "expired"}
	if due == _point and _last_progress.get(key) == _point and _inside:
		return {"status": "no_progress"}
	var generation := prior + 1
	_generation[key] = generation
	_jobs[key] = {"owner": owner, "id": id, "generation": generation, "due": due,
		"start": _point, "data": data.duplicate(true), "continuous": continuous, "condition": condition}
	_feedback.erase(key)
	return {"status": "scheduled", "run": _run, "owner":owner, "id": id, "generation": generation}

func cancel(owner: String, id: String, generation: int) -> String:
	var key := _key(owner, id)
	if _closed or _preparing or _deferred.has(key) or not _world.running() or not _jobs.has(key) or _jobs[key].generation != generation:
		return "obsolete"
	_jobs.erase(key)
	_feedback[key] = {"status": "cancelled", "at": _point, "generation": generation}
	return "cancelled"

# A condition is private to the owning service. There is no global world-event feed.
func notify_owner(owner: String, ticket: Dictionary, condition: String, source: String) -> int:
	if _closed or _preparing or not _world.running() or condition.is_empty() or source.is_empty():
		return 0
	var count := 0
	for key in _jobs:
		var job: Dictionary = _jobs[key]
		if ticket.get("owner") == owner and not job.has("trigger") and not _deferred.has(key) and job.owner == owner and job.id == ticket.id and job.generation == ticket.generation and job.condition == condition and _last_progress.get(key) != _point:
			job.due = _point
			job.trigger = source
			count += 1
	return count

func outcome(owner: String, id: String) -> Dictionary:
	if _closed:
		return {"status": "obsolete"}
	var key := _key(owner, id)
	if _jobs.has(key):
		return {"status": "pending", "owner":owner, "id": id, "due": _jobs[key].due, "generation": _jobs[key].generation, "run": _run}
	var outcome_data: Dictionary = _feedback.get(key, {"status": "absent"}).duplicate(true)
	outcome_data.run = _run
	outcome_data.owner = owner
	outcome_data.id = id
	outcome_data.generation = _generation.get(key,0)
	return outcome_data

func _boundary(ceiling: int) -> int:
	_contacts.clear()
	if _collect or _unsettled or not _deferred.is_empty():
		return _point
	var edge := ceiling
	for worker in _responders:
		var due: int = worker.next_at()
		if due >= 0:
			edge = mini(edge,maxi(_point,due))
	for item in _jobs.values():
		if item.due >= 0:
			edge = mini(edge, item.due)
	if edge == _point or (_world.collective!=null and _world.collective.due(_point)):
		return _point
	var plans := []
	var by_owner := {}
	for job in _jobs.values():
		if job.continuous:
			var plan: Dictionary = job.duplicate(true)
			plans.append(plan)
			by_owner.get_or_add(job.owner,[]).append(plan)
	# A shorter common window changes every participating curve. Only
	# contributions based on the final interval can be published together.
	while edge > _point:
		var through := edge
		for job in plans:
			var stop: int = _owners[job.owner].limit(job, _point, through, by_owner[job.owner])
			if stop >= _point and stop <= through:
				edge = mini(edge, stop)
			if stop == _point:
				_contacts[_key(job.owner, job.id)] = true
		if edge!=through: continue
		for constrain in _limits:
			var window: Dictionary = constrain.call(_world.cursor(),through)
			if window.has("error"):
				fault = "limit/"+window.error
				return _point
			edge = mini(edge,window.edge)
		if edge!=through: continue
		if _world.collective!=null and edge>_point:
			var moving = {}
			for item in plans:
				var owner = _owners[item.owner]
				if owner.has_method("physical_paths"):
					moving.merge(owner.physical_paths(item))
			edge = mini(edge,_world.collective.limit(_world.cursor(),edge,moving))
		if edge == through:
			break
	return edge

func _active(at: int) -> Array:
	if not _deferred.is_empty():
		return _deferred.keys()
	var ready := []
	for key in _jobs.keys():
		var work: Dictionary = _jobs[key]
		if work.due == at or _contacts.has(key) or (work.continuous and work.start < at):
			ready.append(key)
	return ready

func _round(at: int, keys: Array) -> void:
	_preparing = true
	var drafted := {}
	var pending := {}
	var groups := []
	for key in keys:
		var job: Dictionary = _jobs[key]
		pending[key] = job
		_jobs.erase(key)
		_last_progress[key] = at
	# All preparations see the same cut. The owners only propose differences.
	for key in keys:
		var job: Dictionary = pending[key]
		var plan: Dictionary
		if _deferred.has(key):
			plan = _deferred[key]
			_deferred.erase(key)
		else:
			plan = _owners[job.owner].prepare(job.duplicate(true), at)
		drafted[key] = plan
		if plan.has("group"):
			groups.append(plan.group)
	var receipts: Dictionary = _world.publish(groups)
	# Reserve every unfinished ticket before settlement callbacks can plan
	# successors. Keep the exact proposal, including the original travel span.
	for key in keys:
		var plan: Dictionary = drafted[key]
		# Read-only conclusions can also depend on the final placement.
		var pending_world: bool = plan.has("group") and receipts[plan.group].get("deferred",false)
		if pending_world or (plan.get("after_physics",false) and _physical_fault()):
			_deferred[key] = plan
			_jobs[key] = pending[key]
	_preparing = false
	for key in keys:
		if _deferred.has(key):
			continue
		var job: Dictionary = pending[key]
		var plan: Dictionary = drafted[key]
		var reply: Dictionary = plan.get("result", {})
		if plan.has("group"):
			reply = receipts[plan.group]
		var worker = _owners[job.owner]
		if worker.has_method("settled"):
			worker.settled(job, reply)
		if _generation[key] == job.generation:
			if plan.get("continue", false) and reply.get("status") == "applied" and job.due > at and job.start < at:
				job.start = at
				_jobs[key] = job
			else:
				_feedback[key] = reply.duplicate(true)
				_feedback[key].generation = job.generation

func _physical_fault() -> bool:
	if _world.collective==null or _world.collective.fault.is_empty():
		return false
	fault = "physical/"+_world.collective.fault
	return true

func advance(end: int, budget := 0) -> void:
	if _inside or _closed or end < _point:
		return
	if _world.collective != null and not _world.collective.fault.is_empty():
		if not _world.collective.retry():
			return
		fault = ""
	_inside = true
	if _blocked and not _notify_settled():
		_inside = false
		return
	var consumed := 0
	while true:
		if fault.begins_with("limit/"): fault = ""
		var edge := _boundary(end)
		if fault.begins_with("limit/") or _physical_fault():
			break
		if edge > _point:
			_last_progress.clear()
		_point = edge
		var before: Dictionary = _world.cursor()
		_world.open_boundary(edge)
		if _deferred.is_empty():
			for observer in _time_observers:
				observer.call(edge)
		var keys := _active(edge)
		var requested := _collect
		_collect = false
		var publish = not keys.is_empty() or (_world.collective!=null and _world.collective.due(edge))
		if publish:
			_round(edge, keys)
		var required := _unsettled
		for worker in _responders:
			var due: int = worker.next_at()
			required = required or (due >= 0 and due <= edge)
		publish = publish or required
		_contacts.clear()
		if (publish or requested) and _active(edge).is_empty() and not _physical_fault() and not _respond():
			_world.finish_boundary()
			break
		_world.finish_boundary()
		if _physical_fault():
			break
		if (publish or requested) and _active(edge).is_empty() and not _required_now():
			_round_id += 1
			if not _notify_settled():
				break
		consumed += 1
		if _collect: continue
		if _required_now():
			if keys.is_empty() and _world.cursor().seq == before.seq and _active(_point).is_empty():
				fault = "required/no_progress"
				_unsettled = true
				break
			continue
		if budget > 0 and consumed >= budget and _active(_point).is_empty():
			break
		if _point == end and _active(end).is_empty() and (_world.collective==null or not _world.collective.due(end)):
			break
	_inside = false

func _required_now() -> bool:
	if _world.collective != null and _world.collective.due(_point): return true
	for worker in _responders:
		var due: int = worker.next_at()
		if due >= 0 and due <= _point: return true
	return false

func public_boundary() -> bool:
	return not _collect and not _inside and not _closed and fault.is_empty() and _deferred.is_empty() and not _unsettled and not _blocked and not _required_now() and _active(_point).is_empty()

func capture() -> Dictionary:
	if not public_boundary():
		return {}
	return {"round": _round_id, "at": _point, "generation": _generation.duplicate(), "jobs": _jobs.duplicate(true),
		"results": _feedback.duplicate(true), "progress": _last_progress.duplicate()}

func recover(saved: Dictionary, at: int, legacy := false) -> bool:
	if saved.get("at") != at:
		return false
	for field in ["generation", "jobs", "results", "progress"]:
		if not saved.get(field) is Dictionary:
			return false
	for key in saved.jobs:
		var job: Dictionary = saved.jobs[key]
		if not job.get("owner") is String or not job.get("id") is String or key != _key(job.owner,job.id) or not job.get("data") is Dictionary:
			return false
		if not _owners.has(job.owner) or job.generation != saved.generation.get(key) or job.start > at:
			return false
		if job.due == -1 and job.get("condition","") == "": return false
		if job.due != -1 and job.due < at:
			return false
	for key in saved.results:
		var receipt: Dictionary = saved.results[key]
		if saved.jobs.has(key) or not saved.generation.has(key): return false
		if receipt.get("generation")!=saved.generation[key]: return false
	_round_id = saved.get("round", 0)
	_legacy = not saved.has("round")
	_point = at
	_generation = saved.generation.duplicate()
	_jobs = saved.jobs.duplicate(true)
	if legacy:
		for pending in _jobs.values():
			var issuer = _owners[pending.owner]
			if issuer.has_method("import_origin") and not issuer.import_origin(pending.data):
				return false
	_feedback = saved.results.duplicate(true)
	_last_progress = saved.progress.duplicate()
	return true

func close() -> void:
	_closed = true
	_time_observers.clear()
	_settled_observers.clear()
	_registration.clear()
	_optional.clear()
	_responders.clear()
	_limits.clear()
	_distributors.clear()
	_owners.clear()
	_jobs.clear()
	_feedback.clear()
	_deferred.clear()
	_world = null

func attach(driver) -> void:
	_world = driver

func scope(owner: String):
	return WorkScope.new(self,owner)

class WorkScope:
	# Work identifiers are local to the named owner. Never expose peer histories.
	static func matches(name: String,entries: Dictionary,generations: Dictionary,jobs: Dictionary,results: Dictionary) -> bool:
		var prefix := JSON.stringify([name]).trim_suffix("]")+","
		for table in [generations,jobs,results]:
			for key in table:
				if not key is String or not key.begins_with(prefix): continue
				var parts = JSON.parse_string(key)
				if not parts is Array or parts.size()!=2 or not entries.has(parts[1]): return false
		for id in entries:
			var key := JSON.stringify([name,id])
			var claim: Dictionary = entries[id]
			if generations.get(key)!=claim.generation: return false
			if jobs.has(key):
				var job: Dictionary = jobs[key]
				if results.has(key) or job.due!=claim.at or job.data!=claim.payload: return false
			else:
				var receipt: Dictionary = results.get(key,{})
				if receipt.get("at")!=claim.at or receipt.get("generation")!=claim.generation: return false
		return true

	func stamp() -> Dictionary:
		var source = _ref.get_ref()
		if source==null or source._closed or source._world==null: return {}
		var cut: Dictionary = source._world.cursor()
		return {"seq":cut.seq,"at":cut.at}

	func matches_work(name: String,entries: Dictionary) -> bool:
		var source = _ref.get_ref()
		if name.get_slice(".",0)!=_owner or source==null or source._closed: return false
		return matches(name,entries,source._generation,source._jobs,source._feedback)

	func pending(name: String) -> Dictionary:
		var result := {}
		if name.get_slice(".",0)!=_owner: return result
		var source = _ref.get_ref()
		if source == null or source._closed: return result
		for job in source._jobs.values():
			if job.owner==name: result[job.id] = job.duplicate(true)
		return result

	var _owner: String
	var _ref: WeakRef

	func _init(source, owner: String) -> void:
		_ref = weakref(source)
		_owner = owner

	func bind(name: String, worker):
		var source = _ref.get_ref()
		if source == null or source._closed: return null
		if name.get_slice(".",0) != _owner:
			source.issue = "foreign_work/" + name
			return null
		return source.bind(name,worker)

	func on_boundary(observer: Callable) -> void:
		_ref.get_ref().on_boundary(observer)

	func after_settlement(observer: Callable, name := "", follows := "", final := false) -> void:
		var key := "" if name=="" else _owner+"."+name
		_ref.get_ref().after_settlement(observer,key,follows,final)

	func request_round(successor := false) -> void:
		var source = _ref.get_ref()
		if source!=null: source.request_round(successor)

	func optional_observer(observer: Callable, failed: Callable) -> void:
		var source = _ref.get_ref()
		if source != null and not source._closed:
			source._optional.append({"observe":observer,"failed":failed})

	func bound_interval(operation: Callable) -> void:
		_ref.get_ref()._limits.append(operation)

	func before_reception(worker) -> void:
		_ref.get_ref()._distributors.append(worker)

	func before_observation(worker) -> void:
		_ref.get_ref().before_observation(worker)

	func public_boundary() -> bool:
		var source = _ref.get_ref()
		return source != null and source.public_boundary()
