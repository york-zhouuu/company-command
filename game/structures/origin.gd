extends RefCounted
## Immutable material coordinates. Only H1 issues a closure for one use.
const Solid = preload("solids.gd")
var _map: Dictionary
var _kit: Dictionary
var _world
var _phase = "ready"

func _init(snapshot: Dictionary, kit: Dictionary, world) -> void:
	_map = snapshot
	_kit = kit
	_world = world

func phase(value: String) -> void:
	_phase = value

func close() -> void:
	_phase = "closed"
	_world = null
	_map = {}

func material_use(cut: Dictionary, ids: Array) -> Callable:
	var approved = {}
	for key in ids:
		if _map.origins.has(key):
			approved[key] = true
	return _query.bind(cut.duplicate(),approved)

func _query(kind: String, key: String, request: Dictionary, cut: Dictionary, permitted: Dictionary) -> Dictionary:
	if _phase in ["closed","history","finished"] or not _world.valid_point(cut):
		return {"status":"obsolete"}
	if not permitted.has(key):
		return {"status":"out_of_scope"}
	var part: Dictionary = _map.origins[key]
	var result = {"status":"ok","at":cut.duplicate(),"revision":_map.revision,"source":key}
	match kind:
		"original":
			result.member = part.duplicate(true)
		"connections","support_region":
			var area = {key:true}
			var todo = [key]
			while not todo.is_empty():
				var current = todo.pop_back()
				for neighbor in _map.graph.neighbors[current]:
					if not area.has(neighbor):
						area[neighbor] = true
						if kind == "support_region":
							todo.append(neighbor)
			result.nodes = {}
			result.joints = []
			result.loads = {}
			for id in area:
				result.nodes[id] = _map.graph.nodes[id].duplicate(true)
				if _map.loads.has(id):
					result.loads[id] = _map.loads[id].duplicate(true)
			for joint in _map.graph.joints:
				if area.has(joint.a) and area.has(joint.b) and (kind=="support_region" or key in [joint.a,joint.b]):
					result.joints.append(joint.duplicate(true))
		"intersect":
			result.portions = []
			for piece in part.pieces:
				var hit = piece.duplicate(true)
				if request.get("point") is Vector3:
					if not piece.box.has_point(request.point):
						continue
				elif request.get("a") is Vector3 and request.get("b") is Vector3:
					var interval = Solid.segment(piece.box,request.a,request.b)
					if interval.is_empty():
						continue
					hit.interval = interval
					hit.length = (interval[1]-interval[0])*request.a.distance_to(request.b)
				elif request.get("region") is AABB:
					if not piece.box.intersects(request.region):
						continue
					hit.box = piece.box.intersection(request.region)
					if request.has("planes"):
						hit.faces = Solid.clip(hit.box,request.planes)
						if hit.faces.is_empty():
							continue
				else:
					return {"status":"invalid_extent"}
				result.portions.append(hit)
			if request.has("a"):
				result.portions.sort_custom(func(a,b): return a.interval[0]<b.interval[0])
			result.error = _kit.precision
		"material_window":
			if not request.get("region") is AABB:
				return {"status":"invalid_extent"}
			result.sides = part.sides.duplicate()
			result.frame = part.frame
			result.seams = _map.graph.neighbors[key].duplicate()
			result.cells = []
			var step: float = _kit.cell
			var window: AABB = request.region.intersection(part.bounds)
			var expanded = window.grow(step).intersection(part.bounds)
			for addr in Solid.cells(expanded,step):
				var region = Solid.grid_box(addr,step)
				var samples = []
				for piece in part.pieces:
					if region.intersects(piece.box):
						samples.append(Solid.fragment(piece,region.intersection(piece.box)))
				result.cells.append({"address":addr,"chunk":Vector3i((Vector3(addr)/_kit.block).floor()),
					"border":not region.intersects(window),"pieces":samples})
			result.covered = window
		_:
			return {"status":"invalid_use"}
	return result

func contact(request: Dictionary, cut: Dictionary, role: String) -> Dictionary:
	if _phase!="running" or _world==null or cut!=_world.cursor() or role not in ["D2","E3"]:
		return {"status":"obsolete"}
	return _locate(request,cut)

func original(request: Dictionary,cut: Dictionary,station: Dictionary) -> bool:
	if _world==null or request.get("use")!="operate": return false
	var answer := _locate(request,cut)
	if answer.get("status")!="ok": return false
	var observed: Dictionary = station.duplicate()
	observed.at = observed.at.duplicate()
	observed.at.run = cut.run
	return answer==observed

func _locate(request: Dictionary, cut: Dictionary) -> Dictionary:
	var purpose = request.get("use")
	if purpose not in ["passage","operate"] or not request.get("point") is Vector3 or not request.point.is_finite():
		return {"status":"invalid_extent"}
	var point: Vector3 = request.point
	var matches := []
	var selected: String = request.get("part","")
	if request.get("actor","")=="" or (selected=="" and purpose!="operate"): return {"status":"unlocated"}
	for id in _map.contacts:
		var ref: Dictionary = _map.contacts[id]
		if selected!="" and selected not in [id,ref.part,ref.get("host")]: continue
		if purpose=="operate":
			if not ref.has("controls"): continue
			var found := _surface(id,ref,request,cut)
			matches.append_array(found)
		elif ref.region.grow(_kit.precision).has_point(point):
			_passage(id,request,cut,matches)
	if purpose=="passage" and _map.origins.has(selected):
		for id in _world.derived_from(selected,cut):
			_passage(id,request,cut,matches)
	if matches.size()!=1: return {"status":"ambiguous" if matches.size()>1 else "no_contact"}
	return matches.front()

func _passage(id: String, request: Dictionary, cut: Dictionary, matches: Array) -> void:
	var row: Dictionary = _world.row_at(id,cut)
	var opening: Dictionary = row.get("passage",{})
	if not row.get("present",false) or not opening.get("open",false): return
	if request.get("side") not in opening.get("sides",[]) or not opening.region.grow(_kit.precision).has_point(request.point): return
	matches.append({"status":"ok","at":cut.duplicate(),"resource":id,"capacity":row.capacity,
		"open":true,"handle":opening.get("handle",request.point),"revision":opening.get("revision",0)})

func _surface(id: String, ref: Dictionary, request: Dictionary, cut: Dictionary) -> Array:
	var part: Dictionary = _world.row_at(ref.part,cut)
	var leaf: Dictionary = part.get("structure",{})
	var hinge: Dictionary = leaf.get("hinge",{})
	if not part.get("present",false) or hinge.get("aperture")!=id or leaf.get("loose",false) or leaf.get("inactive",false): return []
	if hinge.model!=request.get("model") or hinge.version!=request.get("version"): return []
	var host: Dictionary = _world.row_at(hinge.host,cut)
	if not leaf.pieces.any(func(p):return p.box.intersects(hinge.attachment)): return []
	if not host.get("present",false) or not host.structure.pieces.any(func(p):return p.box.intersects(hinge.mount)): return []
	var actor: Dictionary = _world.location(request.get("actor",""),cut)
	if not actor.has("point"): return []
	var offset: Vector3 = hinge.rest.affine_inverse()*actor.point
	var side := 0 if offset.z<leaf.bounds.get_center().z else 1
	if hinge.flipped: side = 1-side
	if side not in request.get("sides",[0,1]): return []
	var matches := []
	for key in ref.controls:
		if request.get("face",key)!=key: continue
		var face: Dictionary = ref.controls[key]
		var surface: String = hinge.host if face.get("fixed",false) else ref.part
		if request.get("part","") not in ["",surface,id,ref.part] or request.get("label",face.label)!=face.label: continue
		var member: Dictionary = host.structure if surface==hinge.host else leaf
		if member.get("loose",false) or member.get("inactive",false): continue
		var frame: Transform3D = member.frame
		var local: Vector3 = request.get("grip",frame.affine_inverse()*request.point)
		if side not in face.sides: continue
		var radius: float = maxf(_kit.precision,request.get("error",0.0))
		if not face.box.grow(radius).has_point(local): continue
		var intact := false
		for piece in member.pieces:
			var patch: AABB = face.box.intersection(piece.box)
			if not patch.has_volume(): continue
			var near: Vector3 = local.clamp(patch.position,patch.end)
			if near.distance_to(local)>radius or actor.point.distance_to(frame*near)>request.get("reach",INF): continue
			if (actor.point-frame*near).dot(frame.basis*face.normal)<-_kit.precision: continue
			local = near
			intact = true
			break
		if not intact: continue
		matches.append({"status":"ok","at":cut.duplicate(),"part":ref.part,"host":hinge.host,"resource":id,
			"group":[hinge.drive,"drive"],"members":hinge.members.duplicate(),"surface":surface,"station":[surface,face.group],"capacity":face.capacity,"face":key,"side":side,
			"local":local,"handle":frame*local,"normal":frame.basis*face.normal,
			"revision":[leaf.revision,host.structure.revision,hinge.fraction,hinge.locked]})
	return matches
