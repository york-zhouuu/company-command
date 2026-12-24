extends RefCounted
## G3. Distances are measured along one already approved, physically
## unobstructed part of a ray. No source identity enters the optical result.
static func chord(origin: Vector3, direction: Vector3, length: float, center: Vector3, radius: float) -> Vector2:
	var delta := center-origin
	var axis := delta.dot(direction)
	var width := radius*radius-delta.cross(direction).length_squared()
	if width<=0.0: return Vector2.ZERO
	var half_length := sqrt(width)
	var near := maxf(0.0,axis-half_length)
	var far := minf(length,axis+half_length)
	return Vector2(near,far) if far>near else Vector2.ZERO

const Space = preload("index.gd")
const Geometry = preload("geometry.gd")

# Clip the triangle (source, visible start, visible end) in an obstacle's
# local coordinates. A pair (s,t) represents S + s*(A-S) + t*(B-A).
# Projecting t/s back to AB gives exactly the shadow of the solid, even
# if the observer and target themselves have an unobstructed line of sight.
static func _clip(polygon: Array, plane: Vector2, offset: float, section := false) -> Array:
	if polygon.is_empty(): return []
	var out := []
	var previous: Vector2 = polygon.back()
	var from: float = plane.dot(previous)+offset
	for point in polygon:
		var to: float = plane.dot(point)+offset
		if (to>0 and from<0) or (to<0 and from>0): out.append(previous.lerp(point,from/(from-to)))
		if to==0 or (not section and to<0): out.append(point)
		previous = point
		from = to
	return out

static func _tangents(cuts: Array,offset: Vector3,ray: Vector3,delta: Vector3,radius: float) -> void:
	var k := offset.length_squared()-radius*radius
	var u := offset.dot(ray)
	var v := offset.dot(delta)
	var a := v*v-k*delta.length_squared()
	var b := u*v-k*ray.dot(delta)
	var c := u*u-k*ray.length_squared()
	var discriminant := b*b-a*c
	if discriminant<0: return
	if a!=0:
		var span := sqrt(discriminant)
		cuts.append(clampf((-b-span)/a,0.0,1.0))
		cuts.append(clampf((-b+span)/a,0.0,1.0))
	elif b!=0:
		cuts.append(clampf(-c/(2*b),0.0,1.0))

static func _rounded(body: Dictionary,source: Vector3,start: Vector3,delta: Vector3) -> Vector2:
	# Contact changes only at an endpoint intersection or a tangent to
	# the cylinder or either cap. Classify each open interval once.
	var cuts := [0.0,1.0]
	var chord_hit := Geometry.clip(body,start,start+delta)
	if not chord_hit.is_empty(): cuts.append_array([chord_hit.enter,chord_hit.exit])
	for point in body.points: _tangents(cuts,source-point,start-source,delta,body.radius)
	if body.points.size()>1:
		var axis: Vector3 = (body.points.back()-body.points.front()).normalized()
		_tangents(cuts,(source-body.points.front()).slide(axis),(start-source).slide(axis),delta.slide(axis),body.radius)
	cuts.sort()
	var lo := 1.0
	var hi := 0.0
	for i in range(1,cuts.size()):
		if cuts[i]<=cuts[i-1]: continue
		var hit := Geometry.clip(body,source,start+delta*(0.5*(cuts[i]+cuts[i-1])))
		if hit.is_empty() or hit.enter>=1 or hit.exit<=0: continue
		lo = minf(lo,cuts[i-1])
		hi = maxf(hi,cuts[i])
	return Vector2(lo,hi)

static func _shadow(body: Dictionary,source: Vector3,start: Vector3,delta: Vector3) -> Vector2:
	if body.radius>0: return _rounded(body,source,start,delta)
	var polygon := [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE]
	for i in body.faces.size():
		var n: Vector3 = body.normals[i]
		var v: Vector3 = body.points[body.faces[i][0]]
		var normal := Vector2(n.dot(start-source),n.dot(delta))
		var offset := n.dot(source-v)
		polygon = _clip(polygon,normal,offset,body.faces.size()==1)
		if polygon.is_empty(): return Vector2.ZERO
		if body.faces.size()==1:
			if offset==0: return Vector2.ZERO
			# The section is already on the plane. Clip it only by the edges.
			for edge in body.edges:
				var a: Vector3 = body.points[edge.x]
				var side: Vector3 = (body.points[edge.y]-a).cross(n)
				if side.dot(body.center-a)>0: side = -side
				polygon = _clip(polygon,Vector2(side.dot(start-source),side.dot(delta)),side.dot(source-a))
	var low := 1.0
	var high := 0.0
	for pair in polygon:
		if pair.x<=0: continue
		low = minf(low,pair.y/pair.x)
		high = maxf(high,pair.y/pair.x)
	return Vector2(low,high)

static func blocks(kind: String) -> bool:
	return kind in ["fixture","building","component","ground","terrain","resource"]

static func _visible(crossing: Vector2,origin: Vector3,direction: Vector3,center: Vector3,obstacles: Array) -> Array:
	var start := origin+direction*crossing.x
	var span := crossing.y-crossing.x
	var allowed := [crossing]
	for obstacle in obstacles:
		var blocked: Vector2
		if obstacle.room:
			var local: Transform3D = obstacle.local
			blocked = Geometry.box_span(obstacle.box,local*start,local.basis*(direction*span))
		else:
			blocked = _shadow(obstacle.body,center,start,direction*span)
		if blocked.x<0 or blocked.y<=blocked.x or blocked.x>=1: continue
		var lo := crossing.x+blocked.x*span
		var hi := crossing.x+minf(1.0,blocked.y)*span
		var rest := []
		for part in allowed:
			if lo>part.x: rest.append(Vector2(part.x,minf(lo,part.y)))
			if hi<part.y: rest.append(Vector2(maxf(hi,part.x),part.y))
		allowed = rest
		if allowed.is_empty(): break
	return allowed

# Inline solids are the actual remaining H2/H3 material. Openings without
# solid matter cannot occlude. Cabin air belongs exclusively to H3.
static func obstacles(view,vehicles: Dictionary,models: Dictionary,box: AABB,at: int,span = null) -> Dictionary:
	var out := []
	if span==null: span = preload("span.gd").new(view,{},at,at)
	var u: float = span.ratio(at)
	for piece in span.near(box,"physical",{}):
		if blocks(view.rows[piece.entity].kind):
			out.append({"room":false,"body":Geometry.sample(piece,u)})
	for id in vehicles:
		if not models.has(vehicles[id]): return {"error":"missing_field_vehicle"}
		var links: Array = span.path_of(id)
		if links.is_empty(): return {"error":"missing_field_cabin"}
		var frame := Space.transform(links,u)
		for room in models[vehicles[id]].get("rooms",{}).values():
			if Space.meets(frame*room,box):
				out.append({"id":id,"room":true,"local":frame.affine_inverse(),"box":room})
	return {"items":out}

static func optics(origin: Vector3, end: Vector3, volumes: Array, barriers: Array) -> Dictionary:
	var length := origin.distance_to(end)
	var depth := 0.0
	var bands := []
	if length>0.0:
		var direction := (end-origin)/length
		for region in volumes:
			var crossing := chord(origin,direction,length,region.point,region.radius)
			if crossing.y<=crossing.x: continue
			for part in _visible(crossing,origin,direction,region.point,barriers):
				bands.append({"enter":part.x,"exit":part.y,"density":region.density})
		bands.sort_custom(func(a,b):
			if a.enter!=b.enter: return a.enter<b.enter
			if a.exit!=b.exit: return a.exit<b.exit
			return a.density<b.density)
		for band in bands: depth += (band.exit-band.enter)*band.density
	return {"transmission":exp(-depth),"bands":bands}
