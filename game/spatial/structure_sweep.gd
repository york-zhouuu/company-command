extends RefCounted
## Private G3 work area for one E2 physical cut. It never joins the public
## spatial timeline. The same convex queries also measure carried shapes.
const Space = preload("index.gd")
const Contacts = preload("contacts.gd")
const Geo = preload("geometry.gd")
var index
var epsilon: float
var cut: Dictionary
var _catalog
var _scope = {}

func _init(catalog, current: Dictionary, rows: Dictionary, allowed: Dictionary, tolerance: float, view = null) -> void:
	_catalog = catalog
	index = view
	if index == null:
		index = Space.new(catalog)
		index.rows = rows
	cut = current.duplicate()
	_scope = allowed
	epsilon = tolerance

static func bounds(shape: Dictionary) -> AABB:
	var box = AABB(shape.points[0],Vector3.ZERO)
	for vertex in shape.points:
		box = box.expand(vertex)
	return box.grow(shape.radius)

# H2 owns the original point of support. A movement of the parent may
# clear it even when the local frame and surface version do not change.
func rest_limit(surface: String,point: Vector3,paths: Dictionary,begin: int,end: int,patch: Dictionary = {}) -> int:
	var row: Dictionary = patch.get(surface,index.rows.get(surface,{}))
	if not row.get("present",false): return begin
	var frame: Array = index.chain(surface,paths,begin,end,patch)
	if frame.is_empty(): return begin
	var local: Vector3 = Space.transform(frame,0).affine_inverse()*point
	var exit := begin
	for face in row.get("geometry",{}).get("solids",{}).values():
		if "physical" not in face.uses: continue
		var area: AABB = face.box.grow(epsilon)
		if not area.has_point(local): continue
		if begin==end: return -1
		var delta := Geo.crossing(area,frame,[],point,Vector3.ZERO,end-begin,true)
		if delta<0: return -1
		exit = maxi(exit,begin+delta)
	return exit

# The authored field watches the physical reference point of each free
# body. Items attached to it do not create additional entrants.
func senses(fields: Dictionary, paths: Dictionary, start: int, end: int) -> Dictionary:
	var answer := {"at":end,"inside":{}}
	if fields.is_empty(): return answer
	var candidates := []
	for key in index.rows:
		var item: Dictionary = index.rows[key]
		if not item.get("present",true) or item.get("kind") not in ["person","vehicle","device"] or item.get("placement",{}).has("host"): continue
		candidates.append(key)
	for key in candidates:
		var path: Array = index.chain(key,paths,start,end)
		if path.is_empty(): continue
		var point: Vector3 = Space.transform(path,1.0).origin
		for id in fields:
			var field: Dictionary = fields[id]
			var inv: Transform3D = field.frame.affine_inverse()
			if field.box.has_point(inv*point): answer.inside[id] = true
			if end<=start or not paths.has(key): continue
			var initial: bool = field.box.has_point(inv*Space.transform(path,0.0).origin)
			var shift := Geo.crossing(field.box,[[field.frame,field.frame]],path,Vector3.ZERO,Vector3.ZERO,end-start,initial)
			if shift>0: answer.at = mini(answer.at,start+shift)
	return answer

func measure(paths: Dictionary, moving: Array, begin: int, end: int, changed: Dictionary = {}, required_paths: Dictionary = {}) -> Dictionary:
	var result = {"at":end,"point":cut,"purpose":"structure-sweep/1","revision":_catalog.revision(),
		"coverage":[begin,end],"error_m":epsilon,"contacts":[]}
	var pieces = {}
	# Published sweeps use G3's existing links. A private cut uses its own rows.
	var local_links: bool = index.point.is_empty()
	for key in moving:
		if not _scope.has(key) and not _scope.has(changed.get(key,{}).get("parent_source","")):
			return {"error":"unbound_sweep"}
	for id in index.rows.keys()+changed.keys():
		var row: Dictionary = changed.get(id,index.rows.get(id,{}))
		if local_links:
			index.attach(id,row)
		if pieces.has(id) or not row.get("present",true) or not row.get("geometry",{}).get("physical",false):
			continue
		var selection = index.moving(id,paths,begin,end,changed)
		if selection.status!="ok":
			return {"error":selection.status}
		# Only forecasts have optional motion. A rejected move leaves the
		# whole attachment tree with its original local placement.
		if not required_paths.is_empty():
			var root: String = id
			while not root.is_empty() and not paths.has(root):
				root = index.rows[root].placement.get("host","")
			if paths.has(root) and not required_paths.has(root):
				var retained: Dictionary = index.moving(id,required_paths,begin,end,changed)
				if retained.status!="ok":
					return {"error":retained.status}
				selection.parts.append_array(retained.parts)
		pieces[id] = selection.parts.filter(func(p): return "physical" in p.shape.uses)
	# A tow translates the two vehicles together. Neither forms a stationary
	# obstacle for the other. Structural movers still collide with each other.
	var vehicles := {}
	var convoy := {}
	for id in moving:
		if index.rows.get(id,{}).get("kind") == "vehicle":
			vehicles[id] = index.subtree([id])
			convoy.merge(vehicles[id])
	for id in moving:
		var own: Dictionary = convoy if vehicles.has(id) else index.subtree([id])
		var body: Array = pieces.get(id,[]).duplicate()
		var joint: Dictionary = index.rows.get(id,{}).get("structure",{}).get("hinge",{})
		for child in own:
			if child==id: continue
			if joint.has("model") or (vehicles.has(id) and vehicles[id].has(child) and index.rows[child].kind=="component"):
				body.append_array(pieces.get(child,[]))
		if body.is_empty():
			return {"error":"missing_mover"}
		for other in pieces:
			if own.has(other) or (other in moving and other<id):
				continue
			for a in body:
				for b in pieces[other]:
					if not a.box.grow(epsilon).intersects(b.box):
						continue
					var report = Contacts.new(a,b,begin,end,{"meters":epsilon,"micros":1}).trace()
					if not report.missing.is_empty():
						return {"error":"incomplete_structure_sweep"}
					for hit in report.contacts:
						if joint.has("model") and hit.initial and hit.gap>=-epsilon and hit.state!="uncertain":
							var aligned: bool = other==joint.host or other in joint.members
							var before := Geo.separate(Geo.sample(a,0.0),Geo.sample(b,0.0))
							var after := Geo.separate(Geo.sample(a,1.0),Geo.sample(b,1.0))
							if (aligned or hit.exit<end) and after.gap>=before.gap-epsilon and hit.gap>=before.gap-epsilon: continue
						var at = maxi(begin+1,hit.enter) if begin<end else begin
						if at>result.at:
							continue
						var u = float(at-begin)/maxi(1,end-begin)
						var x = Geo.sample(a,u)
						var y = Geo.sample(b,u)
						var sep = Geo.separate(x,y)
						var relative = (a.finish.origin-a.start.origin)-(b.finish.origin-b.start.origin)
						if hit.enter<=begin and relative.dot(sep.normal)>=0 and a.turn+b.turn==0 and begin<end:
							continue
						if hit.state=="uncertain" and sep.gap>epsilon:
							continue
						if at<result.at:
							result.contacts.clear()
							result.at = at
						var region = bounds(x).grow(epsilon).intersection(bounds(y).grow(epsilon))
						result.contacts.append({"at":at,"a":id,"b":other,"target_kind":index.rows.get(other,{}).get("kind",""),"first":a.part,"second":b.part,
							"normal":sep.normal,"region":region,"point":region.get_center(),"gap":sep.gap,
							"relative":relative*1000000.0/maxi(1,end-begin)})
	return result

# One external mass per physical root. Use the material footprint of its
# actual lowest solid, or E4's measured contact samples for the same span.
static func mass_of(row: Dictionary) -> float:
	return row.get("mass",0.0)+row.get("mobility",{}).get("stock_mass",0.0)*row.get("stock",0.0)

static func moving_mass(rows: Dictionary) -> Dictionary:
	var roots = {}
	for id in rows:
		var row: Dictionary = rows[id]
		if not row.get("present",false) or row.has("structure") or row.kind=="terrain":
			continue
		var root: String = id
		var seen = {}
		while rows.has(root) and rows[root].placement.has("host"):
			if seen.has(root):
				return {"error":"attachment_cycle"}
			seen[root] = true
			root = rows[root].placement.host
		if not rows.has(root):
			return {"error":"unbound_load"}
		var load = roots.get_or_add(root,{"members":{},"mass":0.0,"shares":{},"kind":rows[root].kind})
		load.members[id] = row.get("mass")
		if row.placement.get("host")==root and row.placement.get("relation")=="mounted":
			load.get_or_add("mounts",{})[id] = row.placement.point
		load.mass += mass_of(row)
	# A suspended person's whole attachment tree is carried. Each real
	# support bears its fraction, including the patient's equipment.
	for id in roots.keys():
		var carriers: Array = rows[id].get("carriers",[])
		if carriers.is_empty():
			continue
		var carried: Dictionary = roots[id]
		if null in carried.members.values():
			return {"error":"missing_carried_mass"}
		for actor in carriers:
			if not roots.has(actor) or not rows[actor].get("carriers",[]).is_empty():
				return {"error":"invalid_carrier"}
			roots[actor].mass += carried.mass/carriers.size()
			for key in carried.members:
				roots[actor].members[key] = carried.members[key]/float(carriers.size())
		roots.erase(id)
	return {"roots":roots}

func loads(rows: Dictionary, members: Dictionary, feet: Dictionary, moved: Dictionary, contacts_for: Callable) -> Dictionary:
	var grouped := moving_mass(rows)
	if grouped.has("error"): return grouped
	var roots: Dictionary = grouped.roots
	var out = {}
	for id in roots:
		var load = roots[id]
		var weight = {}
		var footprint = []
		var stationary: Dictionary = {} if load.members.keys().any(func(member): return moved.has(member)) else contacts_for.call(id)
		if not stationary.is_empty():
			if null in load.members.values():
				return {"error":"missing_mass/"+id}
			load.shares = stationary.shares
			load.footprint = stationary.footprint
			out[id] = load
			continue
		if members.has(id):
			weight[id] = 1.0
		elif feet.has(id):
			for sample in feet[id]:
				if members.has(sample.part):
					weight[sample.part] = weight.get(sample.part,0.0)+1.0
					footprint.append(sample.duplicate(true))
		else:
			var item = index.moving(id,{},cut.at,cut.at,rows)
			if item.status!="ok":
				return {"error":item.status}
			if rows[id].kind=="vehicle":
				for child in load.members:
					if rows[child].kind!="component": continue
					var attached = index.moving(child,{},cut.at,cut.at,rows)
					if attached.status!="ok": return {"error":attached.status}
					item.parts.append_array(attached.parts)
			for shape in item.parts:
				if "physical" not in shape.shape.uses:
					continue
				var body = Geo.sample(shape,0.0)
				var base = bounds(body)
				for key in members:
					var member = members[key]
					if member.get("moving",false) or member.pieces.is_empty():
						continue
					var outer: AABB = member.frame*member.bounds
					if not outer.grow(epsilon).intersects(base):
						continue
					var face_set = index.moving(key,{},cut.at,cut.at,rows)
					if face_set.status!="ok":
						return {"error":face_set.status}
					for face in face_set.parts:
						if not face.box.grow(epsilon).intersects(base):
							continue
						var surface = Geo.sample(face,0.0)
						var separation = Geo.separate(body,surface)
						if absf(separation.gap)>epsilon or separation.normal.y<=0:
							continue
						var patch = base.grow(epsilon).intersection(bounds(surface))
						var area = patch.size.x*patch.size.z
						if area>0:
							weight[key] = weight.get(key,0.0)+area
							footprint.append({"part":key,"point":patch.get_center(),"area":area})
		if weight.is_empty():
			continue
		if null in load.members.values():
			return {"error":"missing_mass/"+id}
		var total = 0.0
		for amount in weight.values():
			total += amount
		for key in weight:
			load.shares[key] = weight[key]/total
		load.footprint = footprint
		out[id] = load
	return {"loads":out}
