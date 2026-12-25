extends RefCounted
## Installed once per candidate session. Only G3 owns this object.
const Timeline = preload("timeline.gd")
const Endpoint = preload("endpoint.gd")
const Review = preload("review.gd")
const Data = preload("../world/contract.gd")
const RULES := 1
const PURPOSES := {"B2": "observe", "E4": "clearance", "E3": "sweep", "D2": "overlap"}
var _timeline = Timeline.new()
var _reader
var _phase := "preparing"
var _basis := {}
var _restore := {}
var _live := false
var _ports := []
var _precision := {}
var _hosts: Callable
var _structure: Callable
var _models := {}

static func authorize(scope: Dictionary):
	return {"version": Timeline.VERSION} if scope == {"version": Timeline.VERSION} else null

func install(issue: Callable, _channel, content: Dictionary, _restoring: bool) -> String:
	_reader = issue.call({"version": Timeline.VERSION})
	if _reader == null:
		return "missing_projection"
	if content.get("rules", RULES) != RULES:
		return "unsupported_rules"
	_precision = {"meters": content.get("meters", 0.001), "micros": content.get("micros", 1)}
	if not (_precision.meters is int or _precision.meters is float) or _precision.meters <= 0 or not _precision.micros is int or _precision.micros <= 0:
		return "invalid_precision"
	return ""

func connect_owners(resources: Dictionary) -> String:
	_timeline.regions = resources.opening_regions
	_structure = resources.structure_motion
	var issue: String = _timeline.open(_reader, resources.G6)
	if not issue.is_empty():
		return issue
	_hosts = resources.moving_hosts
	_models = resources.models
	_basis = {"rules": RULES, "projection": Timeline.VERSION, "precision": _precision,
		"catalog": resources.G6.capture()}
	if not _restore.is_empty() and _restore != capture():
		return "incompatible_spatial_basis"
	_restore = {}
	_live = true
	return ""

func capture() -> Dictionary:
	var cut: Dictionary = _timeline.current.point
	return {"basis": _basis.duplicate(true), "at": cut.at, "seq": cut.seq}

func restore(state: Dictionary) -> bool:
	if state.is_empty() or state.get("basis", {}).get("rules") != RULES:
		return false
	_restore = state.duplicate(true)
	return true

func set_phase(phase: String) -> void:
	_phase = phase
	if phase == "finished":
		_revoke()

func synchronize() -> String:
	if not _live:
		return "obsolete"
	return _timeline.advance()

func scope(role: String, approve: Callable, request: Dictionary):
	if not _live or _phase == "finished" or not PURPOSES.has(role) or not approve.is_valid() or not Data.plain(request):
		return null
	var grant = approve.call(request.duplicate(true))
	if not grant is Dictionary or not Endpoint.permitted(grant, PURPOSES[role]):
		return null
	var port = Endpoint.new(self, PURPOSES[role], grant.duplicate(true), approve, request)
	_ports = _ports.filter(func(ref): return ref.get_ref() != null)
	_ports.append(weakref(port))
	return port

func context() -> Dictionary:
	if not _live or _phase == "finished":
		return {}
	return {"phase": _phase, "point": _reader.cursor(), "timeline": _timeline,
		"precision": _precision, "version": RULES,"moving_hosts":_hosts,"structure":_structure,"models":_models}

# Only an opaque local revision crosses into the execution service.
func local_basis(area: AABB, after := -1, previous := "") -> String:
	if not _live:
		return ""
	if not _timeline.current.changed_near(area,after):
		return previous
	return preload("basis.gd").local_scene(_timeline.current,[{"bounds":area}])

func review(point: Dictionary, requests: Array, proposals: Array) -> Dictionary:
	if _phase != "running" or not synchronize().is_empty() or _timeline.current.point != point:
		return {}
	var reached: Dictionary = _structure.call(point,point.at,true)
	if reached.has("error"): return {}
	return Review.new(_timeline.current, _precision, RULES).evaluate(requests, proposals,reached.paths)

func _revoke() -> void:
	for ref in _ports:
		var port = ref.get_ref()
		if port != null:
			port.revoke()
	_ports.clear()

func close() -> void:
	_models = {}
	_live = false
	_hosts = Callable()
	_revoke()
	_timeline.close()
	_reader = null

# E3 gets the first actual contact, never the underlying index or room list.
func body_sweep(paths: Dictionary, begin: int, end: int) -> Dictionary:
	if _phase!="running" or not synchronize().is_empty() or _timeline.current.point.at!=begin:
		return {"error":"missing_motion_cut"}
	var motion: Dictionary = _structure.call(_timeline.current.point,end)
	if motion.has("error"): return motion
	return _timeline.body_sweep(paths,begin,motion.at,_precision.meters,motion.paths)

# E3 may ask about a particular reach. Return no intervening object IDs.
func reachable(actor: String, patient: String, start: Vector3, end: Vector3, reach: float, surface := false) -> bool:
	if _phase!="running" or start.distance_to(end)>reach or not synchronize().is_empty():
		return false
	var view = _timeline.current
	var excluded: Dictionary = view.subtree([actor] if surface else [actor,patient])
	if surface: excluded[patient] = true
	var geometry = preload("geometry.gd")
	if start.is_equal_approx(end):
		return true
	for id in view.nearby(AABB(start,Vector3.ZERO).expand(end).grow(_precision.meters)):
		if excluded.has(id):
			continue
		for piece in view.parts.get(id,[]):
			if "physical" not in piece.shape.uses:
				continue
			var hit: Dictionary = geometry.clip(geometry.sample(piece,0.0),start,end)
			if not hit.is_empty() and hit.enter<1 and hit.exit>0:
				return false
	return true
# An instrument only receives its measured count, never a list of identities.
func device_measure(id: String, cut: Dictionary, pose: Dictionary, spec: Dictionary) -> Dictionary:
	if _phase!="running" or not synchronize().is_empty() or _timeline.current.point!=cut:
		return {}
	var view = _timeline.current
	var radius: float = spec.range
	var count := 0
	var attached: Dictionary = view.subtree([id])
	var origin: Vector3 = pose.point+pose.basis*spec.get("offset",Vector3.ZERO)
	var forward: Vector3 = -pose.basis.z.normalized()
	for target in view.nearby(AABB(origin-Vector3.ONE*radius,Vector3.ONE*radius*2.0)):
		if attached.has(target) or view.rows[target].kind not in spec.kinds:
			continue
		var center: Vector3 = view.bounds[target].get_center()
		if forward.dot(origin.direction_to(center))<spec.get("cosine",-1.0):
			continue
		if reachable(id,target,origin,center,radius):
			count += 1
	return {"value":count}
