extends RefCounted
## Geometry on a named E2 cut, using the same transforms as physical motion.
## A route known to a character cannot be passed in as a measurement.
const Geometry = preload("geometry.gd")
const Fixed = preload("../vehicles/structure.gd")
var _catalog
var _body: Callable
var _device: Callable

func _init(catalog,body: Callable,device: Callable) -> void:
	_catalog = catalog
	_body = body
	_device = device

func _regions(id: String,row: Dictionary,cut: Dictionary):
	if row.kind=="person":
		var body: Dictionary = _body.call(id,cut)
		return null if body.is_empty() else body
	if row.kind=="component":
		var solids := {}
		for k in row.geometry.solids: solids[k] = row.geometry.solids[k].box
		return solids
	var found = _device.call(id,cut)
	if found==null: return null
	if not found.regions.is_empty(): return found.regions
	var forms: Dictionary = _catalog.resolve(row.geometry,row.get("pose",""))
	if forms.get("status")!="ok": return null
	var regions := preload("../resources/geometry_catalog.gd").contact_boxes(forms.parts)
	return null if regions.is_empty() and found.required else regions

const Space = preload("index.gd")

func measure(view,root: String,spec: Dictionary,cut: Dictionary) -> Dictionary:
	var links: Array = view.chain(root,{},cut.at,cut.at)
	if links.is_empty(): return {"error":"vehicle_pose"}
	var frame := Space.transform(links,0.0)
	var scene := {"frame":frame,"bounds":spec.bounds,"rows":{},"zones":[],"inside":{},"cut":cut.duplicate(),"epsilon":spec.tolerance}
	var candidates: Dictionary = view.subtree([root])
	for id in view.nearby(frame*spec.bounds.grow(spec.tolerance)): candidates[id] = true
	for id in candidates:
		var row: Dictionary = view.rows[id]
		if not _relevant(row,root): continue
		var path: Array = view.chain(id,{},cut.at,cut.at)
		if path.is_empty(): return {"error":"local_pose/"+id}
		var local := frame.affine_inverse()*Space.transform(path,0.0)
		var zones = _regions(id,row,cut)
		if zones==null: return {"error":"missing_coverage/"+id}
		var volume := 0.0
		for box in zones.values(): volume += box.get_volume()
		for name in zones:
			var box: AABB = zones[name]
			var area: AABB = local*box
			if not spec.bounds.grow(spec.tolerance).intersects(area): continue
			if not row.placement.get("worn",false): scene.zones.append({"id":id,"zone":name,"box":box,"local":local,"area":area,"kind":row.kind})
			if row.kind=="component": continue
			var probes := _probes(box)
			for room in spec.get("rooms",{}):
				for probe in probes:
					var point: Vector3 = local*probe
					if not spec.rooms[room].has_point(point): continue
					var people: Dictionary = scene.inside.get_or_add(room,{})
					var local_dose: Dictionary = people.get_or_add(id,{"coverage":0.0,"point":frame*point,"kind":row.kind,"zones":{}})
					var portion := box.get_volume()/(volume*probes.size())
					local_dose.coverage += portion
					local_dose.zones[name] = local_dose.zones.get(name,0.0)+portion
	return scene

static func _probes(box: AABB) -> Array:
	var probes := []
	for i in 8: probes.append(box.get_center().lerp(box.get_endpoint(i),0.5))
	return probes

static func _relevant(row: Dictionary,root: String) -> bool:
	if row.kind=="component": return row.placement.get("host")==root
	return row.kind in ["person","device"]

static func location(track: Dictionary,at: int) -> Vector3:
	return track.origin+track.hit.normal*(track.hit.speed*float(at-track.start)/1000000.0)

func interval(view,root: String,spec: Dictionary,paths: Dictionary,cut: Dictionary,through: int,tracks: Array,pressure: Dictionary) -> Dictionary:
	var edges := [through]
	for path in paths.values():
		for knot in path:
			if knot.at>cut.at and knot.at<through and knot.at not in edges: edges.append(knot.at)
	edges.sort()
	var start := cut.duplicate()
	for edge in edges:
		var span := _segment(view,root,spec,paths,start,edge,tracks,pressure)
		if span.has("error") or not span.hit.is_empty() or span.exposure>=0: return span
		start.at = edge
	return {"edge":through,"exposure":-1,"hit":{}}

func _segment(view,root: String,spec: Dictionary,paths: Dictionary,cut: Dictionary,edge: int,tracks: Array,pressure: Dictionary) -> Dictionary:
	var dt: int = edge-cut.at
	var hull: Array = view.chain(root,paths,cut.at,edge)
	if hull.is_empty(): return {"error":"missing_host_path"}
	var sweep: AABB = Space.transform(hull,0)*spec.bounds
	var distance: float = Space.motion(hull,spec.bounds.position.length()+spec.bounds.size.length()).speed
	var candidates: Dictionary = view.subtree([root]+paths.keys())
	for id in view.nearby(sweep.grow(distance+spec.tolerance)): candidates[id] = true
	var result := {"edge":edge,"hit":{},"exposure":-1}
	for i in tracks.size():
		var t: Dictionary = tracks[i]
		var delta := Geometry.crossing(spec.bounds.grow(spec.tolerance),hull,[],location(t,cut.at),location(t,edge)-location(t,cut.at),dt,true)
		if delta>=0: result.hit[i] = cut.at+delta
	for id in candidates:
		var row: Dictionary = view.rows.get(id,{})
		if row.is_empty() or not _relevant(row,root): continue
		var chain: Array = view.chain(id,paths,cut.at,edge)
		if chain.is_empty(): return {"error":"missing_motion_basis"}
		var envelope: AABB = view.bounds.get(id,AABB(Space.transform(chain,0).origin,Vector3.ZERO))
		var radius := envelope.size.length()+envelope.get_center().distance_to(Space.transform(chain,0).origin)
		var reach: float = Space.motion(chain,radius).speed+radius
		if not sweep.grow(distance+spec.tolerance+reach).has_point(Space.transform(chain,0).origin): continue
		var zones = _regions(id,row,view.point)
		if zones==null: return {"error":"missing_coverage"}
		for name in zones:
			var box: AABB = zones[name]
			for i in (0 if row.placement.get("worn",false) else tracks.size()):
				var track: Dictionary = tracks[i]
				var point := location(track,cut.at)
				var token := JSON.stringify([id,name])
				var leaving: bool = token in track.visited and box.grow(spec.tolerance).has_point(Space.transform(chain,0).affine_inverse()*point)
				var delta := Geometry.crossing(box.grow(spec.tolerance) if leaving else box,chain,[],point,location(track,edge)-point,dt,leaving)
				if delta>=0: result.hit[i] = mini(result.hit.get(i,edge),cut.at+delta)
			if row.kind=="component": continue
			for p in ([] if row.placement.get("worn",false) else pressure.values()):
				var dt_line := _line_cross(box,chain,p,dt)
				if dt_line>0: result.exposure = Fixed.earlier(result.exposure,cut.at+dt_line)
			for room in spec.get("rooms",{}).values():
				for probe in _probes(box):
					var inside: bool = room.has_point(Space.transform(hull,0).affine_inverse()*(Space.transform(chain,0)*probe))
					var dt_room := Geometry.crossing(room,hull,chain,probe,Vector3.ZERO,dt,inside)
					if dt_room>0: result.exposure = Fixed.earlier(result.exposure,cut.at+dt_room)
	for stamp in result.hit.values(): result.edge = mini(result.edge,stamp)
	if result.exposure>=0: result.edge = mini(result.edge,result.exposure)
	return result

static func _line_cross(box: AABB,chain: Array,p: Dictionary,dt: int) -> int:
	var first := Space.transform(chain,0).affine_inverse()
	var start: Vector3 = first*p.point
	var normal: Vector3 = first.basis*p.normal
	var inside := Geometry.box_span(box,start,normal).x>=0
	var speed: float = Space.motion(chain,box.position.length()+box.size.length()).speed
	if speed==0: return -1
	var elapsed := 0
	while elapsed<=dt:
		var inv := Space.transform(chain,float(elapsed)/dt).affine_inverse()
		var origin: Vector3 = inv*p.point
		var direction: Vector3 = inv.basis*p.normal
		var span := Geometry.box_span(box,origin,direction)
		if (span.x>=0)!=inside: return elapsed
		var safe := 0.0
		if inside:
			var mid := origin+direction*((span.x+span.y)*0.5)
			var margin := (mid-box.position).min(box.end-mid)
			safe = margin[margin.min_axis_index()]
		else:
			var center := box.get_center()
			var closest := origin+direction*maxf(0.0,(center-origin).dot(direction))
			safe = center.distance_to(closest)-box.size.length()*0.5
		elapsed += maxi(1,floori(safe*dt/speed))
	return -1

static func trace(scene: Dictionary,hit: Dictionary,visited: Array) -> Dictionary:
	if not hit.get("point") is Vector3 or not hit.get("normal") is Vector3 or hit.normal.is_zero_approx(): return {"error":"contact_basis"}
	var inv: Transform3D = scene.frame.affine_inverse()
	var origin: Vector3 = inv*hit.point
	var ray: Vector3 = (inv.basis*hit.normal).normalized()
	var span := Geometry.box_span(scene.bounds.grow(scene.epsilon),origin,ray)
	if span.x<0 or span.x>scene.epsilon: return {"error":"outside_target"}
	var layers := {}
	var touching := []
	var region := AABB()
	if hit.get("region") is AABB: region = inv*hit.region
	for z in scene.zones:
		var key := JSON.stringify([z.id,z.zone])
		var pose: Transform3D = z.local.affine_inverse()
		var interval := Geometry.box_span(z.box,pose*origin,pose.basis*ray)
		if key in visited and z.box.grow(scene.epsilon).has_point(pose*origin):
			touching.append(key)
			continue
		var coverage := 1.0
		if region.has_volume():
			coverage = region.intersection(z.area).get_volume()
			if coverage<=0 and interval.x<0: continue
			if coverage>0 and interval.x<0:
				var corners: Vector3 = z.area.get_center()-origin
				var extent: float = z.area.size.dot(ray.abs())*0.5
				interval = Vector2(maxf(0,corners.dot(ray)-extent),maxf(0,corners.dot(ray)+extent))
			coverage = maxf(coverage,scene.epsilon*scene.epsilon*scene.epsilon)
		if interval.x<0 or interval.x>span.y: continue
		if layers.has(key) and layers[key].start<=interval.x: continue
		var p: Vector3 = origin+ray*interval.x
		var local: Vector3 = pose*p
		var inner: AABB = z.box.grow(-minf(scene.epsilon,z.box.size[z.box.size.min_axis_index()]*0.1))
		var location: Vector3 = z.local*local.clamp(inner.position,inner.end)
		layers[key] = {"id":z.id,"token":key,"kind":z.kind,"zone":z.zone,"start":interval.x,"weight":coverage,
			"point":scene.frame*location,"exit":scene.frame*(origin+ray*interval.y)}
	var ordered := layers.values()
	ordered.sort_custom(func(a,b):return a.start<b.start)
	return {"layers":ordered,"touching":touching,"exit":scene.frame*(origin+ray*span.y)}
