extends RefCounted
## A site is an oriented modular plan. The site group uses one material
## frame; adjoining plots share that frame, including detached corridors.
const Solid = preload("solids.gd")
const Frame = preload("frame.gd")
const Kit = preload("../resources/building_kit.gd")
const Mechanism = preload("../resources/interaction_rules.gd")
var mechanisms := {}
var kit
var parts = {}
var spaces = {}
var contacts = {}
var locations = {}
var openings = {}
var routes = {}
var requirements = {}
var cell_boxes = {}
var faults = ""
var prefix = ""
var shift = Vector3.ZERO
var plan = {}
var site = {}
var claimed = {}
var sources = {}
var initial = {}
var voids = {}
var bounds = {}

func _init(resources) -> void:
	kit = resources

func _fail(reason: String) -> void:
	if faults.is_empty():
		faults = prefix + "/" + reason

func _space(key: String, category: String, host: String, point: Vector3) -> void:
	if spaces.has(key):
		if spaces[key].category != category or spaces[key].host != host:
			_fail("space_collision/"+key)
		return
	spaces[key] = {"category":category,"host":host,"point":point,"regions":[]}

func _piece(name: String, role: String, box: AABB, sides: Array, walk := false, foundation := false, axis := 1, transform := Transform3D.IDENTITY) -> String:
	var key = prefix + "/" + name
	if not faults.is_empty():
		return ""
	if parts.has(key) or spaces.has(key) or not Kit.positive(box.size):
		_fail("invalid_volume/"+name)
		return ""
	var spec: String = plan.get("profiles",{}).get(role,role)
	# Dimensions and layer cuts always stay in the original local axes.
	var frame = Transform3D(Basis.IDENTITY, shift)*transform*Transform3D(Basis.IDENTITY,box.position)
	var local = AABB(Vector3.ZERO,box.size)
	var layers: Array = kit.strata(spec,local)
	if layers.is_empty():
		_fail("missing_profile_or_size/"+role)
		return ""
	var member = {"source":key,"key":key,"frame":frame,"profile":spec,"role":role,"axis":axis,
		"base":shift.y+plan.get("base",0.0)-plan.slab, "foundation":foundation,
		"walk":walk,"sides":sides.duplicate(),"material":layers[0].material,"pieces":layers,
		"prototype":layers.duplicate(true),"bounds":local,"wear":0.0,"revision":0,
		"grid":Vector3.ZERO, "inactive":false, "datum":local.position}
	member.rating = Solid.section(layers,axis,kit.data)
	for cut in plan.get("cuts",{}).get(name,[]):
		if not cut is AABB or not local.encloses(cut):
			_fail("invalid_initial_cut/"+name)
			return ""
		layers = Solid.trim(layers,cut)
	member.pieces = layers
	if layers.is_empty() or Solid.islands(layers,0.0).size() != 1:
		_fail("disconnected_initial_member/"+name)
		return ""
	member.datum = layers.front().box.position
	parts[key] = member
	return key

func _route(a: String,b: String,opening: Dictionary) -> void:
	routes.get_or_add(a,[]).append({"to":b,"via":opening})
	if not opening.get("one_way",false):
		routes.get_or_add(b,[]).append({"to":a,"via":opening})

func _portal(id: String, span: float, height: float, w: float, t: Transform3D, sides: Array, door: Dictionary) -> void:
	var left: float = door.get("left",0.0)
	var low: float = door.get("sill",0.0)
	var width: float = door.get("width",0.0)
	var high: float = low + door.get("height",0.0)
	var jamb: float = door.get("frame",0.0)
	if left < 0 or high > height or low < 0 or left+width > span or high-low <= jamb or width <= 2*jamb or jamb < 0:
		_fail("opening/"+id)
		return
	var fills = [
		["left","wall",0.0,0.0,left,height],
		["right","wall",left+width,0.0,span-left-width,height],
		["sill","sill",left,0.0,width,low],
		["head","lintel",left,high,width,height-high],
		["jambL","frame",left,low,jamb,high-low],
		["jambR","frame",left+width-jamb,low,jamb,high-low],
		["top","frame",left+jamb,high-jamb,width-2*jamb,jamb]]
	for f in fills:
		if f[4] <= 0 or f[5] <= 0:
			continue
		_piece(id+"/"+f[0],f[1],AABB(Vector3(f[2],f[3],0),Vector3(f[4],f[5],w)),sides,false,false,0 if f[1]=="lintel" else 1,t)
	var gap = AABB(Vector3(left+jamb,low,0),Vector3(width-2*jamb,high-low-jamb,w))
	var source = prefix+"/"+id
	var open: bool = door.get("open",not door.has("leaf"))
	if not open and not door.has("leaf"):
		_fail("missing_closure/"+id)
		return
	var leaf = ""
	var rule: Dictionary = {}
	var host := ""
	var rest := Transform3D(Basis.IDENTITY,shift)*t*Transform3D(Basis.IDENTITY,gap.position)
	if door.get("operable",false) and not door.has("mechanism"):
		_fail("missing_mechanism/"+id)
		return
	if door.has("mechanism"):
		rule = mechanisms.get(door.mechanism,{})
		host = source+"/"+door.get("anchor","")
		if rule.is_empty() or not door.has("leaf") or not parts.has(host) or parts[host].role!="frame":
			_fail("unknown_mechanism_or_host/"+id)
			return
		if door.get("locked",false) and open or rule.has("power") and door.get("supply","")=="":
			_fail("invalid_initial_drive/"+id)
			return
		var motion := Mechanism.pose(rule,1.0)
		var endpoint := Transform3D(Basis.IDENTITY,gap.position)*motion*Transform3D(Basis.IDENTITY,-gap.position)
		if door.has("pose") and not endpoint.is_equal_approx(door.pose):
			_fail("inconsistent_endpoint/"+id)
			return
		door = door.duplicate(true)
		door.pose = endpoint
	if door.has("leaf"):
		var posed = t
		if open:
			if not door.get("pose") is Transform3D:
				_fail("open_pose/"+id)
				return
			posed = t*door.pose
		leaf = _piece(id+"/leaf",door.leaf,gap,sides,false,false,1,posed)
		if not leaf.is_empty():
			parts[leaf].hinge = {"rest":Transform3D(Basis.IDENTITY,shift)*t,"pose":door.get("pose",Transform3D.IDENTITY)}
	if not rule.is_empty() and not leaf.is_empty():
		var anchor: Dictionary = parts[host]
		var mount: AABB = anchor.frame.affine_inverse()*rest*rule.mount
		if not anchor.pieces.any(func(piece):return piece.box.intersects(mount)):
			_fail("missing_anchor_material/"+id)
			return
		if not parts[leaf].pieces.any(func(piece):return piece.box.intersects(rule.mount)):
			_fail("missing_leaf_attachment/"+id)
			return
		for key in rule.controls:
			var face: Dictionary = rule.controls[key].duplicate(true)
			var member: Dictionary = anchor if face.get("fixed",false) else parts[leaf]
			if not member.pieces.any(func(piece):return piece.box.intersects(face.box)):
				_fail("missing_control_material/"+id)
				return
			member.get_or_add("controls",{})[key] = face
		anchor.get_or_add("joints",{})[leaf] = mount
		parts[leaf].hinge = {"flipped":id.ends_with("/z"),"controls":rule.controls.duplicate(true),"model":door.mechanism,"version":rule.version,"host":host,"aperture":source,"rest":rest,
			"mount":mount,"attachment":rule.mount,"supply":door.get("supply",""),"feed_host":door.get("supply_mount",host),"fraction":1.0 if open else 0.0,"locked":door.get("locked",false)}
	var region: AABB = Transform3D(Basis.IDENTITY,shift)*t*gap
	var link = {"axis":0 if absf(t.basis.z.x)>absf(t.basis.z.z) else 2,"key":source,"sides":sides,"region":region,"leaf":leaf,"width":gap.size.x,"height":gap.size.y,
		"open":open,"unrestricted":true,"operable":door.get("operable",false),"methods":door.get("methods",[]),
		"directions":door.get("directions",[]),"one_way":door.get("one_way",false),"sill":low,
		"capacity":int(door.get("capacity",1)),"handle":door.get("handle",region.get_center())}
	if not rule.is_empty() and not leaf.is_empty():
		link.operable = true
		link.mechanism = door.mechanism
		var drive: String = source if not door.has("drive") else prefix+"/drive/"+door.drive
		link.drive = drive
		parts[leaf].hinge.drive = drive
	openings[source] = link
	contacts[source] = {"part":leaf,"region":region,"sides":sides}
	if not rule.is_empty():
		contacts[source].controls = rule.controls.duplicate(true)
		contacts[source].host = host
		contacts[source].drive = link.drive

func _edge(level: String, id: String, a: String, b: String, origin: Vector3, size: float, along_z: bool, height: float) -> void:
	if a == b:
		return
	var width: float = plan.wall
	var rotation = Basis(Vector3.UP,-PI/2) if along_z else Basis.IDENTITY
	# X edges own corner volumes. Z edges stop at their inner faces.
	var delta = width*0.5
	var first_x = not along_z and origin.x == 0.0
	var last_x = not along_z and is_equal_approx(origin.x+size,bounds[prefix.trim_prefix("building/")].size.x)
	var start = origin + (Vector3(delta,0,delta) if along_z else Vector3(-delta if first_x else 0.0,0,-delta))
	var span = size-width if along_z else size + (delta if first_x else 0.0) + (delta if last_x else 0.0)
	var t = Transform3D(rotation,start)
	var key = level+"/"+id
	var world_face = shift + origin
	var shared = JSON.stringify([snappedf(world_face.x,kit.data.precision),snappedf(world_face.y,kit.data.precision),snappedf(world_face.z,kit.data.precision),along_z,size])
	var door: Dictionary = plan.get("openings",{}).get(key,{})
	if not door.is_empty():
		claimed[prefix+"/"+key] = true
	if sources.has(shared):
		var prior = sources[shared]
		if prior.door != door or prior.height != height or prior.w != width or prior.group != site.group:
			_fail("incompatible_seam/"+key)
			return
		for side in [0,1]:
			var other = [a,b][side]
			if not other.ends_with("/outside"):
				if not prior.sides[side].ends_with("/outside"):
					_fail("overlapping_plot/"+key)
					return
				prior.sides[side] = other
		for member in prior.members:
			parts[member].sides = prior.sides
		if openings.has(prior.id):
			openings[prior.id].sides = prior.sides
			contacts[prior.id].sides = prior.sides
		return
	var sides = [a,b]
	var before = parts.size()
	if door.is_empty():
		_piece(key,"wall",AABB(Vector3.ZERO,Vector3(span,height,width)),sides,false,false,1,t)
	else:
		_portal(key,span,height,width,t,sides,door)
	sources[shared] = {"id":prefix+"/"+key,"w":width,"height":height,"door":door,"group":site.group,
		"members":parts.keys().slice(before),"sides":sides}

func _adj(level: Dictionary,x: int,z: int) -> String:
	if z < 0 or z >= level.rooms.size() or x < 0 or x >= plan.x.size():
		return prefix+"/outside"
	var label: String = level.rooms[z][x]
	return prefix+"/"+level.id+"/room/"+label if label != "" else prefix+"/outside"

func _level(l: Dictionary, y: float, index: int) -> void:
	if not l.get("id") is String or l.get("height",0.0) <= plan.slab or not l.get("rooms") is Array or l.rooms.size() != plan.z.size():
		_fail("floor")
		return
	for row in l.rooms:
		if not row is Array or row.size() != plan.x.size():
			_fail("room_columns")
			return
	if not preload("partition.gd").rooms_valid(l,plan):
		_fail("room_constraints/"+l.id)
		return
	var level: String = prefix + "/" + l.id
	if spaces.has(level):
		_fail("duplicate_floor")
		return
	_space(level,"level",prefix,shift+Vector3.UP*y)
	var z = 0.0
	for j in plan.z.size():
		var x = 0.0
		var depth: float = plan.z[j]
		for i in plan.x.size():
			var width: float = plan.x[i]
			var key = str(i)+"/"+str(j)
			var room = _adj(l,i,j)
			var here = Vector3(x,y,z)
			var span: float = l.height-plan.slab
			var cell = AABB(here,Vector3(width,span,depth))
			if not room.ends_with("/outside"):
				var use: String = l.get("uses",{}).get(l.rooms[j][i],"room")
				_space(room,use,level,shift+here)
				spaces[room].regions.append(AABB(shift+here,cell.size))
				cell_boxes[level+"/"+key] = room
				if not key in l.get("voids",[]):
					var sides = [room]
					if index>0:
						sides.append(_adj(plan.levels[index-1],i,j))
					_piece(l.id+"/slab/"+key,"slab",AABB(here-Vector3.UP*plan.slab,Vector3(width,plan.slab,depth)),sides,true,index==0,0)
				else:
					voids[level+"/"+key] = cell
				if index == plan.levels.size()-1 and not key in l.get("sky",[]):
					_piece(l.id+"/roof/"+key,"roof",AABB(here+Vector3.UP*span,Vector3(width,plan.slab,depth)),[room,prefix+"/outside"],true,false,0)
			_edge(l.id,key+"/x",_adj(l,i,j-1),room,here,width,false,span)
			_edge(l.id,key+"/z",_adj(l,i-1,j),room,here,depth,true,span)
			if i == plan.x.size()-1:
				_edge(l.id,str(i+1)+"/"+str(j)+"/z",room,prefix+"/outside",here+Vector3.RIGHT*width,depth,true,span)
			if j == plan.z.size()-1:
				_edge(l.id,str(i)+"/"+str(j+1)+"/x",room,prefix+"/outside",here+Vector3.BACK*depth,width,false,span)
			x += width
		z += depth

func _flight(flight: Dictionary) -> void:
	var name: String = flight.id
	var slot = prefix+"/"+flight.slot
	var lower = prefix+"/"+flight.from
	var upper = prefix+"/"+flight.to
	if not voids.has(slot) or not spaces.has(lower) or not spaces.has(upper) or flight.get("count",0)<1 or not flight.get("start") is Vector3 or not flight.get("end") is Vector3:
		_fail("flight/"+name)
		return
	var well: AABB = voids[slot]
	var start: Vector3 = flight.start
	var end: Vector3 = flight.end
	var rise: float = end.y - start.y
	var run = Vector3(end.x-start.x,0,end.z-start.z)
	var count: int = flight.count
	var width: float = flight.width
	var direction = run.normalized()
	if rise <= 0 or run.length() <= 0 or width <= 0 or absf(end.y-well.position.y) > kit.data.precision:
		_fail("flight_extent/"+name)
		return
	if not (well.grow(kit.data.precision).has_point(end) and well.grow(kit.data.precision).has_point(Vector3(start.x,end.y,start.z))):
		_fail("wrong_well/"+name)
		return
	var basis = Basis(direction,Vector3.UP,direction.cross(Vector3.UP))
	var frame = Transform3D(basis,start)
	var step = run.length()/count
	var dy = rise/count
	if flight.get("ramp",false):
		var ramp_frame = frame*Transform3D(Basis(Vector3.BACK,atan2(rise,run.length())),Vector3.ZERO)
		_piece(name+"/ramp","ramp",AABB(Vector3(0,-plan.slab,-width/2),Vector3((end-start).length(),plan.slab,width)),[lower,upper],true,false,0,ramp_frame)
	else:
		for n in count:
			var slab = AABB(Vector3(n*step,0,-width/2),Vector3(step,(n+1)*dy,width))
			_piece(name+"/"+str(n),"tread",slab,[lower,upper],true,false,1,frame)
	_route(lower,upper,{"key":prefix+"/"+name,"width":width,"height":well.size.y,"open":true,"sill":dy})

func build(key: String, plot: Dictionary, design: Dictionary) -> String:
	site = plot
	prefix = "building/"+key
	plan = design
	shift = site.origin
	if not plan.get("levels") is Array or plan.levels.is_empty() or plan.get("slab",0)<=0 or plan.get("wall",0)<=0:
		return prefix+"/envelope"
	var extent = Vector3.ZERO
	for dim in ["x","z"]:
		if not plan.get(dim) is Array or plan[dim].is_empty():
			return prefix+"/grid"
		for n in plan[dim]:
			if not Kit.positive(Vector3.ONE*(n-plan.wall)):
				return prefix+"/bay"
			extent[0 if dim=="x" else 2] += n
	for floor_data in plan.levels:
		extent.y += floor_data.get("height",0.0)
	extent.y += plan.slab
	var y: float = plan.get("base",0.0)
	var envelope = AABB(shift+Vector3.UP*(y-plan.slab),extent)
	if not site.bounds.encloses(envelope) or absf(shift.y-site.grade)>kit.data.precision:
		return prefix+"/site"
	for exclusion in site.get("exclude",[]):
		if exclusion.intersects(envelope):
			return prefix+"/exclusion"
	for prior in bounds.values():
		if prior.intersects(envelope):
			return prefix+"/overlap"
	bounds[key] = envelope
	_space(prefix,"building","",shift)
	_space(prefix+"/outside","exterior",prefix,shift)
	for index in plan.levels.size():
		_level(plan.levels[index],y,index)
		if not faults.is_empty():
			return faults
		y += plan.levels[index].height
	for id in plan.get("openings",{}):
		if not claimed.has(prefix+"/"+id):
			return prefix+"/unmatched_opening/"+id
	for flight in plan.get("flights",[]):
		_flight(flight)
	for extra in plan.get("members",[]):
		var k = _piece(extra.id,extra.role,extra.box,extra.get("sides",[]).map(func(s): return prefix+"/"+s),
			extra.get("walk",false),extra.get("foundation",false),extra.get("axis",1),extra.get("frame",Transform3D.IDENTITY))
		if not parts.has(k):
			return faults
		if extra.has("load"):
			initial[k] = {"mass":extra.load,"shares":{k:1.0}}
	for name in plan.get("cuts",{}):
		if not parts.has(prefix+"/"+name):
			return prefix+"/missing_cut/"+name
	for name in plan.get("places",{}):
		var loc: Dictionary = plan.places[name]
		var host: String = prefix+"/"+loc.host
		if not spaces.has(host) and not parts.has(host):
			return prefix+"/unbound/"+name
		locations[key+"/"+name] = {"host":host,"point":shift+loc.point,"mount":loc.get("mount",false)}
	requirements[prefix] = site.get("required",[])
	return faults

func _connectivity() -> String:
	for entry in openings.values():
		_route(entry.sides[0],entry.sides[1],entry)
	for root in requirements:
		for rule in requirements[root]:
			var destination: String = root+"/"+rule.to
			var source: String = root+"/"+rule.get("from","outside")
			var pending = [source]
			var seen = {}
			while not pending.is_empty():
				var current = pending.pop_back()
				if seen.has(current):
					continue
				seen[current] = true
				for edge in routes.get(current,[]):
					var via = edge.via
					if not via.open and (rule.get("immediate",false) or not via.get("operable",false)):
						continue
					if not via.open:
						if not via.has("mechanism"): continue
						var mount: Dictionary = parts[via.leaf].hinge
						var model: Dictionary = mechanisms[mount.model]
						var possible: Array = rule.get("interactions",model.methods.keys())
						if not Mechanism.permits(model,via.sides.find(current),mount.locked,possible,mount.flipped,parts[via.leaf].bounds): continue
						var clear: AABB = mount.rest.affine_inverse()*via.region
						var endpoint: AABB = Mechanism.pose(model,1.0)*parts[via.leaf].bounds
						if endpoint.intersects(clear.grow(-kit.data.precision)):
							var overlap := endpoint.intersection(clear)
							var width := maxf(overlap.position.x-clear.position.x,clear.end.x-overlap.end.x)
							if width<rule.width and overlap.position.y<rule.height: continue
					if via.width >= rule.width and via.height >= rule.height and via.sill <= rule.step:
						pending.append(edge.to)
			if not seen.has(destination):
				return "unreachable/"+destination
	return ""

func seal() -> Dictionary:
	var groups := {}
	for link in openings.values():
		if link.has("drive"): groups.get_or_add(link.drive,[]).append(link.leaf)
	for members in groups.values():
		members.sort()
		var base: Dictionary = parts[members.front()].hinge
		for leaf in members:
			var hinge: Dictionary = parts[leaf].hinge
			for key in ["stroke_us","return_us","power","dwell_us"]:
				if mechanisms[base.model].get(key)!=mechanisms[hinge.model].get(key): return {"error":"incompatible_drive/"+hinge.drive}
			if base.fraction!=hinge.fraction or base.locked!=hinge.locked: return {"error":"inconsistent_drive/"+hinge.drive}
			hinge.members = members.duplicate()
	var reason = _connectivity()
	if reason != "":
		return {"error":reason}
	for id in parts:
		var part = parts[id]
		for side in part.sides:
			if not spaces.has(side):
				return {"error":"invalid_side/"+id}
	var graph = Frame.graph(parts,kit.data,initial)
	for link in openings.values():
		var body = link.region.grow(-kit.data.precision)
		for key in graph.nodes:
			if key == link.leaf and not link.open:
				continue
			if body.has_volume() and graph.nodes[key].bounds.intersects(body):
				return {"error":"blocked_opening/"+link.key+"/"+key}
	if graph.balance.has("error"):
		return {"error":graph.balance.error}
	if not graph.balance.stable:
		return {"error":"unstable/"+str(graph.balance.isolated)+str(graph.balance.excess.keys())}
	var rows = {}
	for key in spaces:
		var space = spaces[key]
		var placement = {"point":space.point}
		if space.host != "":
			placement.host = space.host
			placement.point -= spaces[space.host].point
			placement.relation = "structure"
		rows[key] = {"kind":"building","placement":placement,"geometry":node_shape(),
			"structure":{"space":space.category,"regions":space.regions}}
	for id in parts:
		rows[id] = fixture(parts[id],graph,kit)
	for id in openings:
		if rows.has(id):
			return {"error":"duplicate_opening/"+id}
		var link: Dictionary = openings[id]
		rows[id] = aperture(link)
	return {"rows":rows,"origins":parts,"spaces":spaces,"locations":locations,"openings":openings,
		"contacts":contacts,"graph":graph,"loads":initial,"revision":kit.revision,"version":1}

static func node_shape() -> Dictionary:
	return {"node":true,"version":1,"uses":[],"physical":false}

static func aperture(link: Dictionary) -> Dictionary:
	return {"kind":"fixture","placement":{"point":link.region.get_center()},"geometry":node_shape(),
		"passage":link.duplicate(true),"structure":{"opening":link.key},"capacity":link.capacity}

static func fixture(member: Dictionary, graph: Dictionary, catalog) -> Dictionary:
	var key: String = member.key
	var row = {"kind":"fixture","placement":{"point":member.frame.origin,"basis":member.frame.basis},
		"structure":member,"geometry":catalog.geometry(key,member.pieces,member.revision,member)}
	var socket = catalog.data.members[member.profile].get("socket",[])
	if not socket.is_empty():
		row.socket = socket.duplicate()
	if member.walk:
		var box = member.bounds if member.pieces.is_empty() else Solid.extent(member.pieces)
		var sample: float = minf(catalog.data.sample,minf(box.size.x,box.size.z)*0.5)
		row.support = {"active":graph.nodes.has(key) and not member.get("moving",false),
			"span":key,"bearing":graph.balance.get("remaining",{}).get(key,0.0),
			"sample_limit":sample,"joins":graph.joins.get(key,[]),"structural":true}
	return row
