extends RefCounted
## Convert a bounded attempt into a set of transient spans. Times in a
## proposed curve describe that attempt only, never future E2 facts.
const Space = preload("index.gd")
const Span = preload("span.gd")
const Motion = preload("motion.gd")
const Track = preload("../world/trajectory.gd")
const Catalog = preload("../resources/geometry_catalog.gd")

var _grant: Dictionary
var _precision: Dictionary
var _center: Vector3
var _from: int
var _to: int
var _actor: String
var _roots := []
var _ignore := {}
var _tracks := {}
var _rivals := {}
var _payloads := []
var _motion
var _measurement_radius := 0.0
var _issue := ""

func _init(grant: Dictionary, precision: Dictionary) -> void:
	_grant = grant
	_precision = precision
	_actor = grant.actor

func _authorized(id: String) -> bool:
	return id == _actor or id in _grant.get("subjects", [])

func _add_path(view, id: String, samples: Array, basis_at: int, competing: bool) -> String:
	if not _authorized(id):
		return "forbidden"
	if _tracks.has(id) or not Track.valid(samples) or not view.rows.has(id):
		return "invalid_request"
	var row: Dictionary = view.rows[id]
	if samples.front().get("host", "") != row.placement.get("host", ""):
		return "invalid_request"
	if samples.front().at < basis_at or samples.back().at > _grant.until:
		return "forbidden"
	for knot in samples:
		if not Catalog.rigid(knot.get("basis", Basis.IDENTITY)) or not knot.get("pose", "") is String:
			return "invalid_request"
	if competing:
		_rivals[id] = true
	elif not id in _roots:
		_roots.append(id)
	_tracks[id] = samples
	return ""

func _setup(view, op: String, req: Dictionary) -> String:
	var cut: int = req.point.at
	var anchor: Array = view.chain(_actor, {}, cut, cut)
	if anchor.is_empty():
		return "obsolete"
	_center = Space.transform(anchor, 0).origin
	_from = cut
	_to = cut
	for id in req.get("exclude", []):
		_ignore[id] = true
	if not req.get("participants", []) is Array or not req.get("payloads", []) is Array:
		return "invalid_request"
	_roots = [_actor]
	for id in req.get("participants", []):
		if not id is String or not _authorized(id) or not view.rows.has(id):
			return "forbidden"
		if not id in _roots:
			_roots.append(id)
	_payloads = req.get("payloads", [])
	if req.has("samples"):
		if not req.samples is Array:
			return "invalid_request"
		var issue := _add_path(view, _actor, req.samples, cut, false)
		if not issue.is_empty():
			return issue
		_from = req.samples.front().at
		_to = req.samples.back().at
	elif op == "sweep":
		return "invalid_request"
	elif op == "overlap":
		if not req.get("from", cut) is int or not req.get("to", cut) is int:
			return "invalid_request"
		_from = req.get("from", cut)
		_to = req.get("to", _from)
	if _from < cut or _to < _from or _to > _grant.until:
		return "forbidden"
	for key in ["together", "others"]:
		var group = req.get(key, {})
		if not group is Dictionary:
			return "invalid_request"
		for id in group:
			if not id is String or not group[id] is Array:
				return "invalid_request"
			var issue := _add_path(view, id, group[id], cut, key == "others")
			if not issue.is_empty():
				return issue
			if key == "others" and id in _roots:
				return "invalid_request"
	var probe := {}
	if op == "clearance":
		probe = {"step": req.get("step", 0.25), "distance": req.get("distance", minf(3.0, _grant.radius * 0.25)),
			"sections": req.get("sections", [Vector3.ZERO])}
		if not _positive(probe.step) or not _positive(probe.distance) or not probe.sections is Array or probe.sections.is_empty():
			return "invalid_request"
		if req.has("assistance"):
			var contact: Dictionary = req.assistance
			if not contact.get("helpers") is Array or contact.get("patient") not in _roots or not _positive(contact.get("reach")): return "invalid_request"
			if not contact.get("origin") is Vector3 or not contact.get("contact") is Vector3: return "invalid_request"
			for helper in contact.helpers:
				if helper not in _roots: return "forbidden"
			probe.assistance = contact
		_measurement_radius = probe.distance
		for offset in probe.sections:
			if not offset is Vector3:
				return "invalid_request"
			if probe.distance + offset.length() > _grant.radius:
				return "forbidden"
	_motion = Motion.new(_precision, probe)
	return ""

static func _positive(v) -> bool:
	return (v is int or v is float) and v > 0

func _allowed_volume(box: AABB) -> bool:
	box = box.grow(_measurement_radius)
	for i in 8:
		if box.get_endpoint(i).distance_to(_center) > _grant.radius + _precision.meters:
			return false
	return true

func _payload(view, spec: Dictionary, links: Array) -> Array:
	if not spec.get("geometry") is Dictionary or not spec.get("pose", "") is String:
		_issue = "invalid_request"
		return []
	var local = spec.get("local", Transform3D.IDENTITY)
	if not local is Transform3D or not Catalog.rigid(local.basis):
		_issue = "invalid_request"
		return []
	if not spec.geometry in _grant.get("geometries", []):
		_issue = "forbidden"
		return []
	var result: Dictionary = view.forms(_actor, spec.geometry, spec.get("pose", ""), links + [[local, local]])
	if result.status != "ok":
		_issue = "missing_basis"
		return []
	for piece in result.parts:
		if not _allowed_volume(piece.box):
			_issue = "forbidden"
	return result.parts

# A reservation shape exists only in its declared time window. Pairwise
# overlaps outside the shared window are deliberately absent.
func _reservations(view, claims: Array) -> Dictionary:
	var sets := []
	var windows := []
	for spec in claims:
		if not spec is Dictionary or not spec.get("from") is int or not spec.get("to") is int or spec.to < spec.from:
			return {"status": "invalid_request"}
		if spec.from < _from or spec.to > _to:
			return {"status": "forbidden"}
		var parts := _payload(view, spec, [])
		if not _issue.is_empty():
			return {"status": _issue}
		var number := sets.size()
		for piece in parts:
			piece.entity = "claim/" + str(number)
		var span = Span.new(view, {}, spec.from, spec.to)
		var ignore := _ignore.duplicate()
		ignore.merge(view.subtree(_roots))
		_motion.scan(span, [], ignore, {}, parts)
		for i in number:
			var start := maxi(claims[i].from, spec.from)
			var end := mini(claims[i].to, spec.to)
			var window := {"a": i, "b": number, "from": start, "to": end, "disjoint": start > end}
			windows.append(window)
			if start > end:
				continue
			var common = Span.new(view, {}, start, end)
			for a in parts:
				for b in sets[i]:
					if "physical" in a.shape.uses and "physical" in b.shape.uses:
						var measured: Dictionary = _motion.pair(common, a, b, true, true)
						if not measured.is_empty() and measured.minimum < window.get("gap", INF):
							window.gap = measured.minimum
							window.at = measured.at
		sets.append(parts)
	var result: Dictionary = _motion.result(_from)
	result.windows = windows
	return result

# Only the world-side query sees other scheduled bodies. The caller's
# own party always uses the submitted curve, including shortened prefixes.
func _concurrent(view,provider: Callable) -> Dictionary:
	var hosts := {}
	var ground := {}
	if _from==_to: return {"hosts":hosts,"ground":ground}
	var live: Dictionary = provider.call(view.point,_to)
	if live.has("error"): return live
	for id in live.paths:
		if _tracks.has(id): continue
		var segment := Track.section(live.paths[id],_from,_to)
		if not Track.valid(segment): return {"error":"motion_interval"}
		if live.ground.has(id): ground[id] = segment
		else: hosts[id] = segment
	var paths := hosts.duplicate()
	paths.merge(ground)
	var nearby := {}
	for interval in Span.intervals(_from,_to,paths):
		var span := Span.new(view,paths,interval[0],interval[1])
		if not span.missing.is_empty(): return {"error":"motion_shape"}
		for id in paths:
			if nearby.has(id): continue
			for member in view.subtree([id]):
				if _roots.has(member):
					nearby[id] = true
					break
				for shape in span.pieces(member):
					var point := _center.clamp(shape.box.position,shape.box.end)
					if point.distance_to(_center)<=_grant.radius+_precision.meters:
						nearby[id] = true
						break
				if nearby.has(id): break
	for id in paths:
		if nearby.has(id): continue
		hosts.erase(id)
		ground.erase(id)
	return {"hosts":hosts,"ground":ground}

func execute(view, op: String, req: Dictionary,hosts: Callable,structures: Callable) -> Dictionary:
	var issue := _setup(view, op, req)
	if not issue.is_empty():
		return {"status": issue}
	if req.has("claims"):
		if op != "overlap" or not req.claims is Array or req.claims.is_empty() or not _tracks.is_empty() or not _payloads.is_empty():
			return {"status": "invalid_request"}
		return _reservations(view, req.claims)
	var requested := _tracks.keys()
	var moving := {}
	var ground := {}
	var execution: bool = (op=="sweep" or (op=="clearance" and req.get("execution",false))) and req.has("samples")
	if execution or (req.has("samples") and op in ["overlap","clearance"]):
		var actual := _concurrent(view,hosts)
		if actual.has("error"): return {"status":"missing_basis","source":actual.error}
		moving = actual.hosts
		ground = actual.ground
		_tracks.merge(moving)
		_tracks.merge(ground)
		for id in ground: _rivals[id] = true
	var actual_motion := {}
	var next_motion := -1
	if _to>_from and (execution or req.has("samples")):
		var segment: Dictionary = structures.call(view.point,_to)
		if segment.has("error"): return {"status":"missing_basis","source":"structure_motion"}
		if segment.at<_to and not segment.paths.is_empty(): next_motion = segment.at
		actual_motion = segment.paths
		_tracks.merge(actual_motion)
	var outside := "shorten" if execution else "forbidden"
	for region in Span.intervals(_from, _to, _tracks):
		var span = Span.new(view, _tracks, region[0], region[1])
		var extras := []
		for spec in _payloads:
			if not spec is Dictionary:
				return {"status": "invalid_request"}
			extras.append_array(_payload(view, spec, span.path_of(_actor)))
			if not _issue.is_empty():
				return {"status": _issue}
		for id in view.subtree(_roots + requested):
			for piece in span.pieces(id):
				if not _allowed_volume(piece.box):
					return {"status":outside}
		if op=="clearance" and req.has("assistance"):
			var contact: Dictionary = req.assistance
			for id in contact.helpers+[contact.patient]:
				var links: Array = span.path_of(id)
				if links.is_empty(): return {"status":"missing_basis"}
				var offset: Vector3 = contact.contact if id==contact.patient else contact.origin
				var allowance: float = Space.motion(links,offset.length()).turn
				for t in [0.0,1.0]:
					var tip: Vector3 = Space.transform(links,t)*offset
					if tip.distance_to(_center)+allowance>_grant.radius: return {"status":outside}
		if not _motion.probe_allowed(span, _actor, _center, _grant.radius):
			return {"status":outside}
		var offset: int = _motion.ranges.size()
		_motion.scan(span, _roots, _ignore, view.subtree(_rivals.keys()), extras)
		if next_motion>=0:
			for id in actual_motion:
				if span.pieces(id).any(func(piece):return _motion.ranges.slice(offset).any(func(r):return piece.box.intersects(r.bounds))):
					_motion.gaps.append({"from":maxi(_from,next_motion),"to":_to,"reason":"structure_boundary"})
					next_motion = -1
					break
	var result: Dictionary = _motion.result(_from)
	for gate in result.get("openings",[]):
		if actual_motion.has(gate.source): gate.moving = true
	result.moving_hosts = moving
	result.structure_paths = actual_motion
	result.ground = ground.duplicate()
	result.ground.merge(actual_motion)
	return result
