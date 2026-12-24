extends RefCounted
## The local sampling rule and denominator are shared by cabin and exterior
## exposure. A world-space sample has exactly one physical domain.
const Space = preload("index.gd")
const Geometry = preload("geometry.gd")
var _hulls := {}
var _view

func open(view, vehicles: Dictionary, models: Dictionary, at: int) -> String:
	_view = view
	for root in vehicles:
		var spec: Dictionary = models.get(vehicles[root],{})
		if spec.is_empty(): return "missing_vehicle_geometry"
		if spec.get("rooms",{}).is_empty(): continue
		var links: Array = view.chain(root,{},at,at)
		if links.is_empty(): return "missing_vehicle_frame"
		var frame := Space.transform(links,0.0)
		_hulls[root] = {"local":frame.affine_inverse(),"rooms":spec.rooms,
			"bounds":frame*spec.bounds.grow(spec.tolerance)}
	return ""

static func probes(box: AABB) -> Array:
	var points := []
	for i in 8: points.append(box.get_center().lerp(box.get_endpoint(i),0.5))
	return points

func _carrier(id: String) -> String:
	var owner: String = _view.rows[id].placement.get("host","")
	while not owner.is_empty():
		if _hulls.has(owner): return owner
		owner = _view.rows[owner].placement.get("host","")
	return ""

func _assign(point: Vector3,carrier: String) -> Dictionary:
	var owner := {}
	var contested := false
	for root in _hulls:
		var hull: Dictionary = _hulls[root]
		if not hull.bounds.has_point(point): continue
		var local: Vector3 = hull.local*point
		for room in hull.rooms:
			if not hull.rooms[room].has_point(local): continue
			if root==carrier: return {"root":root,"room":room}
			if not owner.is_empty(): contested = true
			owner = {"root":root,"room":room}
	if contested: return {"error":"overlapping_cabin_coverage"}
	return owner

func measure(id: String,frame: Transform3D,zones: Dictionary) -> Dictionary:
	var volume := 0.0
	for box in zones.values(): volume += box.get_volume()
	var outside := []
	var inside := {}
	var carrier := _carrier(id)
	for name in zones:
		var box: AABB = zones[name]
		if not box.has_volume(): return {"error":"invalid_exposure_region"}
		var points := probes(box)
		var weight := box.get_volume()/(points.size()*volume)
		for probe in points:
			var point: Vector3 = frame*probe
			var owner := _assign(point,carrier)
			if owner.has("error"): return owner
			if owner.is_empty():
				outside.append({"point":point,"local":probe,"zone":name,"weight":weight})
				continue
			var rooms: Dictionary = inside.get_or_add(owner.root,{})
			var area: Dictionary = rooms.get_or_add(owner.room,{"coverage":0.0,"point":point,
				"kind":_view.rows[id].kind,"zones":{}})
			area.coverage += weight
			area.zones[name] = area.zones.get(name,0.0)+weight
	return {"outside":outside,"inside":inside}

# Only the next deadline uses alternatives. A rejected move leaves its
# link at the start while other links may still reach the common cut.
static func variants(chain: Array) -> Array:
	var paths := [chain]
	for i in chain.size():
		var pair: Array = chain[i]
		if pair[0]==pair[1]: continue
		for j in paths.size():
			var held: Array = paths[j].duplicate()
			held[i] = [pair[0],pair[0]]
			paths.append(held)
	return paths

static func room_paths(view,fleet: Dictionary,models: Dictionary,paths: Dictionary,at: int,end: int) -> Dictionary:
	var rooms := []
	for id in fleet:
		var hull: Array = view.chain(id,paths,at,end)
		if hull.is_empty() or not models.has(fleet[id]): return {"error":"missing_vehicle_path"}
		for frame in variants(hull):
			for box in models[fleet[id]].get("rooms",{}).values():
				rooms.append({"hull":frame,"box":box,"root":id})
	return {"rooms":rooms}

static func crossing(rooms: Array,chain: Array,box: AABB,dt: int) -> int:
	if rooms.is_empty() or dt<=0: return -1
	var earliest := -1
	var points := probes(box)
	for path in variants(chain):
		var start := Space.transform(path,0.0)
		var motion: float = Space.motion(path,box.position.length()+box.size.length()).speed
		var swept := (start*box).grow(motion)
		for room in rooms:
			var bounds: AABB = room.box
			var frame := Space.transform(room.hull,0.0)
			var reach: float = Space.motion(room.hull,bounds.position.length()+bounds.size.length()).speed
			if not Space.meets(swept,(frame*bounds).grow(reach)): continue
			for point in points:
				var inside := bounds.has_point(frame.affine_inverse()*(start*point))
				var step := Geometry.crossing(bounds,room.hull,path,point,Vector3.ZERO,dt,inside)
				if step>0 and (earliest<0 or step<earliest): earliest = step
	return earliest
