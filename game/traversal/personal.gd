extends RefCounted
const Deadlines = preload("../core/deadlines.gd")
## This object has no reference, direct or indirect, to a world or site port.
const Data = preload("../world/contract.gd")
const Search = preload("search.gd")
const Rules = preload("rules.gd")
var _actor: String
var _methods: Dictionary
var _jobs := {}
var _records := []
var _phase := "preparing"
var _at := 0

func _init(actor: String, methods: Dictionary) -> void:
	_actor = actor
	_methods = methods.duplicate(true)

func phase(value: String, at: int) -> void:
	_phase = value
	_at = at
	if value == "closed":
		_jobs.clear()
		_records.clear()
	elif value == "running":
		for job in _jobs.values():
			if not Deadlines.through(at,job.req.until):
				_end(job, "obsolete")

func _end(job: Dictionary, reason: String) -> void:
	job.work = {}
	job.reply = {"status": reason, "id": job.req.id, "generation": job.req.generation}

func _valid(req: Dictionary) -> bool:
	return Data.plain(req) and req.get("actor") == _actor and req.get("version") == Rules.VERSION \
		and req.get("id") is String and not req.id.is_empty() and req.get("generation") is int and req.generation >= 0 \
		and req.get("material") is Dictionary and req.material.has("revision") and req.material.get("nodes") is Dictionary \
		and req.get("at") is int and req.get("until") is int and req.until >= req.at and req.get("start") is String \
		and req.get("goal") is String and req.get("party") is Dictionary and req.party.get("method") is String

func estimate(req: Dictionary, budget: int) -> Dictionary:
	if _phase != "running":
		return {"status": "paused" if _phase == "paused" else "obsolete"}
	if not _valid(req) or budget < 1:
		return {"status": "invalid_request"}
	if req.at > _at or not Deadlines.through(_at,req.until):
		return {"status": "obsolete"}
	if not _methods.has(req.party.method):
		return {"status": "missing_basis", "source": "E4"}
	var prior: Dictionary = _jobs.get(req.id, {})
	if not prior.is_empty():
		if req.generation < prior.req.generation:
			return {"status": "obsolete"}
		if prior.req.generation == req.generation:
			return prior.reply.duplicate(true) if prior.req == req else {"status": "invalid_request"}
	var copy := req.duplicate(true)
	var work := Search.begin(copy)
	if work.is_empty():
		return {"status": "invalid_request"}
	_jobs[req.id] = {"req": copy, "work": work, "reply": {}, "page": 0}
	return resume_query(req.id, req.generation, 0, budget)

func resume_query(id: String, generation: int, page: int, budget: int) -> Dictionary:
	var job: Dictionary = _jobs.get(id, {})
	if _phase == "paused":
		return {"status": "paused"}
	if _phase != "running" or job.is_empty() or job.req.generation != generation:
		return {"status": "obsolete"}
	if job.work.is_empty():
		return job.reply.duplicate(true)
	if job.page != page or budget < 1:
		return {"status": "invalid_request"}
	var answer := Search.advance(job.work, job.req, _methods, budget)
	job.page += 1
	answer.merge({"unit":"us","basis_version":job.req.material.revision,"id": id, "version": Rules.VERSION, "generation": generation, "until": job.req.until,
		"at": job.req.at, "accuracy": job.req.material.get("accuracy", "as_reported"), "receiver": "C4"})
	if answer.status == "partial":
		answer.next = job.page
	else:
		job.work = {}
	job.reply = answer.duplicate(true)
	return job.reply.duplicate(true)

func cancel(id: String, generation: int) -> String:
	var job: Dictionary = _jobs.get(id, {})
	if _phase != "running" or job.is_empty() or job.req.generation != generation:
		return "obsolete"
	_end(job, "cancelled")
	return "cancelled"

func adopt(id: String, generation: int, reference: String, corrects := "") -> bool:
	var job: Dictionary = _jobs.get(id, {})
	if _phase != "running" or job.is_empty() or job.req.generation != generation or not job.reply.has("basis") or reference.is_empty():
		return false
	var query: Dictionary = job.req.duplicate(true)
	query.erase("material")
	for item in _records:
		if item.reference == reference:
			return item.get("query")==query and item.reply == job.reply and item.corrects == corrects
	_records.append({"reference":reference,"corrects":corrects,"reply":job.reply.duplicate(true),"adopted":_at,"query":query})
	return true

func adoption(id: String,generation: int,reference: String) -> Dictionary:
	for item in _records:
		if item.reference!=reference or not item.has("adopted"): continue
		if item.reply.id==id and item.reply.generation==generation:
			return {"reference":reference,"adopted":item.adopted,"query":id,"query_generation":generation}
	return {}

func chosen_route(ref: Dictionary, packet: Dictionary, at: int) -> Dictionary:
	if ref.get("actor")!=_actor or ref.get("set") not in ["routes","frontier"]: return {}
	if not ref.get("index") is int or ref.index<0 or packet.get("package")!=ref.get("package"): return {}
	for item in _records:
		if item.reference!=ref.get("reference"): continue
		if not item.get("adopted") is int or item.adopted>at or item.adopted!=ref.get("adopted"): return {}
		if not item.get("query") is Dictionary or not item.get("reply") is Dictionary: return {}
		var req: Dictionary = item.query.duplicate(true)
		req.material = packet.material
		if not _valid(req) or req.at<packet.at or req.at>item.adopted or req.until<at or item.reply.get("basis")!=req.material: return {}
		if req.get("package")!=ref.package or req.get("term")!=ref.get("term"): return {}
		var list: Array = item.reply.get(ref.set,[])
		if ref.index>=list.size(): return {}
		if req.id!=ref.get("query") or req.generation!=ref.get("query_generation") or req.id!=item.reply.get("id") or req.generation!=item.reply.get("generation"): return {}
		if not list[ref.index] is Dictionary: return {}
		var selected := Search.chosen(req,_methods,list[ref.index])
		if ref.set!="routes": selected.erase("exit_zone")
		return selected
	return {}

func history() -> Array:
	return _records.duplicate(true) if _phase == "history" else []

func capture() -> Dictionary:
	return {"jobs": _jobs.duplicate(true), "records": _records.duplicate(true)}

func restore(data: Dictionary) -> bool:
	if not data.get("jobs") is Dictionary or not data.get("records") is Array:
		return false
	for key in data.jobs:
		var job = data.jobs[key]
		if not job is Dictionary or not job.get("req") is Dictionary or not _valid(job.req) or job.req.id != key:
			return false
		if not job.get("work") is Dictionary or not job.get("reply") is Dictionary or not job.get("page") is int:
			return false
		if job.reply.get("status") == "partial" and not job.work.get("open") is Array:
			return false
	_jobs = data.jobs.duplicate(true)
	var references := {}
	for record in data.records:
		if not record is Dictionary or not record.get("reference") is String or references.has(record.reference): return false
		references[record.reference] = true
	_records = data.records.duplicate(true)
	return true

# Only E4 holds the book. C4 cannot move its clock or restore an account.
class Port:
	var _account: WeakRef
	var _current: Callable
	func _init(book, current: Callable) -> void:
		_account = weakref(book)
		_current = current
	func _authorized():
		var book = _account.get_ref()
		if book == null or not _current.is_valid() or _current.call() != book._actor:
			return null
		return book
	func estimate(req: Dictionary, budget: int) -> Dictionary:
		var account = _authorized()
		return account.estimate(req, budget) if account != null else {"status": "obsolete"}
	func resume_query(id: String, generation: int, page: int, budget: int) -> Dictionary:
		var account = _authorized()
		return account.resume_query(id, generation, page, budget) if account != null else {"status": "obsolete"}
	func cancel(id: String, generation: int) -> String:
		var account = _authorized()
		return account.cancel(id, generation) if account != null else "obsolete"
	func adopt(id: String, generation: int, reference: String, corrects := "") -> bool:
		var account = _authorized()
		return account != null and account.adopt(id, generation, reference, corrects)
	func adoption(id: String,generation: int,reference: String) -> Dictionary:
		var account = _authorized()
		return account.adoption(id,generation,reference) if account!=null else {}
	func history() -> Array:
		var account = _authorized()
		return account.history() if account != null else []
