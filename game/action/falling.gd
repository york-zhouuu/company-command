extends RefCounted
## E3. Loss of support initiates motion, not an injury. The trajectory is
## sampled from its original anchor even when other owners split the window.
const Track = preload("../world/trajectory.gd")
const US := 1000000.0
var _facts
var _channel
var _sweep: Callable
var _profiles := {}
var _jobs := {}
var _observed := {}
var _planned := {}
var _waiting := {}
var _blocked := ""
var _fixed := {}

var _mass: Callable

func vehicle_parts(members: Dictionary,mass: Callable) -> void:
	_mass = mass
	_fixed = members.duplicate()

func install(queue, reader, measure: Callable, book, devices: Dictionary) -> void:
	_facts = reader
	_channel = queue.bind("E3.gravity",self)
	_sweep = measure
	_profiles.merge(devices)
	for actor in book.actors:
		_profiles[actor] = book.medical.bodies[book.bindings[actor]]
	queue.before_observation(self)

func next_at() -> int:
	return -1

func collect_due(cut: Dictionary) -> Dictionary:
	if _blocked!="":
		return {"error":_blocked}
	var groups := []
	_waiting.clear()
	for notice in _facts.inbox():
		if (notice.from not in ["H2","H3"] and not (notice.from=="E3" and notice.data.get("type")=="released_support")) or (not _profiles.has(notice.subject) and not _fixed.has(notice.subject)):
			continue
		if _profiles.get(notice.subject,{}).get("device",false) and notice.data.type=="mount_lost" and _facts.read(notice.subject,["placement"]).get("facts",{}).get("placement",{}).has("host"):
			continue
		var draft = _facts.begin(notice.id,notice.subject,"structural_feedback",cut)
		draft.acknowledge(notice.id)
		draft.derive(notice.effect)
		var start: bool = notice.data.type in ["mount_lost","lost_support","support_failed","released_support","acquisition_lost"]
		var actor: String = notice.subject
		if _fixed.has(actor):
			groups.append(draft)
			continue
		var row: Dictionary = draft.read(actor,["placement","mass","carriers","stock","mobility"])
		if notice.data.type=="seat_loss" and row.placement.get("host")==notice.data.basis.mount:
			var where: Dictionary = _facts.position(actor,cut)
			if where.status!="ok": return {"error":"seat_transform"}
			var origin := {"point":where.pose.point,"basis":where.pose.basis}
			draft.set_fact(actor,"placement",origin)
			draft.spatial = {"actor":actor,"target":origin}
			row.placement = origin
			start = true
		if start and not row.placement.has("host") and row.get("carriers",[]).is_empty() and not _jobs.has(actor):
			if not row.has("mass"):
				return {"error":"fall_mass/"+actor}
			_waiting[draft] = {"actor":actor,"at":cut.at,"origin":row.placement,"mass":row.mass+row.get("mobility",{}).get("stock_mass",0.0)*row.get("stock",0),
				"cause":notice.effect,"id":notice.id}
		groups.append(draft)
	return {"groups":groups}

func applied(receipts: Dictionary) -> String:
	for draft in receipts:
		if receipts[draft].status!="applied":
			return "support_receipt"
		if not _waiting.has(draft):
			continue
		var state: Dictionary = _waiting[draft]
		if not _jobs.has(state.actor):
			var ticket: Dictionary = _channel.plan(state.id,0,9223372036854775807,state,true)
			if ticket.status!="scheduled":
				return "support_motion/"+ticket.status
			_jobs[state.actor] = state.id
	_waiting.clear()
	return ""

func _sample(state: Dictionary, at: int) -> Dictionary:
	var sample: Dictionary = state.origin.duplicate(true)
	var dt: float = (at-state.at)/US
	sample.point += Vector3.DOWN*(_profiles[state.actor].gravity*dt*dt/2.0)
	sample.at = at
	return sample

# E4 can ask before this worker receives limit(). Use the same anchor,
# never the previous round's tentative result.
func host_curve(job: Dictionary,begin: int,end: int) -> Dictionary:
	if not _profiles[job.data.actor].get("vehicle",false): return {}
	return {job.data.actor:[_sample(job.data,begin),_sample(job.data,end)]}

func limit(job: Dictionary, begin: int, through: int, _plans: Array) -> int:
	var actor: String = job.data.actor
	var p: Dictionary = _profiles[actor]
	var edge := mini(through,begin+maxi(1,floori(US*sqrt(8.0*p.tolerance/p.gravity))))
	var path := [_sample(job.data,begin),_sample(job.data,edge)]
	var result: Dictionary = _sweep.call({actor:path},begin,edge)
	if result.has("error"):
		_observed[actor] = result
		return begin
	_observed[actor] = result
	path[1] = _sample(job.data,result.at)
	_planned[actor] = path
	return result.at

func reservation_valid(job: Dictionary) -> bool:
	var state: Dictionary = job.data
	return _profiles.has(state.actor) and _jobs.get(state.actor)==job.id and state.get("at") is int and state.at<=job.start and state.get("origin",{}).get("point") is Vector3 and not state.origin.has("host")

func physical_paths(job: Dictionary) -> Dictionary:
	var actor: String = job.data.actor
	return {actor:_planned[actor]} if _planned.has(actor) else {}

func prepare(job: Dictionary, at: int) -> Dictionary:
	var actor: String = job.data.actor
	var interval: Dictionary = _observed[actor]
	if interval.has("error"):
		return {"result":{"status":interval.error}}
	var base: Dictionary = _facts.cursor()
	base.at = job.start
	var draft = _facts.begin(job.id,actor,"fall",base,str(at))
	var path: Array = _planned[actor]
	var row: Dictionary = draft.read(actor,["placement"])
	if row.get("placement")!=Track.placement(path.front()) or not draft.read(actor,["carriers"]).get("carriers",[]).is_empty():
		return {"result":{"status":"supported_elsewhere"}}
	draft.derive(job.data.cause)
	draft.record.release = job.data.id
	draft.movement(actor,path)
	draft.spatial = {"actor":actor,"from":job.start,"to":at,"samples":path}
	var hits: Array = interval.contacts.filter(func(hit): return hit.normal.y>0)
	var mass: float = job.data.mass
	if not hits.is_empty() and _profiles[actor].get("vehicle",false):
		var loads: Dictionary = _mass.call(actor,base)
		if loads.has("error"): return {"result":{"status":loads.error}}
		mass = loads.mass
	for index in hits.size():
		var hit: Dictionary = hits[index].duplicate(true)
		var speed: float = (at-job.data.at)/US*_profiles[actor].gravity
		hit.work = mass*speed*speed*0.5/hits.size()
		var receiver := "E5" if _profiles[actor].get("device",false) else "H4"
		if _profiles[actor].get("vehicle",false):
			receiver = "H3"
			if hit.get("target_kind")=="fixture" and hit.region.has_volume():
				hit.returned = hit.work*_profiles[actor].transmit
				hit.work -= hit.returned
		draft.deliver(receiver,{"type":"impact","basis":hit,"allocation":job.id,"share":index})
	return {"group":draft,"continue":hits.is_empty()}

func settled(job: Dictionary, reply: Dictionary) -> void:
	var actor: String = job.data.actor
	if reply.status=="applied" and _observed[actor].contacts.any(func(hit): return hit.normal.y>0):
		_jobs.erase(actor)
	elif reply.status=="supported_elsewhere":
		_jobs.erase(actor)
	elif reply.status!="applied":
		_blocked = "unresolved_fall/"+reply.status
	_observed.erase(actor)
	_planned.erase(actor)

func departed(ids: Array) -> void:
	for actor in ids:
		if not _jobs.has(actor): continue
		var ticket: Dictionary = _channel.result(_jobs[actor])
		if _channel.cancel(ticket)!="cancelled":
			_blocked = "unresolved_fall/"+actor
			continue
		_jobs.erase(actor)
		_observed.erase(actor)
		_planned.erase(actor)

func capture() -> Dictionary:
	return _jobs.duplicate()

func restore(saved: Dictionary) -> bool:
	for actor in saved:
		if not _profiles.has(actor) or _facts.read(actor,[]).status!="present" or _channel.result(saved[actor]).status!="pending":
			return false
	_jobs = saved.duplicate()
	return true
