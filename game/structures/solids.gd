extends RefCounted
## Authoring and damage share disjoint half-open boxes in material space.
static func subtract(solid: AABB, void_box: AABB) -> Array:
	if not solid.intersects(void_box):
		return [solid]
	var inside = solid.intersection(void_box)
	var out = []
	for axis in 3:
		var low = solid
		low.size[axis] = inside.position[axis] - solid.position[axis]
		if low.size[axis] > 0:
			out.append(low)
		var high = solid
		high.position[axis] = inside.end[axis]
		high.size[axis] = solid.end[axis] - inside.end[axis]
		if high.size[axis] > 0:
			out.append(high)
		solid.position[axis] = inside.position[axis]
		solid.size[axis] = inside.size[axis]
	return out

static func fragment(piece: Dictionary, box: AABB) -> Dictionary:
	var result = piece.duplicate()
	result.box = box
	return result

static func trim(pieces: Array, void_box: AABB) -> Array:
	var out = []
	for piece in pieces:
		for remnant in subtract(piece.box,void_box):
			out.append(fragment(piece,remnant))
	return out

static func face(a: AABB,b: AABB,e: float) -> Dictionary:
	var lo = a.position.max(b.position)
	var hi = a.end.min(b.end)
	var size = hi-lo
	var axis = size.min_axis_index()
	if absf(size[axis]) > e:
		return {}
	var width = size[(axis+1)%3]
	var depth = size[(axis+2)%3]
	if width <= 0 or depth <= 0:
		return {}
	size[axis] = 0.0
	return {"axis":axis,"surface":AABB(lo,size),"area":width*depth,
		"sign":signf(b.get_center()[axis]-a.get_center()[axis])}

static func islands(pieces: Array, e: float) -> Array:
	var groups = []
	var pending = pieces.duplicate()
	while not pending.is_empty():
		var group = [pending.pop_back()]
		var cursor = 0
		while cursor < group.size():
			var p = group[cursor]
			cursor += 1
			for i in range(pending.size()-1,-1,-1):
				if not face(p.box,pending[i].box,e).is_empty():
					group.append(pending.pop_at(i))
		groups.append(group)
	return groups

static func extent(pieces: Array) -> AABB:
	var box: AABB = pieces[0].box
	for p in pieces:
		box = box.merge(p.box)
	return box

static func section(pieces: Array, axis: int, kit: Dictionary) -> float:
	var edges = []
	for p in pieces:
		edges.append(p.box.position[axis])
		edges.append(p.box.end[axis])
	edges.sort()
	var smallest = INF
	for i in range(1, edges.size()):
		if edges[i] <= edges[i-1]:
			continue
		var slice: float = (edges[i-1]+edges[i])*0.5
		var strength = 0.0
		for p in pieces:
			if p.box.position[axis] < slice and p.box.end[axis] > slice:
				var area: float = p.box.size[(axis+1)%3]*p.box.size[(axis+2)%3]
				strength += area*kit.materials[p.material].bearing*(1.0-p.damage)
		smallest = minf(smallest,strength)
	return smallest

static func segment(box: AABB, a: Vector3, b: Vector3) -> Array:
	var enter = 0.0
	var leave = 1.0
	for axis in 3:
		var v = b[axis]-a[axis]
		if v == 0:
			if a[axis] < box.position[axis] or a[axis] >= box.end[axis]:
				return []
			continue
		var t0 = (box.position[axis]-a[axis])/v
		var t1 = (box.end[axis]-a[axis])/v
		enter = maxf(enter,minf(t0,t1))
		leave = minf(leave,maxf(t0,t1))
	if leave < enter:
		return []
	return [enter,leave]

# Neighbours share one evaluated plane even for non-binary cell sizes.
static func grid_box(address: Vector3i,step: float) -> AABB:
	var low := Vector3(address)*step
	var high := Vector3(address+Vector3i.ONE)*step
	return AABB(low,high-low)

static func cells(box: AABB, step: float) -> Array:
	var out = []
	var first = Vector3i((box.position/step).floor())
	var stop = Vector3i((box.end/step).ceil())
	# Division may round an interior point onto the adjacent plane.
	# Compare in the same coordinates used to build the material boxes.
	var low := Vector3(first)*step
	var high := Vector3(stop)*step
	for axis in 3:
		if low[axis]>box.position[axis]: first[axis] -= 1
		if high[axis]<box.end[axis]: stop[axis] += 1
	for x in range(first.x,stop.x):
		for y in range(first.y,stop.y):
			for z in range(first.z,stop.z):
				var address := Vector3i(x,y,z)
				if grid_box(address,step).intersects(box): out.append(address)
	return out

# Sutherland-Hodgman with a new cap after each half-space. Each plane is
# {normal, d} in material coordinates. Interior uses dot(normal,p) <= d.
static func clip(box: AABB, planes: Array) -> Array:
	var faces = []
	for order in [[0,4,6,2],[1,3,7,5],[0,1,5,4],[2,6,7,3],[0,2,3,1],[4,5,7,6]]:
		var polygon = []
		for index in order:
			polygon.append(box.get_endpoint(index))
		faces.append(polygon)
	for plane in planes:
		var n: Vector3 = plane.normal
		var next = []
		var ring = []
		for polygon in faces:
			var vertices = []
			var a: Vector3 = polygon.back()
			for b in polygon:
				var va: float = n.dot(a)-plane.d
				var vb: float = n.dot(b)-plane.d
				if (va>0)!=(vb>0):
					var p = a.lerp(b,va/(va-vb))
					vertices.append(p)
					if not ring.has(p):
						ring.append(p)
				if vb<=0:
					vertices.append(b)
				a=b
			if vertices.size()>2:
				next.append(vertices)
		if ring.size()>2:
			var center = Vector3.ZERO
			for p in ring:
				center += p
			center /= ring.size()
			var u: Vector3 = (ring.front()-center).normalized()
			var v = n.normalized().cross(u)
			ring.sort_custom(func(a,b): return atan2(v.dot(a-center),u.dot(a-center)) < atan2(v.dot(b-center),u.dot(b-center)))
			next.append(ring)
		faces = next
	return faces
