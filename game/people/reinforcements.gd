extends RefCounted
## Creation belongs to C2. The medical anchor remains with H4 until admission.
var actors := {}
var _arrivals := {}
var _active := {}
var _reader
var _channel
var _medical: Dictionary
var _activate: Callable
var _qualification: Callable
var vacancies := {}
var missing_medical := false

func install(plan: Dictionary, reserves: Dictionary, reader, queue, medical: Dictionary, activate: Callable, qualification: Callable) -> void:
	actors = plan.actors
	_arrivals = reserves
	_medical = medical
	_activate = activate
	_qualification = qualification
	_reader = reader
	_channel = queue.bind("C2.attendance",self)

func collect() -> void:
	for actor in _arrivals:
		if _active.has(actor): continue
		var entry: Dictionary = _arrivals[actor]
		var ticket: Dictionary = _channel.plan(actor,0,entry.at,entry.body)
		if ticket.status=="scheduled": _active[actor] = "pending"

func unresolved(actor: String, at: int) -> bool:
	if not _arrivals.has(actor): return false
	var result: Dictionary = _channel.result(actor)
	match result.status:
		"pending": return _arrivals[actor].at>at
		"unavailable": return _arrivals[actor].at<=at
		_: return _active.get(actor) is Dictionary and _active[actor].refused==result.status

func prepare(job: Dictionary, at: int) -> Dictionary:
	var data: Dictionary = job.data.duplicate()
	var contribution: Dictionary = _medical.issue.call(job.id,at)
	var state: Dictionary = contribution.injuries
	if not contribution.eligible:
		return {"result":{"status":"unavailable","body":state,"identity":data.identity,"at":at}}
	data.injuries = state
	data.body_limits = contribution.body_limits
	data.erase("skills")
	data.erase("duties")
	data.qualifications = _qualification.call(job.id)
	var draft = _reader.begin(job.id,job.id,"deployment",_reader.cursor())
	draft.create(job.id,data)
	return {"group":draft}

func settled(job: Dictionary, reply: Dictionary) -> void:
	if reply.status in ["applied","unavailable"]:
		_active[job.id] = reply.status
		if reply.status=="applied" and not _activate.call(job.id,_arrivals[job.id].at):
			vacancies[job.id] = {"at":_arrivals[job.id].at,"reason":"appointment_changed"}
	else:
		# The failed world insertion has no body in E2. Keep its original
		# medical anchor in place of the otherwise redundant receipt.
		_active[job.id] = {"refused":reply.status}

func capture() -> Dictionary:
	return {"vacancies":vacancies.duplicate(true),"active":_active.duplicate(true),"actors":actors.duplicate()}

func restore(saved: Dictionary) -> bool:
	if saved.get("actors")!=actors or not saved.get("active") is Dictionary:
		return false
	var waiting: Dictionary = _channel.pending_work()
	if saved.active.size()!=_arrivals.size() or not _arrivals.has_all(waiting.keys()): return false
	var now: int = _reader.cursor().at
	for actor in _arrivals:
		var result: Dictionary = _channel.result(actor)
		var due: int = _arrivals[actor].at
		var record = saved.active.get(actor)
		if result.generation!=1 or not result.status is String: return false
		var presence: String = _reader.read(actor,["identity"]).status
		if record is Dictionary:
			if presence!="absent" or now<due or result.status in ["","absent","pending","applied","unavailable","cancelled"]: return false
			if record.get("refused")!=result.status: return false
			if not _medical.valid.call(actor,null,0): return _missing_medical()
			continue
		if result.status!=record: return false
		if result.status=="applied":
			if presence not in ["present","retired"] or now<due: return false
			continue
		if presence!="absent": return false
		if result.status=="pending":
			if not waiting.has(actor) or result.due!=due or due<=now or waiting[actor].get("continuous")!=false or waiting[actor].get("condition","")!="": return false
			var row: Dictionary = waiting[actor].data
			if row.get("identity")!=actors[actor]: return false
			if row.has("injuries") or row.has("body_limits") or not _medical.valid.call(actor,null,0): return _missing_medical()
		elif result.status=="unavailable":
			if not _medical.valid.call(actor,result.get("body"),due): return _missing_medical()
			if result.get("at")!=due or now<due or result.get("identity")!=actors[actor]: return false
		else: return _missing_medical()
	vacancies = saved.get("vacancies",{}).duplicate(true)
	_active = saved.active.duplicate(true)
	return true

func _missing_medical() -> bool:
	missing_medical = true
	return false
