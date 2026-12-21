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
				var region = AABB(Vector3(addr)*step,Vector3.ONE*step)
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

func contact(part: String, side: String, point: Vector3, cut: Dictionary, role: String) -> Dictionary:
	if _phase != "running" or _world == null or cut != _world.cursor() or not role in ["D2","E3"]:
		return {"status":"obsolete"}
	var matches = []
	for id in _map.contacts:
		var item: Dictionary = _map.contacts[id]
		if not part in [item.part,id] or not side in item.sides:
			continue
		if item.region.grow(_kit.precision).has_point(point):
			matches.append(id)
	var breach_matches = []
	for id in _world.derived_from(part,cut):
		var link: Dictionary = _world.row_at(id,cut).get("passage",{})
		if link.get("open",false) and side in link.get("sides",[]) and link.region.grow(_kit.precision).has_point(point):
			breach_matches.append(id)
	if not breach_matches.is_empty():
		matches = breach_matches
	if matches.size()!=1:
		return {"status":"ambiguous" if matches.size()>1 else "no_contact"}
	var row: Dictionary = _world.row_at(matches[0],cut)
	if not row.get("present",false) or not row.has("passage"):
		return {"status":"expired"}
	var opening: Dictionary = row.passage
	return {"status":"ok","at":cut.duplicate(),"resource":matches[0],"open":opening.open,
		"handle":opening.get("handle",point),"capacity":row.capacity}
