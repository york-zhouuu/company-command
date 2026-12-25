extends RefCounted
## A site book belongs to one purpose. Live results are cut-local. The
## saved representation holds semantic work and adoption receipts only.
const Data = preload("../world/contract.gd")
const Track = preload("../world/trajectory.gd")
const Rules = preload("rules.gd")
const Geometry = preload("geometry.gd")
const Attempt = preload("attempt.gd")
var _purpose: String
var _issue: Callable
var _grants
var _probe
var _cursor
var _methods: Dictionary
var _phase := "preparing"
var _jobs := {}
var _history := []
var _latest := {}

func _init(purpose: String, methods: Dictionary, grants, issue: Callable, cursor) -> void:
	_purpose = purpose
	_methods = methods
	_grants = grants
	_issue = issue
	_cursor = cursor

func connect_geometry(clearance: Callable, other: Callable) -> void:
	_probe = Geometry.new(_grants, clearance, other, _purpose)

func phase(name: String) -> void:
	_phase = name
	if name == "closed":
		_probe = null
		_jobs.clear()
		_cursor = null
		_history.clear()
		_issue = Callable()
	elif name == "running":
		var point: Dictionary = _cursor.cursor()
		for key in _jobs.keys():
			var job: Dictionary = _jobs[key]
			# A technical pause can leave a completed interval awaiting the
			# original owner's adoption at this same simulation instant.
			if job.get("reply",{}).get("at",-1) == point.at and job.motion.until >= point.at:
				continue
			if job.at != point.at or job.seq != point.seq or job.motion.until < point.at:
				_latest[key] = job.motion.generation
				_jobs.erase(key)

static func _key(motion: Dictionary) -> String:
	return JSON.stringify([motion.actor, motion.id])

func _valid(motion: Dictionary) -> bool:
	for name in ["id", "actor", "method", "resource", "formation", "authorization"]:
		if not motion.get(name) is String or (motion[name].is_empty() and name != "resource"):
			return false
	if motion.get("version") != Rules.VERSION or not motion.get("generation") is int or motion.generation < 0:
		return false
	if not motion.get("until") is int or not motion.has("direction") or not motion.get("samples") is Array or not Track.valid(motion.samples):
		return false
	if motion.get("from") != motion.samples.front().at or motion.get("to") != motion.samples.back().at:
		return false
	var partners = motion.get("participants", [])
	var paths = motion.get("together", {})
	if not partners is Array or not paths is Dictionary or partners.size() != paths.size() or motion.actor in partners:
		return false
	for id in paths:
		if not id in partners or not paths[id] is Array or not Track.valid(paths[id]):
			return false
	for item in motion.get("cargo", []):
		if not item is Dictionary or not item.get("id") is String or not item.get("local") is Transform3D:
			return false
	return true

# Use the same movement rate, formation and reach as the actual local sweep.
func joint_duration(method: String, formation: String, distance: float, spacing: float) -> int:
	var profile: Dictionary = _methods.get(method,{})
	if profile.is_empty() or formation not in profile.formations or distance > profile.distance or spacing > profile.get("max_spacing",profile.reach):
		return 0
	var time := Rules.duration(profile,{},{"distance":distance,"action_time":profile.get("action_time",0)},[])
	if time.is_empty() or time.back() <= 0:
		return 0
	return ceili(time.back())

func walking(method: String, formation: String, metres: float) -> Dictionary:
	return Rules.walking(_methods.get(method,{}),formation,metres)

func carried_paths(cut: Dictionary,motion: Dictionary) -> Dictionary:
	if _purpose!="sweep" or _phase!="running" or cut!=_cursor.cursor() or motion.from!=cut.at: return {}
	if not _methods.has(motion.method): return {}
	var facts = preload("projection.gd").new(_issue,_grants,cut)
	var party: Dictionary = facts.group(motion,_methods[motion.method])
	return party.get("cargo_paths",{}) if facts.fault=="" else {}

# Reconsidering an existing attempt never grants passage or consumes a ticket.
func reconsider(cut: Dictionary, motion: Dictionary) -> Dictionary:
	if _purpose!="sweep" or _phase!="running" or _cursor.cursor()!=cut or motion.from!=cut.at: return {}
	if not _valid(motion) or not _methods.has(motion.method) or motion.to>motion.until: return {}
	var assessment := _compute(cut,{"motion":motion.duplicate(true)})
	return {"status":assessment.status,"at":assessment.get("at",cut.at),"edges":assessment.get("boundaries",[])}

func preview(cut: Dictionary, motion: Dictionary) -> Dictionary:
	if _purpose!="overlap" or _phase!="running" or _cursor.cursor()!=cut or motion.from!=cut.at: return {}
	if not _valid(motion) or not _methods.has(motion.method) or motion.to>motion.until: return {}
	return _compute(cut,{"motion":motion.duplicate(true)})

func dispatch(cut: Dictionary, motion: Dictionary) -> Dictionary:
	if _phase != "running":
		return {"status": "paused" if _phase == "paused" else "obsolete"}
	if not Data.plain(motion) or not _valid(motion):
		return {"status": "invalid_request"}
	if cut != _cursor.cursor() or motion.from != cut.at or motion.until < motion.to:
		return {"status": "obsolete"}
	if not _methods.has(motion.method):
		return {"status": "missing_basis", "source": "E4"}
	var key := _key(motion)
	if motion.generation <= _latest.get(key, -1):
		return {"status": "obsolete"}
	var job: Dictionary = _jobs.get(key, {})
	if not job.is_empty() and job.motion.generation == motion.generation:
		if job.motion != motion or job.at != cut.at or job.seq != cut.seq:
			return {"status": "invalid_request"}
		if job.has("reply"):
			return job.reply.duplicate(true)
	elif not job.is_empty() and job.motion.generation > motion.generation:
		return {"status": "obsolete"}
	job = {"at": cut.at, "seq": cut.seq, "motion": motion.duplicate(true)}
	_jobs[key] = job
	return _compute(cut, job)

func _compute(cut: Dictionary, job: Dictionary) -> Dictionary:
	var m: Dictionary = job.motion
	var calculator = Attempt.new(_probe, _issue, _grants, _purpose, cut, _methods[m.method])
	var report: Dictionary = calculator.run(m)
	report.merge({"id": m.id, "version": Rules.VERSION, "generation": m.generation, "until": m.until,
		"point": cut.duplicate(), "receiver": "D2" if _purpose == "overlap" else "E3"})
	if report.status == "clear" and report.at != m.to:
		report.status = "boundary"
	if _purpose == "overlap":
		# D2 receives the usable conditions for this claim. The original
		# geometric proof stays here. Redemption uses a fresh physical cut.
		job.proofs = report.get("holds", [])
		job.proofs.append_array(report.get("companions", {}).values())
		report.erase("companions")
		report.erase("holds")
		report.erase("acquire")
		report.erase("footprints")
		report.erase("party_feet")
		report.erase("excluded")
		report.erase("boundaries")
		var windows := []
		for coverage in report.get("coverage", []):
			windows.append({"complete": coverage.uncovered.is_empty(), "from": m.from, "to": report.get("at", m.from)})
		report.coverage = windows
	job.reply = report
	return report.duplicate(true)

func lookup(actor: String, id: String, generation: int, operation: String, reference := "", corrects := "") -> Dictionary:
	var key := JSON.stringify([actor, id])
	var job: Dictionary = _jobs.get(key, {})
	if _phase == "paused":
		return {"status": "paused"}
	if _phase != "running" or job.is_empty() or job.motion.generation != generation:
		return {"status": "obsolete"}
	var cut: Dictionary = _cursor.cursor()
	if operation == "resume":
		if job.at != cut.at or job.seq != cut.seq or job.motion.until < cut.at:
			return {"status": "obsolete"}
		if not job.has("reply") or job.reply.status == "pending":
			return _compute(cut, job)
		return job.reply.duplicate(true)
	if operation == "adopt":
		if reference.is_empty() or not job.has("reply") or job.reply.status == "pending":
			return {"status": "invalid_request"}
		var record := {"reference": reference, "corrects": corrects, "id": id, "actor": actor, "generation": generation,
			"at": job.at, "seq": job.seq, "method": job.motion.method, "revision": _methods[job.motion.method].revision,
			"status": job.reply.status, "through": job.reply.get("at", job.at), "proofs": []}
		var proofs: Array = job.get("proofs", job.reply.get("holds", []) + job.reply.get("companions", {}).values())
		for hold in proofs:
			record.proofs.append({"id": hold.id, "purpose": hold.purpose, "request": hold.request, "resources": hold.resources})
		_history.append(record)
	_latest[key] = generation
	_jobs.erase(key)
	return {"status": "adopted" if operation == "adopt" else "cancelled"}

func history() -> Array:
	return _history.duplicate(true) if _phase == "history" else []

func capture() -> Dictionary:
	var pending := {}
	for key in _jobs:
		var job: Dictionary = _jobs[key].duplicate(true)
		job.erase("reply")
		job.erase("proofs")
		pending[key] = job
	return {"jobs": pending, "records": _history.duplicate(true), "closed": _latest.duplicate()}

func restore(data: Dictionary) -> bool:
	if not data.get("jobs") is Dictionary or not data.get("records") is Array or not data.get("closed") is Dictionary:
		return false
	for key in data.jobs:
		var job = data.jobs[key]
		if not job is Dictionary or not job.get("motion") is Dictionary or not _valid(job.motion) or _key(job.motion) != key:
			return false
		if not job.get("at") is int or not job.get("seq") is int or not _methods.has(job.motion.method):
			return false
	_jobs = data.jobs.duplicate(true)
	_latest = data.closed.duplicate()
	_history = data.records.duplicate(true)
	return true

class Port:
	var _book
	func _init(book) -> void:
		_book = book
	func resume_query(actor: String, id: String, generation: int) -> Dictionary:
		return _book.lookup(actor, id, generation, "resume")
	func cancel(actor: String, id: String, generation: int) -> String:
		return _book.lookup(actor, id, generation, "cancel").status
	func adopt(actor: String, id: String, generation: int, reference: String, corrects := "") -> String:
		return _book.lookup(actor, id, generation, "adopt", reference, corrects).status
	func history() -> Array:
		return _book.history()

class Motion extends Port:
	func _init(book) -> void:
		super(book)
	func joint_duration(method: String, formation: String, distance: float, spacing: float) -> int:
		return _book.joint_duration(method,formation,distance,spacing)

	func walking(method: String, formation: String, metres: float) -> Dictionary:
		return _book.walking(method,formation,metres)

	func radius(method: String) -> float:
		return _book._methods.get(method,{}).get("radius",0.0)

	func carried_paths(cut: Dictionary,motion: Dictionary) -> Dictionary:
		return _book.carried_paths(cut,motion)

	func travel(cut: Dictionary, motion: Dictionary) -> Dictionary:
		return _book.dispatch(cut, motion)

class Assessment extends Port:
	func _init(book) -> void:
		super(book)
	func preview(cut: Dictionary, application: Dictionary) -> Dictionary:
		return _book.preview(cut,application)

	func assess(cut: Dictionary, application: Dictionary) -> Dictionary:
		return _book.dispatch(cut, application)
# Current physical work position. No personal route or remote station facts
# are returned to E3. Its reach check is separately measured by G3.
func work_position(actor: String, station: String, resources: Array, cut: Dictionary) -> bool:
	if _phase!="running" or _cursor.cursor()!=cut:
		return false
	var projection = preload("projection.gd").new(_issue,_grants,cut)
	var ids := [actor]
	if station!="":
		ids.append(station)
	if not projection.load_rows(ids,["placement","passage","support","body_limits","stress_limits"]):
		return false
	var person: Dictionary = projection.rows[actor]
	if not Rules.can_use(person,resources): return false
	if station=="":
		return true
	var site: Dictionary = projection.rows[station]
	return site.get("support",{}).get("active",true) and site.get("passage",{}).get("open",true)
