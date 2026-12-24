extends RefCounted
## G3. Ranges are measured at the common cut. Only a change of coverage
## splits a stable interval. In particular a moving point that stays inside
## the same region does not start a new dose.
const Space = preload("index.gd")
const Partition = preload("exposure_partition.gd")
const MaterialGrid = preload("../structures/solids.gd")
const Geometry = preload("geometry.gd")

var _view
var _zones
var _surfaces := []
var _rooms := []
var _exteriors := []
var _paths: Dictionary
var _partition = Partition.new()
var _at: int
var _dt: int
var _edge: int

func open(view,zones,models: Dictionary,scene: Dictionary,paths: Dictionary,through: int) -> String:
	_view = view
	_zones = zones
	_paths = paths
	_at = scene.cut.at
	_dt = through-_at
	_edge = through
	var error: String = _partition.open(view,scene.vehicles,models,_at)
	if error!="": return error
	var cabins := Partition.room_paths(view,scene.vehicles,models,paths,_at,through)
	if cabins.has("error"): return cabins.error
	_rooms = cabins.rooms
	for root in scene.vehicles:
		var spec: Dictionary = models[scene.vehicles[root]]
		var hull: Array = view.chain(root,paths,_at,through)
		for key in spec.parts:
			var part: Dictionary = spec.parts[key]
			var gate: Dictionary = part.get("passage",{})
			if not gate.has("exterior"): continue
			var face := preload("../resources/vehicle_catalog.gd").mouth(part)
			_exteriors.append({"root":root,"gate":key,"chain":hull+[[part.frame,part.frame]],
				"probe":face.probe,"normal":face.normal,"skip":preload("../vehicles/structure.gd").identity(root,key)})
	for id in scene.entities:
		if not preload("field_geometry.gd").blocks(scene.entities[id]): continue
		var solid: Dictionary = view.moving(id,paths,_at,through)
		if solid.status!="ok": return "missing_material_path"
		for piece in solid.parts:
			if "physical" not in piece.shape.uses: continue
			var versions := []
			for variant in Partition.variants(piece.path):
				var shape: Dictionary = piece.duplicate()
				shape.path = variant
				shape.speed = Space.motion(variant,shape.shape.extent).speed
				versions.append(shape)
			_surfaces.append({"entity":id,"part":piece.part,"box":piece.box.grow(piece.speed),"versions":versions})
	return ""

# The provisional survey covers both moving and stationary links. E2
# returns the winning curves before the cut is published. A held link
# has no row in reached. No next-round jobs are consulted here.
const Track = preload("../world/trajectory.gd")
static func confirm(paths: Dictionary,prediction: Dictionary,begin: int,end: int) -> String:
	for id in paths:
		if not prediction.has(id): return "unplanned_field_motion/"+id
		for sample in paths[id]:
			if sample.at>begin and sample.at<end: return "unbounded_field_turn/"+id
		for at in [begin,end]:
			var actual := Track.interpolate(paths[id],at)
			var predicted := Track.interpolate(prediction[id],at)
			if actual.is_empty() or predicted.is_empty() or actual.get("host","")!=predicted.get("host",""):
				return "missing_field_interval/"+id
			if actual.point!=predicted.point or actual.get("basis",Basis.IDENTITY)!=predicted.get("basis",Basis.IDENTITY):
				return "changed_field_motion/"+id
	return ""

func _range(field: Dictionary,chain: Array,probe: Vector3,speed: float) -> bool:
	var initial := false
	var elapsed := 0
	while elapsed<=_edge-_at:
		var ratio := 0.0 if _dt==0 else float(elapsed)/_dt
		var point := Space.transform(chain,ratio)*probe
		var gap: float = point.distance_to(field.point)-field.radius
		if elapsed==0: initial = gap<=0.0
		elif (gap<=0.0)!=initial:
			_edge = _at+elapsed
			break
		if speed==0 or absf(gap)>speed: break
		elapsed += maxi(1,floori(absf(gap)*_dt/speed))
	return initial

# The separating distance between a segment and a convex solid bounds
# how far either endpoint or the solid can move before occlusion changes.
func _blocks(piece: Dictionary,source: Vector3,chain: Array,probe: Vector3,speed: float) -> bool:
	var rate: float = speed+piece.speed
	var initial := false
	var elapsed := 0
	while elapsed<=_edge-_at:
		var ratio := 0.0 if _dt==0 else float(elapsed)/_dt
		var point := Space.transform(chain,ratio)*probe
		var body := Geometry.sample(piece,ratio)
		var hit := Geometry.clip(body,source,point)
		var blocked: bool = not hit.is_empty() and hit.enter<1.0 and hit.exit>0.0
		if elapsed==0: initial = blocked
		elif blocked!=initial:
			_edge = _at+elapsed
			break
		if rate==0 or _dt==0: break
		var ray := {"points":[source,point],"edges":[Vector2i(0,1)],"normals":[],"faces":[],"radius":0.0}
		var margin := absf(Geometry.separate(ray,body).gap)
		if margin>rate: break
		elapsed += maxi(1,floori(margin*_dt/rate))
	return initial

func _exposed(field: Dictionary,chain: Array,probe: Vector3,skip: String,own_piece := "") -> bool:
	var options := Partition.variants(chain)
	var speed: float = Space.motion(chain,probe.length()).speed
	var in_range := false
	for path in options:
		in_range = _range(field,path,probe,Space.motion(path,probe.length()).speed)
	if not in_range: return false
	var box := AABB(field.point,Vector3.ZERO).expand(Space.transform(chain,0.0)*probe).grow(speed)
	for surface in _surfaces:
		if surface.entity==skip and (own_piece.is_empty() or surface.part==own_piece): continue
		if not Space.meets(box,surface.box): continue
		var blocked := false
		for piece in surface.versions:
			for path in options:
				blocked = _blocks(piece,field.point,path,probe,Space.motion(path,probe.length()).speed)
		if blocked: return false
	return true

func _room_edges(chain: Array,zones: Dictionary) -> void:
	if _dt==0: return
	for box in zones.values():
		var step := Partition.crossing(_rooms,chain,box,_dt)
		if step>0: _edge = mini(_edge,_at+step)

func survey(fields: Dictionary,scene: Dictionary) -> Dictionary:
	var exposed := {}
	for id in scene.entities:
		var kind: String = scene.entities[id]
		if kind not in ["person","device"]: continue
		var row: Dictionary = _view.rows.get(id,{})
		if row.is_empty(): return {"error":"missing_field_object"}
		var chain: Array = _view.chain(id,_paths,_at,_at+_dt)
		if chain.is_empty(): return {"error":"missing_field_pose"}
		var revision := {"epoch":-1}
		var zones = _zones.regions(id,row,scene.cut,revision)
		if zones==null: return {"error":"missing_exposure_shape"}
		if zones.is_empty(): continue
		var frame := Space.transform(chain,0.0)
		var extent := 0.0
		for volume in zones.values(): extent = maxf(extent,volume.position.length()+volume.size.length())
		var reach: float = extent+Space.motion(chain,extent).speed
		var nearby := fields.keys().filter(func(key):return frame.origin.distance_to(fields[key].point)<=fields[key].radius+reach)
		if nearby.is_empty(): continue
		var domains: Dictionary = _partition.measure(id,frame,zones)
		if domains.has("error"): return domains
		_room_edges(chain,zones)
		for key in nearby:
			var field: Dictionary = fields[key]
			var weights := {}
			var total := 0.0
			var first := Vector3.ZERO
			for sample in domains.outside:
				if not _exposed(field,chain,sample.local,id): continue
				if total==0: first = sample.point
				weights[sample.zone] = weights.get(sample.zone,0.0)+sample.weight
				total += sample.weight
			if total>0:
				exposed.get_or_add(key,{})[id] = {"point":first,"weight":total,"zones":weights,
					"epoch":revision.epoch,"to":"H4" if kind=="person" else "E5"}
	var passages := {}
	for key in fields:
		var field: Dictionary = fields[key]
		if not field.get("supply",false): continue
		for gate in _exteriors:
			if not _exposed(field,gate.chain,gate.probe,gate.skip): continue
			if not _outside_cabins(gate): continue
			var facing := false
			for path in Partition.variants(gate.chain):
				facing = _faces(field.point,path,gate.probe,gate.normal)
			if facing: passages.get_or_add(key,[]).append({"root":gate.root,"gate":gate.gate})
	var heating := {}
	if scene.has("material_step"):
		heating = _heated_faces(fields,scene.material_step)
	return {"edge":_edge,"exposed":exposed,"passages":passages,"heating":heating}

# G6 already establishes that the signed face is outside its own
# compartments, including a flush outward face. Other hulls may move.
func _outside_cabins(gate: Dictionary) -> bool:
	var exposed := true
	var position: Vector3 = Space.transform(gate.chain,0.0)*gate.probe
	for room in _rooms:
		if room.root==gate.root: continue
		var inside: bool = room.box.has_point(Space.transform(room.hull,0.0).affine_inverse()*position)
		if inside: exposed = false
		if _dt==0: continue
		for path in Partition.variants(gate.chain):
			var step := Geometry.crossing(room.box,room.hull,path,gate.probe,Vector3.ZERO,_dt,inside)
			if step>0: _edge = mini(_edge,_at+step)
	return exposed

# From the back of the plate there is no exterior inlet. Even inside a
# stationary field a turn can bring this face into or out of range.
func _faces(point: Vector3,path: Array,probe: Vector3,normal: Vector3,flush := true) -> bool:
	var start := Space.transform(path,0.0)
	var travel: float = Space.motion(path,probe.length()).speed
	var turn := 0.0
	for pair in path:
		if pair[0].basis!=pair[1].basis:
			var rotation: Quaternion = pair[0].basis.get_rotation_quaternion().inverse()*pair[1].basis.get_rotation_quaternion()
			turn += 2.0*atan2(Vector3(rotation.x,rotation.y,rotation.z).length(),absf(rotation.w))
	var rate := travel+turn*(point.distance_to(start*probe)+travel)
	var elapsed := 0
	var initial := false
	while elapsed<=_edge-_at:
		var pose := start if elapsed==0 else Space.transform(path,float(elapsed)/_dt)
		var side := (point-pose*probe).dot(pose.basis*normal)
		var facing := side>=0 if flush else side>0
		if elapsed==0: initial = facing
		elif initial!=facing:
			_edge = _at+elapsed
			break
		if rate==0 or absf(side)>rate: break
		elapsed += maxi(1,floori(absf(side)*_dt/rate))
	return initial

# P09f. A fixed material cell presents at most six faces, but receives
# only one contribution from a given exterior source. Test the centre
# of the exposed face, not the centre of the wall or its world bounds.
func _heated_faces(fields: Dictionary,step: float) -> Dictionary:
	var hits := {}
	for surface in _surfaces:
		var id: String = surface.entity
		var row: Dictionary = _view.rows[id]
		if row.kind!="fixture" or not row.geometry.has("solids"): continue
		var name: String = surface.part
		var plate: AABB = row.geometry.solids[name].box
		var chain: Array = _view.chain(id,_paths,_at,_at+_dt)
		var local: Transform3D = Space.transform(chain,0.0).affine_inverse()
		var travel: float = surface.versions.front().speed
		for key in fields:
			var field: Dictionary = fields[key]
			if not field.get("thermal",false): continue
			if not Space.meets(surface.box,AABB(field.point,Vector3.ZERO).grow(field.radius)): continue
			# Enlarge the query window only. The actual cell is clipped to
			# surviving material, never to a changing measurement window.
			var window := AABB(local*field.point,Vector3.ZERO).grow(field.radius+travel+step).intersection(plate)
			if not window.has_volume(): continue
			for address in MaterialGrid.cells(window,step):
				var grid := MaterialGrid.grid_box(address,step)
				var tile := grid.intersection(plate)
				if not tile.has_volume(): continue
				if _heated_tile(field,id,name,chain,plate,tile,grid):
					hits.get_or_add(id,{}).get_or_add(key,[]).append({"piece":name,"address":address})
	return hits

func _heated_tile(field: Dictionary,id: String,piece: String,chain: Array,plate: AABB,tile: AABB,grid: AABB) -> bool:
	for axis in 3:
		for signum in [-1,1]:
			var face: float = plate.position[axis] if signum<0 else plate.end[axis]
			# At a common plane the grid cell on the material side owns the face.
			if signum<0 and (face<grid.position[axis] or face>=grid.end[axis]): continue
			if signum>0 and (face<=grid.position[axis] or face>grid.end[axis]): continue
			var probe := tile.get_center()
			probe[axis] = face
			var normal := Vector3.ZERO
			normal[axis] = signum
			var facing := false
			for path in Partition.variants(chain):
				facing = _faces(field.point,path,probe,normal,false)
			if facing and _exposed(field,chain,probe,id,piece): return true
	return false
