extends RefCounted
## Raw geometric samples go only to the E2 observation owner. No recognition, attention or report.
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

const Optics = preload("field_geometry.gd")
var _field: Dictionary
var _models: Dictionary
var _frames := {}
var _fault := ""

func _init(request: Dictionary, precision: Dictionary, field: Dictionary, models: Dictionary) -> void:
	_field = field
	_models = models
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
			_sources.append({"point": cut, "at": span.begin, "origin": origin, "delta":source-origin,
				"segments": _segments(candidates, 0.0, origin, source, {})})
		return
	var travel: float = motion.speed
	for other in candidates:
		travel = maxf(travel,motion.speed+other.speed)
	_frames.clear()
	if span.view.point.seq==_request.point.seq and not _field.get("regions",[]).is_empty():
		var corridor := AABB(start.origin,Vector3.ZERO).expand(finish.origin).grow(motion.turn+_precision.meters)
		var relative: float = motion.speed+_barrier_travel(span,corridor,candidates,start,motion.turn)
		travel = maxf(travel,relative)
		if _field.foreground:
			_foreground(span,links,candidates,relative)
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

# Swept solids and compartments use the ray's original pose.
func _barriers(span,at: int,origin: Vector3) -> Array:
	if not _frames.has(at):
		var box := AABB(origin,Vector3.ZERO).grow(_request.radius+_precision.meters)
		for field in _field.regions: box = box.expand(field.point)
		var result := Optics.obstacles(span.view,_field.fleet,_models,box,at,span)
		if result.has("error"):
			_fault = result.error
			return []
		_frames[at] = result.items
	return _frames[at]

# A vehicle can screen a plume without presenting any optical surface.
func _barrier_travel(span, eye: AABB, candidates: Array, start: Transform3D, turn: float) -> float:
	var travel := 0.0
	var paths := []
	var bounds := eye
	for region in _field.regions:
		var delta: Vector3 = region.point-start.origin
		var reach: float = region.radius+eye.size.length()
		if delta.length()>_request.radius+reach: continue
		if delta.length()>reach:
			var angular: float = asin(reach/delta.length())+turn/_request.radius
			if (start.basis*_request.direction).angle_to(delta)>_request.half_angle+angular: continue
		var path := eye.merge(AABB(region.point,Vector3.ZERO).grow(region.radius))
		paths.append(path)
		bounds = bounds.merge(path)
	if paths.is_empty(): return travel
	var reaches := func(box: AABB): return paths.any(func(path): return Space.meets(path,box))
	for piece in candidates:
		if piece.speed>travel and reaches.call(piece.box):
			travel = piece.speed
	for piece in span.near(bounds,"physical",{}):
		if piece.speed>travel and Optics.blocks(span.view.rows[piece.entity].kind) and reaches.call(piece.box):
			travel = piece.speed
	for id in _field.fleet:
		var links: Array = span.path_of(id)
		if links.is_empty() or not _models.has(_field.fleet[id]):
			_fault = "missing_field_cabin"
			continue
		for room: AABB in _models[_field.fleet[id]].get("rooms",{}).values():
			var extent := room.get_center().length()+room.size.length()*0.5
			var movement := Space.motion(links,extent)
			var pivot := Space.transform(links,0).origin
			var finish := Space.transform(links,1).origin
			if movement.speed>travel and reaches.call(AABB(pivot,Vector3.ZERO).expand(finish).grow(extent+movement.turn)):
				travel = movement.speed
	return travel

# Rings are anchored to the eye, never to a target or plume. A field can
# discard a ring with no intersection, but cannot shift a sample.
func _headings(eye: Transform3D) -> Array:
	var forward: Vector3 = eye.basis*_request.direction
	var side := forward.cross(eye.basis.y)
	if side.is_zero_approx(): side = forward.cross(eye.basis.x)
	side = side.normalized()
	var up := forward.cross(side)
	var pitch: float = _field.resolution*0.5
	var rings := maxi(1,ceili(_request.half_angle/pitch))
	var step: float = _request.half_angle/rings
	var occupied := {}
	for region in _field.regions:
		var offset: Vector3 = region.point-eye.origin
		var distance := offset.length()
		if distance>_request.radius+region.radius: continue
		var angle := forward.angle_to(offset) if distance>0 else 0.0
		var spread := PI if distance<=region.radius else asin(clampf(region.radius/distance,0.0,1.0))
		for i in range(maxi(0,ceili((angle-spread)/step)),mini(rings,floori((angle+spread)/step))+1):
			occupied[i] = true
	var indices := occupied.keys()
	indices.sort()
	var headings := []
	for i in indices:
		var theta: float = step*i
		var radius := sin(theta)
		var count := maxi(1,ceili(TAU*radius/pitch))
		for j in range(count):
			var phi := TAU*j/count
			var heading := (forward*cos(theta)+(side*cos(phi)+up*sin(phi))*radius).normalized()
			for region in _field.regions:
				var band := Optics.chord(eye.origin,heading,_request.radius,region.point,region.radius)
				if band.y>band.x:
					headings.append(heading)
					break
	return headings

func _foreground(span,links: Array,candidates: Array,travel: float) -> void:
	var steps := maxi(1,ceili(travel/_request.spacing))
	# Surface refinements never reissue a foreground sample. Cover every
	# distinct time at the requested spacing, bounded by the clock grid.
	steps = mini(steps,maxi(1,span.end-span.begin))
	var previous := -1
	for i in range(steps+1):
		var at: int = span.begin+roundi((span.end-span.begin)*float(i)/steps)
		if at==previous: continue
		previous = at
		var u: float = span.ratio(at)
		var eye := Space.transform(links,u)
		var origin := eye.origin
		var rays := []
		for heading in _headings(eye):
			var target: Vector3 = origin+heading*_request.radius
			var path := Optics.optics(origin,target,_field.regions,_barriers(span,at,origin))
			if path.bands.is_empty(): continue
			rays.append({"direction":heading,"bands":path.bands,"segments":_segments(candidates,u,origin,target,{})})
		var group: Dictionary = _groups.get_or_add("medium",{"medium":true,"samples":[]})
		group.samples.append({"at":at,"enter":span.begin,"basis":span.view.point,"origin":origin,
			"observer":eye*Transform3D(Basis.IDENTITY,-_request.offset),"rays":rays})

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
		if span.view.point.seq==_request.point.seq and not _field.get("regions",[]).is_empty():
			rays.back().optical = Optics.optics(origin,sample_point,_field.regions,_barriers(span,at,origin))
	if rays.is_empty():
		# Preserve a conservative candidate for a grazing intersection. It
		# cannot be used as positive or negative sight evidence.
		var offset: Vector3 = body.center - origin
		var extent: float = piece.shape.extent + piece.shape.center.length()
		if offset.length() > extent and forward.angle_to(offset) > _request.half_angle + asin(extent / offset.length()):
			return
		_missing.append({"from": window.enter, "to": window.exit, "reason": "unsampled_surface"})
	# The terminal frame of a continuous sweep still has the left
	# publication's sequence. Preserve both transforms before advancing.
	var observer := frame * Transform3D(Basis.IDENTITY,-_request.offset)
	var target_frame := Space.transform(span.path_of(piece.entity),u)
	var key := JSON.stringify([piece.entity, piece.part])
	if not _groups.has(key):
		_groups[key] = {"candidate": piece.entity, "part": piece.part, "samples": []}
	_groups[key].samples.append({"at": at, "basis": span.view.point, "through": cut,
		"enter": window.enter, "exit": window.exit, "contact": window.state,
		"origin": origin, "observer":observer, "target_frame":target_frame, "rays": rays})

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
	if _fault!="": return {"status":"missing_basis","source":_fault}
	return {"items": _groups.values(), "sources": _sources, "uncovered": _missing,
		"cuts": _cuts, "spacing": _request.spacing, "sense": _request.sense}
