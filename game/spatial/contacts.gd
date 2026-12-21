extends RefCounted
## A single continuous span with constant shape and parentage. Subdivision
## uses a bound on all vertices, not a list of evenly spaced frames.
const Geometry = preload("geometry.gd")
var _a: Dictionary
var _b: Dictionary
var _epsilon: float
var _resolution: float
var _travel: float
var _start: int
var _duration: int
var _cache := {}
var _contacts := []
var _minimum := INF
var _location := 0.0
var _lower := INF
var _normal := Vector3.ZERO
var _remaining := 4096
var _gaps := []

func _init(a: Dictionary, b: Dictionary, begin: int, end: int, precision: Dictionary) -> void:
	_a = a
	_b = b
	_start = begin
	_duration = end - begin
	_epsilon = precision.meters
	_resolution = minf(1.0, float(precision.micros) / maxf(1.0, _duration))
	_travel = a.speed + b.speed

func _measure(u: float) -> Dictionary:
	if not _cache.has(u):
		var result := Geometry.separate(Geometry.sample(_a, u), Geometry.sample(_b, u))
		if result.gap < _minimum:
			_minimum = result.gap
			_location = u
			_normal = result.normal
		_cache[u] = result
	return _cache[u]

func _time(u: float) -> int:
	return _start + roundi(u * _duration)

func _record(left: float, right: float, u: float, ambiguous := false) -> void:
	var hit := _measure(u)
	var state := Geometry.classify(hit.gap, _epsilon)
	if ambiguous or state == "separated":
		state = "uncertain"
	var enter := _time(left)
	var leave := _time(right)
	if not _contacts.is_empty():
		var last: Dictionary = _contacts.back()
		if last.exit >= enter and last.state == state:
			last.exit = leave
			if hit.gap < last.gap:
				last.gap = hit.gap
				last.at = _time(u)
			return
	var start := _measure(left)
	_contacts.append({"enter": enter, "exit": leave, "state": state, "gap": hit.gap,
		"initial": left == 0.0, "entry_state": Geometry.classify(start.gap, _epsilon),
		"entry_gap": start.gap, "normal": start.normal, "at": _time(u)})

func _turning(lo: float, hi: float, find_minimum: bool) -> void:
	if _remaining <= 0:
		_gaps.append([_time(lo), _time(hi)])
		return
	_remaining -= 1
	var mid := (lo + hi) * 0.5
	var radius := (hi - lo) * 0.5 * _travel
	var gap: float = _measure(mid).gap
	var lower := gap - radius
	var higher := gap + radius
	var separated := lower > _epsilon
	var inside := higher < -_epsilon
	var resolved := not find_minimum or lower >= _minimum - _epsilon
	if (separated or inside) and resolved:
		_lower = minf(_lower, lower)
		if inside:
			_record(lo, hi, mid)
		return
	if hi - lo <= _resolution or radius < _epsilon * 0.5:
		_lower = minf(_lower, lower)
		var closest := mid
		for u in [lo, hi]:
			if _measure(u).gap < _measure(closest).gap:
				closest = u
		if not separated:
			_record(lo, hi, closest, _measure(closest).gap > _epsilon)
		return
	_turning(lo, mid, find_minimum)
	_turning(mid, hi, find_minimum)

# For fixed orientation the signed separation along a line is convex. This
# also covers rounded parts, for which a face-only swept SAT is insufficient.
func _minimum_linear() -> void:
	var lo := 0.0
	var hi := 1.0
	for i in 52:
		if (hi - lo) * _travel < _epsilon * 0.1:
			break
		var l := lerpf(lo, hi, 1.0 / 3.0)
		var r := lerpf(lo, hi, 2.0 / 3.0)
		if _measure(l).gap <= _measure(r).gap:
			hi = r
		else:
			lo = l
	_measure((lo + hi) * 0.5)
	_lower = _minimum - (hi - lo) * _travel

func _edge(outside: float, inside: float, threshold: float) -> float:
	if _measure(outside).gap <= threshold:
		return outside
	for i in 52:
		var mid := (outside + inside) * 0.5
		if _measure(mid).gap <= threshold:
			inside = mid
		else:
			outside = mid
		if absf(outside - inside) < _resolution * 0.25:
			break
	return inside

# A yaw on a broad support plane has constant vertical separation. Prove
# this for the full path and the whole face before skipping subdivision.
static func _level_support(mover: Dictionary, base: Dictionary) -> bool:
	if base.speed != 0 or base.shape.radius != 0:
		return false
	var up := Vector3.UP
	for pair in mover.path:
		var a: Transform3D = pair[0]
		var b: Transform3D = pair[1]
		if not is_zero_approx((a.origin - b.origin).dot(up)):
			return false
		var next := a.basis.transposed() * up
		if not next.is_equal_approx(b.basis.transposed() * up):
			return false
		up = next
	var surface := Geometry.sample(base, 0.0)
	for i in surface.faces.size():
		var n: Vector3 = surface.normals[i]
		if not n.is_equal_approx(Vector3.UP):
			continue
		var face: Array = surface.faces[i]
		var y: float = surface.points[face[0]].y
		var bottom := Geometry.project(Geometry.sample(mover, 0.0), Vector3.UP).x
		if bottom < y - 0.000001:
			continue
		var center := Vector3.ZERO
		for index in face:
			center += surface.points[index]
		center /= face.size()
		for j in face.size():
			var origin: Vector3 = surface.points[face[j]]
			var side: Vector3 = n.cross(surface.points[face[(j + 1) % face.size()]] - origin)
			if side.dot(center - origin) < 0:
				side = -side
			for corner in 8:
				if side.dot(mover.box.get_endpoint(corner) - origin) < 0:
					return false
		return true
	return false

func trace(find_minimum := false) -> Dictionary:
	_measure(0)
	_measure(1)
	if _duration == 0 or _travel == 0:
		_lower = _minimum
		if _minimum <= _epsilon:
			_record(0, 1, _location)
	elif _a.turn + _b.turn > 0:
		if _level_support(_a, _b) or _level_support(_b, _a):
			_lower = _minimum
			if _minimum <= _epsilon:
				_record(0, 1, _location)
		else:
			_turning(0, 1, find_minimum)
	else:
		var relative: Vector3 = (_a.finish.origin - _a.start.origin) - (_b.finish.origin - _b.start.origin)
		_travel = relative.length()
		if _a.shape.radius == 0 and _b.shape.radius == 0:
			var a := Geometry.sample(_a, 0)
			var b := Geometry.sample(_b, 0)
			var interval := Geometry.slide(a, b, relative, 0)
			var possible := Geometry.slide(a, b, relative, _epsilon)
			if find_minimum:
				_minimum_linear()
			if interval.x <= interval.y:
				_record(interval.x, interval.y, (interval.x + interval.y) * 0.5)
			elif possible.x <= possible.y:
				_record(possible.x, possible.y, (possible.x + possible.y) * 0.5, true)
		else:
			_minimum_linear()
			if _lower <= _epsilon:
				var closest := _location
				var margin := maxf(0.0, _minimum)
				_record(_edge(0, closest, margin), _edge(1, closest, margin), closest, _minimum > _epsilon)
	return {"contacts": _contacts, "missing": _gaps, "minimum": _minimum, "lower": _lower,
		"at": _time(_location), "normal": _normal}
