extends RefCounted
## Geometric samples stay inside B2. No recognition, attention or report.
const Space = preload("index.gd")
const Span = preload("span.gd")
const Geometry = preload("geometry.gd")
const Contacts = preload("contacts.gd")
var _request: Dictionary
var _precision: Dictionary
var _groups := {}
var _missing := []
var _sources := []
var _cuts := []

func _init(request: Dictionary, precision: Dictionary) -> void:
	_request = request
	_precision = precision

func during(view, cut: Dictionary, paths: Dictionary) -> void:
	for interval in Span.intervals(view.point.at, cut.at, paths):
		_inspect(Span.new(view, paths, interval[0], interval[1]), cut)

func instant(view) -> void:
	_inspect(Span.new(view, {}, view.point.at, view.point.at), view.point)

func _inspect(span, cut: Dictionary) -> void:
	var actor: String = _request.actor
	var links: Array = span.path_of(actor)
	if links.is_empty():
		_missing.append({"from": span.begin, "to": span.end, "reason": "missing_observer"})
		return
	_missing.append_array(span.missing)
	var eye := Transform3D(Basis.IDENTITY, _request.offset)
	links.append([eye, eye])
	var start := Space.transform(links, 0)
	var finish := Space.transform(links, 1)
	var radius: float = _request.radius
	var motion := Space.motion(links, radius)
	var ball := {"path": links, "start": start, "finish": finish,
		"shape": {"points": [Vector3.ZERO], "radius": radius, "edges": [], "normals": [], "faces": [], "center": Vector3.ZERO},
		"speed": motion.speed, "turn": motion.turn}
	var box := AABB(start.origin, Vector3.ZERO).expand(finish.origin).grow(radius + motion.turn + _precision.meters)
	var omitted := {}
	omitted[actor] = true
	for id in _request.get("exclude", []):
		omitted[id] = true
	var candidates: Array = span.near(box, _request.sense, omitted)
	_cuts.append({"from": span.begin, "to": span.end, "before": span.view.point, "through": cut,
		"bounds": box, "radius": radius, "direction": _request.direction, "half_angle": _request.half_angle})
	if _request.has("source"):
		var origin := start.origin
		var source: Vector3 = _request.source
		if source.distance_to(origin) <= radius and _inside(start, source):
			_sources.append({"point": cut, "at": span.begin, "origin": origin,
				"segments": _segments(candidates, 0.0, origin, source, {})})
		return
	var travel: float = motion.speed
	for other in candidates:
		travel = maxf(travel, other.speed)
	for piece in candidates:
		var sweep := Contacts.new(ball, piece, span.begin, span.end, _precision).trace()
		for gap in sweep.missing:
			_missing.append({"from": gap[0], "to": gap[1], "reason": "precision"})
		for window in sweep.contacts:
			var times := {}
			for t in [window.enter, window.exit, window.at, clampi(sweep.at, window.enter, window.exit)]:
				times[t] = true
			# Include movement of intervening surfaces, even when both the
			# candidate and the observer stay put.
			var samples := maxi(1, ceili(travel / _request.spacing))
			if samples > 2048:
				_missing.append({"from": window.enter, "to": window.exit, "reason": "sample_resolution"})
				samples = 2048
			for i in range(1, samples):
				times[window.enter + roundi(float(window.exit - window.enter) * i / samples)] = true
			var instants := times.keys()
			instants.sort()
			for at in instants:
				_record(piece, candidates, span, at, links, window, cut)

func _inside(frame: Transform3D, point: Vector3) -> bool:
	var delta := point - frame.origin
	return delta.length_squared() == 0 or delta.normalized().dot(frame.basis * _request.direction) >= cos(_request.half_angle)

func _record(piece: Dictionary, candidates: Array, span, at: int, links: Array, window: Dictionary, cut: Dictionary) -> void:
	var u: float = span.ratio(at)
	var frame := Space.transform(links, u)
	var origin := frame.origin
	var body := Geometry.sample(piece, u)
	var targets := Geometry.surface(body)
	var forward: Vector3 = frame.basis * _request.direction
	targets.append(origin + forward * _request.radius)
	targets.append(body.center)
	# Orthogonal projections capture a large wall even when its centre,
	# its corners and the central sight line are outside the sampled area.
	for i in body.faces.size():
		var n: Vector3 = body.normals[i]
		targets.append(origin + n * n.dot(body.points[body.faces[i][0]] - origin))
	for edge in body.edges:
		targets.append(Geometry3D.get_closest_point_to_segment(origin, body.points[edge.x], body.points[edge.y]))
	var rays := []
	var seen := {}
	for target in targets:
		if origin.is_equal_approx(target) or not _inside(frame, target):
			continue
		var heading: Vector3 = (target - origin).normalized()
		if seen.has(heading):
			continue
		seen[heading] = true
		var far: Vector3 = origin + heading * (_request.radius + _precision.meters)
		var hit := Geometry.clip(body, origin, far)
		if hit.is_empty():
			continue
		var sample_point: Vector3 = origin.lerp(far, hit.enter)
		rays.append({"position": sample_point, "normal": hit.normal, "direction": heading,
			"segments": _segments(candidates, u, origin, sample_point, piece)})
	if rays.is_empty():
		# Preserve a conservative candidate for a grazing intersection. It
		# cannot be used as positive or negative sight evidence.
		var offset: Vector3 = body.center - origin
		var extent: float = piece.shape.extent + piece.shape.center.length()
		if offset.length() > extent and forward.angle_to(offset) > _request.half_angle + asin(extent / offset.length()):
			return
		_missing.append({"from": window.enter, "to": window.exit, "reason": "unsampled_surface"})
	var key := JSON.stringify([piece.entity, piece.part])
	if not _groups.has(key):
		_groups[key] = {"candidate": piece.entity, "part": piece.part, "samples": []}
	_groups[key].samples.append({"at": at, "basis": span.view.point, "through": cut,
		"enter": window.enter, "exit": window.exit, "contact": window.state,
		"origin": origin, "rays": rays})

func _segments(candidates: Array, u: float, origin: Vector3, target: Vector3, omit: Dictionary) -> Array:
	var result := []
	var length := origin.distance_to(target)
	if length == 0:
		return result
	var line := AABB(origin, Vector3.ZERO).expand(target).grow(_precision.meters)
	for piece in candidates:
		if not omit.is_empty() and piece.entity == omit.entity and piece.part == omit.part:
			continue
		if not Space.meets(line, piece.box):
			continue
		var hit := Geometry.clip(Geometry.sample(piece, u), origin, target)
		if not hit.is_empty():
			result.append({"object": piece.entity, "surface": piece.part,
				"enter": hit.enter * length, "exit": hit.exit * length, "normal": hit.normal})
	result.sort_custom(func(a, b): return a.enter < b.enter)
	return result

func result() -> Dictionary:
	return {"items": _groups.values(), "sources": _sources, "uncovered": _missing,
		"cuts": _cuts, "spacing": _request.spacing, "sense": _request.sense}
