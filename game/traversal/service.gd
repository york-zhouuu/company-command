extends RefCounted
const Rules = preload("rules.gd")
const Personal = preload("personal.gd")
const Site = preload("site.gd")
const Data = preload("../world/contract.gd")
var _grants
var _cursor
var _clearance: Callable
var _profiles := {}
var _personal := {}
var _motion
var _assessment
var _phase := "preparing"

func _init(grants) -> void:
	_grants = grants

func install(issue: Callable, _channel, content: Dictionary, _restoring: bool) -> String:
	var problem := Rules.configure(content)
	if not problem.is_empty():
		return problem
	_profiles = content.get("methods", {}).duplicate(true)
	_cursor = _grants.acquire(issue, "facts", {"ids": [], "version": 3})
	if _cursor == null:
		return "missing_projection"
	_grants.close()
	_motion = Site.new("sweep", _profiles, _grants, issue, _cursor)
	_assessment = Site.new("overlap", _profiles, _grants, issue, _cursor)
	return ""

func connect_owners(resources: Dictionary) -> String:
	_clearance = resources.get("G3", Callable())
	if not _clearance.is_valid():
		return "missing_clearance"
	return ""

func personal(actor: String, current: Callable):
	var account = _account(actor)
	return Personal.Port.new(account,current) if account != null else null

func _account(actor: String):
	if actor.is_empty() or _phase in ["finished", "closed"]:
		return null
	if not _personal.has(actor):
		_personal[actor] = Personal.new(actor, _profiles)
		_personal[actor].phase(_phase, _cursor.cursor().at)
	return _personal[actor]

func chosen_route(ref: Dictionary,packet: Dictionary,at: int) -> Dictionary:
	var account = _personal.get(ref.get("actor"))
	if account==null: return {}
	return account.chosen_route(ref,packet,at)

func bind_motion(sweep: Callable):
	_motion.connect_geometry(_clearance, sweep)
	return Site.Motion.new(_motion)

func bind_assessment(overlap: Callable):
	_assessment.connect_geometry(_clearance, overlap)
	return Site.Assessment.new(_assessment)

func update_time(at: int) -> void:
	for account in _personal.values():
		account.phase(_phase, at)

func set_phase(name: String) -> void:
	_phase = name
	var at: int = _cursor.cursor().get("at", 0)
	update_time(at)
	_motion.phase(name)
	_assessment.phase(name)

func capture() -> Dictionary:
	var point: Dictionary = _cursor.cursor()
	var books := {}
	for actor in _personal:
		books[actor] = _personal[actor].capture()
	return {"version": Rules.VERSION, "profiles": _profiles.duplicate(true), "at": point.at, "seq": point.seq,
		"personal": books, "travel": _motion.capture(), "assess": _assessment.capture()}

func restore(saved: Dictionary) -> bool:
	var point: Dictionary = _cursor.cursor()
	if not Data.plain(saved) or saved.get("version") != Rules.VERSION or saved.get("profiles") != _profiles:
		return false
	if saved.get("at") != point.at or saved.get("seq") != point.seq or not saved.get("personal") is Dictionary:
		return false
	for actor in saved.personal:
		if not actor is String or actor.is_empty() or not saved.personal[actor] is Dictionary or not _account(actor).restore(saved.personal[actor]):
			return false
	return saved.get("travel") is Dictionary and saved.get("assess") is Dictionary and _motion.restore(saved.travel) and _assessment.restore(saved.assess)

func close() -> void:
	if _motion != null:
		set_phase("closed")
		_cursor.revoke()
	_personal.clear()
	_clearance = Callable()
	_grants.close()
func work_position(actor: String, station: String, resources: Array, cut: Dictionary) -> bool:
	return _assessment.work_position(actor,station,resources,cut)

# Physical vehicle movement uses actual geometry, never a personal map.
# Re-measure on every accepted interval and include attached bodies.
func vehicle_motion(paths: Dictionary,start: int,through: int,direction: Vector3,method: Dictionary,sweep: Callable) -> int:
	if _phase!="running" or _cursor.cursor().at!=start or through<=start: return start
	var group := {}
	for id in paths:
		var samples := preload("../world/trajectory.gd").section(paths[id],start,through)
		if samples.is_empty(): return start
		var delta: Vector3 = samples.back().point-samples.front().point
		if delta.length()>method.speed*(through-start)/1000000.0+method.tolerance: return start
		if delta.dot(direction)<0: return start
		group[id] = samples
	var report: Dictionary = sweep.call(group,start,through)
	if report.has("error"): return start
	return through if report.contacts.is_empty() else maxi(start,report.at-1)
