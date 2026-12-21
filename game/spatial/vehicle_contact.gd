extends RefCounted
## Geometry on a named E2 cut, using the same transforms as physical motion.
## A route known to a character cannot be passed in as a measurement.
const Fixed = preload("../vehicles/structure.gd")
var _catalog
var _body: Callable
var _device: Callable

func _init(catalog,body: Callable,device: Callable) -> void:
	_catalog = catalog
	_body = body
	_device = device

func _regions(id: String,row: Dictionary,cut: Dictionary) -> Dictionary:
	if row.kind=="person": return _body.call(id,cut)
	if row.kind=="component":
		var solids := {}
		for k in row.geometry.solids: solids[k] = row.geometry.solids[k].box
		return solids
	var found: Dictionary = _device.call(id,cut)
	if not found.is_empty(): return found
	var forms: Dictionary = _catalog.resolve(row.geometry,row.get("pose",""))
	if forms.get("status")!="ok": return {}
	for part in forms.parts:
		var box := AABB(part.points.front(),Vector3.ZERO)
		for p in part.points: box = box.expand(p)
		found[part.id] = part.local*box.grow(part.radius)
	return found

func measure(port,root: String,spec: Dictionary,ids: Array,cut: Dictionary) -> Dictionary:
	var where: Dictionary = port.position(root,cut)
	if where.status!="ok": return {"error":"vehicle_pose"}
	var frame := Transform3D(where.pose.basis,where.pose.point)
	var scene := {"frame":frame,"bounds":spec.bounds,"rows":{},"zones":[],"inside":{},"cut":cut,"epsilon":spec.tolerance}
	for id in ids:
		var read: Dictionary = port.read(id,["kind","placement","geometry","pose","members","socket","support","passage","hull"],cut)
		if read.status in ["absent","retired"]: continue
		if read.status!="present": return {"error":read.status}
		var row: Dictionary = read.facts
		if row.kind=="component" and row.placement.get("host")!=root: continue
		scene.rows[id] = row
		if row.kind not in ["person","component","device"]: continue
		if row.kind=="device" and row.placement.get("worn",false): continue
		var place: Dictionary = port.position(id,cut)
		if place.status!="ok": return {"error":"local_pose/"+id}
		var local := frame.affine_inverse()*Transform3D(place.pose.basis,place.pose.point)
		var zones := _regions(id,row,cut)
		if zones.is_empty() and row.kind!="component" and spec.bounds.has_point(local.origin):
			return {"error":"missing_coverage/"+id}
		for name in zones:
			var box: AABB = zones[name]
			var area: AABB = local*box
			if not spec.bounds.grow(spec.tolerance).intersects(area): continue
			var shape := {"id":id,"zone":name,"box":box,"local":local,"area":area,"kind":row.kind}
			scene.zones.append(shape)
			if row.kind=="component": continue
			for room in spec.get("rooms",{}):
				var volume := area.intersection(spec.rooms[room]).get_volume()
				if volume<=0: continue
				var people: Dictionary = scene.inside.get_or_add(room,{})
				if volume>people.get(id,{}).get("volume",0):
					people[id] = {"volume":volume,"point":frame*(local*box.get_center()),"kind":row.kind}
	return scene

static func _span(box: AABB,point: Vector3,ray: Vector3) -> Vector2:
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

static func trace(scene: Dictionary,hit: Dictionary,visited: Array) -> Dictionary:
	if not hit.get("point") is Vector3 or not hit.get("normal") is Vector3 or hit.normal.is_zero_approx(): return {"error":"contact_basis"}
	var inv: Transform3D = scene.frame.affine_inverse()
	var origin: Vector3 = inv*hit.point
	var ray: Vector3 = (inv.basis*hit.normal).normalized()
	var span := _span(scene.bounds.grow(scene.epsilon),origin,ray)
	if span.x<0 or span.x>scene.epsilon: return {"error":"outside_target"}
	var layers := {}
	var region := AABB()
	if hit.get("region") is AABB: region = inv*hit.region
	for z in scene.zones:
		var key: String = z.id
		if key in visited: continue
		var pose: Transform3D = z.local.affine_inverse()
		var interval := _span(z.box,pose*origin,pose.basis*ray)
		var coverage := 1.0
		if region.has_volume():
			coverage = region.intersection(z.area).get_volume()
			if coverage<=0 and interval.x<0: continue
			if coverage>0 and interval.x<0:
				interval = Vector2.ZERO
			coverage = maxf(coverage,scene.epsilon*scene.epsilon*scene.epsilon)
		if interval.x<0 or interval.x>span.y: continue
		if layers.has(key) and layers[key].start<=interval.x: continue
		var p: Vector3 = origin+ray*interval.x
		var local: Vector3 = pose*p
		var inner: AABB = z.box.grow(-minf(scene.epsilon,z.box.size[z.box.size.min_axis_index()]*0.1))
		var location: Vector3 = z.local*local.clamp(inner.position,inner.end)
		layers[key] = {"id":key,"kind":z.kind,"zone":z.zone,"start":interval.x,"weight":coverage,
			"point":scene.frame*location,"exit":scene.frame*(origin+ray*interval.y)}
	var ordered := layers.values()
	ordered.sort_custom(func(a,b):return a.start<b.start if a.start!=b.start else a.id<b.id)
	return {"layers":ordered,"exit":scene.frame*(origin+ray*span.y)}
