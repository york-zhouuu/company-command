extends RefCounted
## Convex polyhedra and rounded segments in one specified frame. AABBs are
## only broad-phase bounds. Signed separation is positive in free space.
const Space = preload("index.gd")
const ZERO := 1.0e-12

static func sample(piece: Dictionary, u: float) -> Dictionary:
	var frame: Transform3D = piece.start if u == 0.0 or piece.speed == 0 else Space.transform(piece.path, u)
	var form: Dictionary = piece.shape
	var pts := []
	var normals := []
	for v in form.points:
		pts.append(frame * v)
	for n in form.normals:
		normals.append(frame.basis * n)
	return {"points": pts, "normals": normals, "faces": form.faces, "edges": form.edges,
		"center": frame * form.center, "radius": form.radius}

static func _axis(axes: Array, v: Vector3) -> void:
	if v.length_squared() <= ZERO:
		return
	var n := v.normalized()
	for previous in axes:
		if n.cross(previous).length_squared() <= ZERO:
			return
	axes.append(n)

static func _directions(body: Dictionary) -> Array:
	var result := []
	for pair in body.edges:
		_axis(result, body.points[pair.y] - body.points[pair.x])
	return result

static func axes_for(a: Dictionary, b: Dictionary) -> Array:
	var axes := []
	for n in a.normals + b.normals:
		_axis(axes, n)
	var left := _directions(a)
	var right := _directions(b)
	for u in left:
		for v in right:
			_axis(axes, u.cross(v))
	# Coplanar triangles also need in-plane separating axes.
	for body in [a, b]:
		if body.faces.size() == 1:
			for side in _directions(body):
				_axis(axes, body.normals[0].cross(side))
	return axes

static func project(body: Dictionary, axis: Vector3) -> Vector2:
	var low := INF
	var high := -INF
	for pt in body.points:
		var value := axis.dot(pt)
		low = minf(low, value)
		high = maxf(high, value)
	return Vector2(low - body.radius, high + body.radius)

static func _near_features(a: Dictionary, b: Dictionary) -> Vector3:
	var closest := Vector3.ZERO
	var best := INF
	for p in a.points:
		for q in b.points:
			var delta: Vector3 = p - q
			if delta.length_squared() < best:
				best = delta.length_squared()
				closest = delta
	for pair in a.edges:
		var start: Vector3 = a.points[pair.x]
		var end: Vector3 = a.points[pair.y]
		for p in b.points:
			var delta: Vector3 = Geometry3D.get_closest_point_to_segment(p, start, end) - p
			if delta.length_squared() < best:
				best = delta.length_squared()
				closest = delta
		for edge in b.edges:
			var hits := Geometry3D.get_closest_points_between_segments(start, end, b.points[edge.x], b.points[edge.y])
			var delta: Vector3 = hits[0] - hits[1]
			if delta.length_squared() < best:
				best = delta.length_squared()
				closest = delta
	for edge in b.edges:
		for p in a.points:
			var delta: Vector3 = p - Geometry3D.get_closest_point_to_segment(p, b.points[edge.x], b.points[edge.y])
			if delta.length_squared() < best:
				best = delta.length_squared()
				closest = delta
	return closest

static func separate(a: Dictionary, b: Dictionary) -> Dictionary:
	var axes := axes_for(a, b)
	if a.radius > 0 or b.radius > 0:
		_axis(axes, _near_features(a, b))
	if axes.is_empty():
		axes.append(Vector3.UP)
	var best := -INF
	var normal := Vector3.ZERO
	for n in axes:
		var p := project(a, n)
		var q := project(b, n)
		if q.x - p.y > best:
			best = q.x - p.y
			normal = -n
		if p.x - q.y > best:
			best = p.x - q.y
			normal = n
	if best > 0 and a.radius == 0 and b.radius == 0:
		var closest := _near_features(a, b)
		if closest.length_squared() > ZERO:
			var axis := closest.normalized()
			var gap := project(a, axis).x - project(b, axis).y
			if gap > best:
				normal = axis
				best = gap
	return {"gap": best, "normal": normal}

static func classify(distance: float, epsilon: float) -> String:
	if distance > epsilon:
		return "separated"
	if distance < -epsilon:
		return "overlap"
	return "touch" if absf(distance) <= 0.000001 else "uncertain"

# For pure translation, all polytope separating axes stay constant.
# Intersect each projected overlap interval, including end-point contact.
static func slide(a: Dictionary, b: Dictionary, velocity: Vector3, margin: float) -> Vector2:
	var window := Vector2(0, 1)
	for axis in axes_for(a, b):
		var p := project(a, axis)
		var q := project(b, axis)
		var speed: float = axis.dot(velocity)
		var lo := q.x - p.y - margin
		var hi := q.y - p.x + margin
		if absf(speed) < ZERO:
			if lo > 0 or hi < 0:
				return Vector2(1, 0)
		else:
			var first := lo / speed
			var last := hi / speed
			window.x = maxf(window.x, minf(first, last))
			window.y = minf(window.y, maxf(first, last))
		if window.y < window.x:
			break
	return window

# Clip a segment against a sphere or a capsule. On each span between the
# end planes, distance squared to the spine is a single quadratic.
static func _round(body: Dictionary, origin: Vector3, ray: Vector3) -> Dictionary:
	var first: Vector3 = body.points.front()
	var axis: Vector3 = body.points.back() - first
	var length := axis.length()
	axis = axis.normalized()
	var delta := origin - first
	var spans := [0.0, 1.0]
	var z := axis.dot(delta)
	var dz := axis.dot(ray)
	if absf(dz) > ZERO:
		for t in [-z / dz, (length - z) / dz]:
			if t > 0 and t < 1:
				spans.append(t)
	spans.sort()
	var enter := INF
	var leave := -INF
	for i in range(1, spans.size()):
		var low: float = spans[i - 1]
		var high: float = spans[i]
		var height := z + dz * (low + high) * 0.5
		var base := delta
		var direction := ray
		if height >= length:
			base -= axis * length
		elif height > 0:
			base -= axis * z
			direction -= axis * dz
		var aa := direction.length_squared()
		var bb := base.dot(direction)
		var cc: float = base.length_squared() - body.radius * body.radius
		var disc := bb * bb - aa * cc
		if disc < 0 or (aa < ZERO and cc > 0):
			continue
		if aa >= ZERO:
			low = maxf(low, (-bb - sqrt(disc)) / aa)
			high = minf(high, (-bb + sqrt(disc)) / aa)
		if high >= low:
			enter = minf(enter, low)
			leave = maxf(leave, high)
	if leave < enter:
		return {}
	var hit := origin + ray * enter
	var local := hit - first
	return {"enter": enter, "exit": leave, "normal": (local - axis * clampf(axis.dot(local), 0, length)).normalized()}

static func clip(body: Dictionary, origin: Vector3, target: Vector3) -> Dictionary:
	var ray := target - origin
	if body.radius > 0:
		return _round(body, origin, ray)
	var points: Array = body.points
	if body.faces.size() == 1:
		var point = Geometry3D.segment_intersects_triangle(origin, target, points[0], points[1], points[2])
		if point == null:
			return {}
		var t: float = origin.distance_to(point) / ray.length()
		var n: Vector3 = body.normals[0]
		return {"enter": t, "exit": t, "normal": n if n.dot(ray) < 0 else -n}
	var low := 0.0
	var high := 1.0
	var normal := Vector3.ZERO
	for i in body.faces.size():
		var n: Vector3 = body.normals[i]
		var length := n.dot(points[body.faces[i][0]] - origin)
		var speed := ray.dot(n)
		if absf(speed) < ZERO:
			if length < 0:
				return {}
			continue
		var crossing := length / speed
		if speed < 0 and crossing >= low:
			low = crossing
			normal = n
		elif speed > 0:
			high = minf(high, crossing)
		if high < low:
			return {}
	return {"enter": low, "exit": high, "normal": normal}

static func surface(body: Dictionary) -> Array:
	var out: Array = body.points.duplicate()
	if body.radius > 0:
		out.clear()
		for center in body.points:
			for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
				out.append(center + axis * body.radius)
				out.append(center - axis * body.radius)
	else:
		for face in body.faces:
			var center := Vector3.ZERO
			for i in face:
				center += body.points[i]
			out.append(center / face.size())
	return out

# First integer instant on the other side of a moving boundary. Translation
# uses a slab interval. For a rotating parent, discard an interval only
# when the bound on relative travel cannot reach the boundary.
static func crossing(box: AABB,frame: Array,moving: Array,point: Vector3,travel: Vector3,dt: int,leaving: bool) -> int:
	var first := Space.transform(frame,0.0).affine_inverse()*(Space.transform(moving,0.0)*point)
	var last := Space.transform(frame,1.0).affine_inverse()*(Space.transform(moving,1.0)*(point+travel))
	if box.has_point(first)!=leaving: return 0
	if frame==moving and travel.is_zero_approx(): return -1
	var turns := false
	for pair in frame+moving:
		if pair[0].basis!=pair[1].basis: turns = true
	if not turns:
		if first==last: return -1
		var span := box_span(box,first,last-first)
		if span.x<0: return -1
		var u := span.y if leaving else span.x
		if u>1: return -1
		var delta := maxi(1,ceili(u*dt))
		if box.has_point(first.lerp(last,float(delta)/dt))==leaving: delta += 1
		return delta if delta<=dt else -1
	var speed: float = Space.motion(frame,box.position.length()+box.size.length()).speed
	speed += Space.motion(moving,point.length()+travel.length()).speed+travel.length()
	if speed==0: return -1
	var i := 0
	while i<=dt:
		var ratio := float(i)/dt
		var sample := Space.transform(frame,ratio).affine_inverse()*(Space.transform(moving,ratio)*(point+travel*ratio))
		if box.has_point(sample)!=leaving: return i
		var gap := sample.distance_to(sample.clamp(box.position,box.end))
		if leaving:
			var side := (sample-box.position).min(box.end-sample)
			gap = side[side.min_axis_index()]
		i += maxi(1,floori(gap*dt/speed))
	return -1

static func box_span(box: AABB,point: Vector3,ray: Vector3) -> Vector2:
	var lo := 0.0
	var hi := INF
	for axis in 3:
		if is_zero_approx(ray[axis]):
			if point[axis]<box.position[axis] or point[axis]>box.end[axis]: return Vector2(-1,-1)
			continue
		var a := (box.position[axis]-point[axis])/ray[axis]
		var b := (box.end[axis]-point[axis])/ray[axis]
		lo = maxf(lo,minf(a,b))
		hi = minf(hi,maxf(a,b))
	return Vector2(lo,hi) if hi>=lo else Vector2(-1,-1)
