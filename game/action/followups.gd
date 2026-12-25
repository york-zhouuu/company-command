extends "../runtime/work.gd"
## E3 owns delivery cursors, never the content or truth of a perception.
var _authority: Dictionary
var _resources: Dictionary
var _terms: Callable
var _view: Callable
var _reach: Callable
var _successor: Callable
var _subscriptions := {}
var _notices := {}
var _processed := {}
var withdrawals := {}
var _deferred := {}
var _gestures := {}
var _waiting_signal := {}
var cost: Dictionary
var stage_for: Callable
var _listeners := {}

func acknowledge(receipts: Dictionary) -> void:
	for key in receipts:
		_processed[key] = receipts[key].duplicate(true)

func _notify() -> void:
	for address in _listeners.keys():
		var listener: Dictionary = _listeners[address]
		if not listener.permit.current() or not listener.wake.is_valid() or not _subscriptions.has(address):
			_listeners.erase(address)
			continue
		var sub: Dictionary = _subscriptions[address]
		if listener.revision!=sub.revision:
			_listeners.erase(address)
			continue
		var available := personal("take",sub.id,"",sub.role,listener.permit)
		for key in available.get("notices",{}).keys():
			if listener.sent.has(key): continue
			if listener.wake.call(sub.id,sub.revision,key)==true: listener.sent[key] = true


func install(reader, queue, rights: Dictionary, resources: Dictionary, terms: Callable, view: Callable, reach: Callable) -> void:
	bind(reader,queue.bind("E3.followups",self))
	_authority = rights
	_resources = resources
	_terms = terms
	_view = view
	_reach = reach
	_successor = queue.request_round

static func _address(row: Dictionary) -> String:
	return JSON.stringify([row.actor,row.term,row.role,row.id])

func _watch(cut: Dictionary) -> void:
	var valid := {}
	for signed in _authority.subscriptions.call():
		var address := _address(signed)
		valid[address] = true
		var old: Dictionary = _subscriptions.get(address,{})
		if old.get("revision")==signed.revision:
			old.versions = signed.versions
			continue
		_notices.erase(address)
		signed.seen = signed.start
		_subscriptions[address] = signed
	for address in _subscriptions.keys():
		var sub: Dictionary = _subscriptions[address]
		if not valid.has(address) or cut.at>sub.until:
			_subscriptions.erase(address)
			_notices.erase(address)
			continue
		for item in _view.call(sub.actor,sub.term,{"action":sub.id,"versions":sub.versions},sub.seen):
			sub.seen = maxi(sub.seen,item.revision)
			var key := JSON.stringify([item.ref,item.revision])
			_notices.get_or_add(address,{})[key] = {"source":item.ref,"version":item.version,"revision":item.revision,"until":mini(sub.until,item.until-1)}

func personal(op: String, id: String, key, caller: String, permit) -> Dictionary:
	if not permit.current(): return {"status":"obsolete"}
	var actor: String = permit.scope.actor
	var term: int = permit.scope.term
	var address := JSON.stringify([actor,term,caller,id])
	var page: Dictionary = _notices.get(address,{})
	var now: int = facts.cursor().at
	if not _subscriptions.has(address) or _subscriptions[address].until<now: return {"status":"unavailable"}
	if op=="listen":
		if not key is Callable or not key.is_valid(): return {"status":"unavailable"}
		_listeners[address] = {"wake":key,"permit":permit,"revision":_subscriptions[address].revision,"sent":{}}
		_successor.call(true)
		return {"status":"registered","revision":_subscriptions[address].revision}
	var observations: Array = _view.call(actor,term,{"action":id,"versions":_subscriptions[address].versions},_subscriptions[address].start)
	for token in page.keys():
		var note: Dictionary = page[token]
		if note.until<now or (note.has("revision") and not observations.any(func(p):return p.ref==note.source and p.revision==note.revision)):
			page.erase(token)
	if op=="progress": return {"status":"ok","observations":observations}
	if op=="confirm": return {"status":"confirmed" if page.erase(key) else "unknown"}
	if op!="take": return {"status":"unknown"}
	return {"status":"ok","notices":page.duplicate(true)}

static func _new_evidence(proof: Dictionary, at: int) -> bool:
	if proof.has("ref"): return proof.at==at
	return proof.get("parts",[]).any(func(part):return _new_evidence(part,at))

func collect(cut: Dictionary, round_id: int) -> Array:
	_watch(cut)
	var messages := []
	var current := {}
	for item in _authority.events.call():
		if item.until>=cut.at: current[item.key] = item
	withdrawals.clear()
	for key in _processed:
		if not _processed[key] is Dictionary or not _processed[key].has("attempt"): continue
		if not current.has(key) or not _authority.can_finish.call(key,_processed[key].attempt):
			withdrawals[key] = _processed[key].attempt
	for key in _waiting_signal.keys():
		if not current.has(key):
			_resources.cancel_claim.call(key)
			_waiting_signal.erase(key)
	for key in _gestures.keys():
		if not current.has(key): _cancel_signal(key)
	for key in _deferred.keys():
		if not current.has(key): _deferred.erase(key)
	for key in current:
		var item: Dictionary = current[key]
		if _processed.has(key): continue
		if _new_evidence(item.basis,cut.at) and _deferred.get_or_add(key,round_id)==round_id:
			_successor.call(true)
			continue
		match item.op:
			"send": messages.append(key)
			"review":
				var address := _address(item)
				if not _subscriptions.has(address): continue
				var notice := {"until":item.until,"source":item.basis.get("ref","combination" if item.basis.has("parts") else "timer"),"at":item.basis.at,"references":_leaves(item.basis)}
				_notices.get_or_add(address,{})[key] = notice
				_processed[key] = cut.at
			"signal":
				if not _gestures.has(key) and not _waiting_signal.has(key): _request_signal(item,cut)
	_notify()
	return messages

static func _leaves(proof: Dictionary) -> Array:
	if proof.has("ref"): return [proof.ref]
	var refs := []
	for child in proof.get("parts",[]): refs.append_array(_leaves(child))
	return refs

static func _signal_keys(actor: String,rule: Dictionary) -> Array:
	var keys := []
	for name in rule.resources: keys.append([actor,name])
	return preload("../resources/action_methods.gd").demands(keys,rule)

func _wait_for_signal(item: Dictionary,keys: Array) -> void:
	var key: String = item.key
	_waiting_signal[key] = item.duplicate(true)
	_resources.listen.call(key,keys,func():_waiting_signal.erase(key))

func _request_signal(item: Dictionary, cut: Dictionary) -> void:
	var terms: Dictionary = _terms.call(item.kind,item.plan.get("model",""),item.plan.method)
	var rule: Dictionary = terms.signals.get(item.payload.signal,{})
	if rule.is_empty() or cut.at+rule.duration>item.until: return
	var keys := _signal_keys(item.actor,rule)
	var quote: Dictionary = cost.signal.call(item,rule.duration)
	if quote.is_empty(): return
	var job := {"item":item,"rule":rule,"keys":keys,"quote":quote}
	if not _valid(job): return
	_gestures[item.key] = job
	_resources.request.call(item.key,keys,_valid.bind(job),_receive.bind(job),quote)

func _valid(job: Dictionary) -> bool:
	var item: Dictionary = job.item
	if not _authority.events.call().any(func(e):return e.key==item.key and e.basis==item.basis): return false
	var cut: Dictionary = facts.cursor()
	var position: Dictionary = stage_for.call(item.id,item.actor)
	if position.get("step")!=item.payload.step or (position.support and not job.rule.get("while_supporting",false)): return false
	if job.has("lease") and not cost.current.call(item.key): return false
	var state: Dictionary = facts.read(item.actor,["identity","body_limits","stress_limits","pose"],cut).get("facts",{})
	if not state.has("identity") or cut.at>item.until: return false
	if job.rule.has("poses") and state.get("pose") not in job.rule.poses: return false
	if job.rule.get("meaning")=="direction":
		var origin: Dictionary = facts.position(item.actor,cut)
		var target: Dictionary = facts.position(item.plan.slot,cut)
		if origin.status!="ok" or target.status!="ok": return false
		var offset: Vector3 = target.pose.point-origin.pose.point
		if offset.is_zero_approx() or offset.length()>job.rule.range: return false
		job.direction = offset.normalized()
	for limits in ["body_limits","stress_limits"]:
		for effect in state.get(limits,{}).values():
			if effect.get("blocks",[]).any(func(k):return k in job.rule.resources): return false
	return true

func _receive(granted: bool, generation: int, job: Dictionary) -> String:
	var key: String = job.item.key
	if not granted and _gestures.has(key) and _valid(job):
		_wait_for_signal(job.item,job["keys"])
	if not granted or not _gestures.has(key) or not _valid(job) or not cost.hold.call(job.quote):
		_gestures.erase(key)
		return "returned"
	var due: int = facts.cursor().at+job.rule.duration
	var ticket := submit(key,due,{"signal_key":key},result(key).get("generation",0))
	if ticket.status!="scheduled":
		cost.settle.call(key,{})
		_gestures.erase(key)
		return "returned"
	job.lease = generation
	job.began = facts.cursor().at
	return "accepted"

func _release_signal(key: String, job: Dictionary, effect := []) -> void:
	var actual := {}
	actual[job.item.actor] = {"us":clampi(facts.cursor().at-job.began,0,job.rule.duration)}
	cost.settle.call(key,actual,effect)
	_resources.release.call(key,job.lease)

func _cancel_signal(key: String) -> void:
	var job: Dictionary = _gestures[key]
	if job.has("lease"):
		cancel(result(key))
		_release_signal(key,job)
	else: _resources.cancel_claim.call(key)
	_gestures.erase(key)

func prepare(ticket: Dictionary, at: int) -> Dictionary:
	var job: Dictionary = _gestures.get(ticket.id,{})
	if job.is_empty() or not _valid(job): return reject("interrupted")
	var item: Dictionary = job.item
	var rule: Dictionary = job.rule
	var report := {"actor":item.actor,"term":item.term,"action":item.id,"signal":item.payload.signal,
		"version":item.plan.get("revision",1),"step":item.payload.get("step",0),"until":mini(item.until+1,at+rule.ttl)}
	if rule.get("meaning")=="assessment": report.risk = rule.risk
	if rule.get("meaning")=="direction":
		report.slot = item.plan.slot
		report.direction = job.direction
	var draft = facts.begin(ticket.id,item.actor,"gesture",facts.cursor())
	draft.record.expense = item.key
	var detail := {"intensity":rule.get("intensity",1.0),"signal_cue":report}
	if rule.sense=="body":
		var partner: String = item.payload.get("recipient","")
		if partner==item.actor or partner not in item.plan.team: return reject("no_contact")
		var a: Dictionary = facts.position(item.actor,facts.cursor())
		var b: Dictionary = facts.position(partner,facts.cursor())
		if a.status!="ok" or b.status!="ok" or not _reach.call(item.actor,partner,a.pose.point,b.pose.point,rule.radius):
			return reject("no_contact")
		var contact = facts.begin(ticket.id,partner,"touch",facts.cursor())
		contact.feedback(detail,at)
		draft.include(contact)
	else:
		draft.emit_here({rule.sense:{"radius":rule.radius,"data":detail}},at)
	return {"group":draft}

func settled(ticket: Dictionary, receipt: Dictionary) -> void:
	var key: String = ticket.id
	if not _gestures.has(key): return
	_release_signal(key,_gestures[key],receipt.get("effect",[]))
	_gestures.erase(key)
	if receipt.status=="applied": _processed[key] = receipt.at

func capture() -> Dictionary:
	return {"version":1,"subscriptions":_subscriptions.duplicate(true),"notices":_notices.duplicate(true),
		"waiting":_waiting_signal.duplicate(true),"processed":_processed.duplicate(true),"gestures":_gestures.duplicate(true)}

func restore(state: Dictionary) -> bool:
	if state.get("version")!=1: return false
	_subscriptions = state.subscriptions.duplicate(true)
	_notices = state.notices.duplicate(true)
	_processed = state.processed.duplicate(true)
	_gestures = state.gestures.duplicate(true)
	var tickets: Dictionary = clock.pending_work()
	if tickets.size()!=_gestures.size(): return false
	for key in _gestures:
		var job: Dictionary = _gestures[key]
		if tickets.get(key,{}).get("data",{}).get("signal_key")!=key or job.item.key!=key: return false
		var terms: Dictionary = _terms.call(job.item.kind,job.item.plan.get("model",""),job.item.plan.method)
		if terms.get("signals",{}).get(job.item.payload.signal)!=job.rule: return false
		var keys := []
		for name in job.rule.resources: keys.append([job.item.actor,name])
		if job.keys!=preload("../resources/action_methods.gd").demands(keys,job.rule): return false
		if tickets[key].due!=job.began+job.rule.duration or tickets[key].due<=facts.cursor().at: return false
		if not _resources.recover_window.call(key,job.keys,job.lease,{"window":{},"origin":facts.at_time(job.began)}): return false
	for key in state.waiting:
		var item: Dictionary = state.waiting[key]
		if item.key!=key or item.op!="signal" or _gestures.has(key) or _processed.has(key): return false
		var rule: Dictionary = _terms.call(item.kind,item.plan.get("model",""),item.plan.method).get("signals",{}).get(item.payload.signal,{})
		if rule.is_empty(): return false
		_wait_for_signal(item,_signal_keys(item.actor,rule))
	for address in _subscriptions:
		if address!=_address(_subscriptions[address]): return false
	return true

func close() -> void:
	_listeners.clear()
	stage_for = Callable()
	cost = {}
	_authority = {}
	_resources = {}
	_view = Callable()
	_terms = Callable()
	_reach = Callable()
	_successor = Callable()
	facts = null
	clock = null
