extends RefCounted
## E1 binds C2 attendance, G6 revisions and E2 projections at one cut.
const Catalog = preload("../resources/sensory_catalog.gd")
const Attendance = preload("../people/attendance.gd")
const View = preload("../world/sensory_view.gd")
const Limits = preload("../people/sensory_limits.gd")
var _catalog = Catalog.new()
var _roster = Attendance.new()
var _world
var _geometry
var _view
var _grants := {}
var _last := 0
var _ambient := {}

func open(world, content: Dictionary) -> String:
	_world = world
	var modules: Dictionary = content.get("modules", {})
	var error: String = _catalog.load_content(modules.get("G6", {}).get("sensory", {}))
	if not error.is_empty():
		return "G6/" + error
	error = _roster.configure(modules.get("C2", {}))
	if not error.is_empty():
		return "C2/" + error
	_ambient = modules.get("E1", {}).get("ambient", {}).duplicate(true)
	_ambient.media = []
	_view = View.new(world, _catalog, content.get("equipment", {}), _ambient, content.entities.get("E1", {}).keys())
	return ""

func bind_geometry(geometry) -> String:
	_geometry = geometry
	return refresh()

func _surface_issue(row: Dictionary) -> String:
	if _catalog.revision.is_empty() or not row.get("present", false) or not row.has("geometry"):
		return ""
	var parts: Dictionary = _geometry.resolve(row.geometry, row.get("pose", ""))
	if parts.status != "ok":
		return "G6/" + parts.status
	for shape in parts.parts:
		for sense in ["light", "sound", "vibration"]:
			if sense in shape.uses and _catalog.surface(row.geometry, shape.id, sense, false).is_empty():
				return "G6/missing_medium/" + row.geometry.id + "/" + shape.id
	return ""

func refresh() -> String:
	var head: Dictionary = _world.cursor()
	for seq in range(_last + 1, head.seq + 1):
		var event: Dictionary = _world.entry(seq)
		if event.is_empty():
			return "E2/missing_basis"
		for actor in event.patch:
			var row: Dictionary = _world.row_at(actor, {"run": head.run, "seq": seq, "at": event.at})
			if event.patch[actor].has("geometry") or event.patch[actor].has("pose"):
				var issue := _surface_issue(row)
				if not issue.is_empty():
					return issue
			if row.get("kind") != "person":
				continue
			if not row.get("present", false) or Limits.resolve(row).dead:
				_grants.erase(actor)
				continue
			var key: String = _roster.profile_for(row)
			var p: Dictionary = _catalog.profile(key)
			if key.is_empty() or p.is_empty():
				return "C2/G6/missing_sensory_profile/" + actor
			if _grants.has(actor) and _grants[actor].key != key:
				return "C2/changed_attendance"
			if not p.eyes.has(row.pose):
				return "E3/G6/unknown_pose/" + row.pose
			for field in ["brightness", "noise", "extinction"]:
				var value = _ambient.get(field)
				if not (value is float or value is int) or value < 0 or not is_finite(value):
					return "E1/ambient/" + field
			if not _grants.has(actor):
				_grants[actor] = {"since": event.at, "seq": seq, "key": key, "profile": p, "revision": _catalog.revision}
		_last = seq
	return ""

func attendance() -> Dictionary:
	return _grants.duplicate(true)

func profile(actor: String) -> Dictionary:
	return _grants.get(actor, {}).get("profile", {}).duplicate(true)

func conditions(actor: String, point: Dictionary) -> Dictionary:
	if not _grants.has(actor) or point.at < _grants[actor].since or point.seq < _grants[actor].seq:
		return {"status": "forbidden"}
	return _view.conditions(actor, point, _grants[actor].profile)

func windows(actor: String, start: Dictionary, end: Dictionary) -> Array:
	if not _world.interval(start, end) or not _grants.has(actor) or start.seq < _grants[actor].seq:
		return []
	var spans := []
	var left := start
	for seq in range(start.seq + 1, end.seq + 1):
		var event: Dictionary = _world.entry(seq)
		if event.is_empty():
			return []
		var next := {"run": end.run, "at": event.at, "seq": seq}
		spans.append([left, next])
		left = next
	spans.append([left, end])
	return spans

func approve(request: Dictionary):
	var actor: String = request.get("actor", "")
	if not _grants.has(actor):
		return null
	var grant: Dictionary = _grants[actor]
	var p: Dictionary = grant.profile
	var now := conditions(actor, request.get("basis", _world.cursor()))
	if now.status != "ok" or now.dead or now.eye == null:
		return null
	return {"observer": actor, "since": grant.since, "range": p.range, "precision": p.precision,
		"senses": Catalog.SENSES.duplicate(), "discovery": ["light"] if request.has("basis") else [],
		"observation": {"light": {} if not request.has("basis") else {"direction": now.focus.get("direction", Vector3.FORWARD),
			"half_angle": p.half_angle, "offset": now.eye}}}

func observe(reader, request: Dictionary, issue: Callable) -> Dictionary:
	var response: Dictionary = issue.call(reader, request)
	if response.status == "ok":
		response.port = SamplePort.new(response.port, _view, request.sense)
	return response

func light_at(actor: String, point: Dictionary) -> Dictionary:
	var pose := conditions(actor, point)
	if pose.status != "ok" or pose.eye == null:
		return {}
	return {"direction": pose.focus.get("direction", Vector3.FORWARD),
		"half_angle": _grants[actor].profile.half_angle, "offset": pose.eye}

class SamplePort:
	var _endpoint
	var _view
	var _sense: String

	func _init(endpoint, projection, sense: String) -> void:
		_endpoint = endpoint
		_view = projection
		_sense = sense

	func observe(request: Dictionary) -> Dictionary:
		return _view.decorate(_endpoint.observe(request), _sense)

	func resume_request(id: String, offset: int) -> Dictionary:
		return _view.decorate(_endpoint.resume_request(id, offset), _sense)

	func cancel(id: String) -> String:
		return _endpoint.cancel(id)

	func revoke() -> void:
		_endpoint.revoke()

func close() -> void:
	_grants.clear()
	_world = null
	_view = null
	_geometry = null
