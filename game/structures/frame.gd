extends RefCounted
const Solid = preload("solids.gd")
const Balance = preload("balance.gd")

static func describe(part: Dictionary, kit: Dictionary) -> Dictionary:
	var mass = 0.0
	var stiffness = 0.0
	var shapes = []
	var bracket: Transform3D = part.frame
	var principal: int = part.axis
	for piece in part.pieces:
		var mat: Dictionary = kit.materials[piece.material]
		var volume: float = piece.box.get_volume()
		var amount: float = volume*mat.density
		mass += amount
		stiffness += volume*mat.stiffness
		shapes.append({"box":bracket*piece.box,"layer":piece.layer,"strength":mat.bond*(1.0-piece.damage)})
	var bounds = Solid.extent(shapes)
	var held = part.get("resting",{}).values().any(func(contact): return contact.kind not in ["fixture","building","ground"])
	var strength = Solid.section(part.pieces,principal,kit)
	var fraction: float = strength/part.rating if part.get("rating",0) > 0 else 1.0
	var main: Dictionary = kit.materials[part.material]
	var limit: float = part.get("rating",strength)*Balance.factor(main,fraction)*(1-part.get("wear",0.0))
	var axis: Vector3 = bracket.basis[principal].abs()
	var length: float = bounds.size[axis.max_axis_index()]
	if principal != 1:
		limit *= minf(1.0,main.span/length)
	return {"mass":mass,"anchor":held or (part.get("foundation",false) and absf(bounds.position.y-part.base) <= kit.precision),
		"limit":limit,"stiffness":stiffness,"shapes":shapes,"bounds":bounds,"section":strength}

static func _joint(src: String, dst: String, patch: Dictionary, parts: Dictionary, nodes: Dictionary, kit: Dictionary) -> Dictionary:
	var data: Dictionary = parts[src]
	var material: Dictionary = kit.materials[data.material]
	var eccentricity: Vector3 = (nodes[src].bounds.get_center()-patch.surface.get_center()).abs()
	var offset = maxf(eccentricity.x,eccentricity.z)
	var leverage = minf(1.0,material.overhang / maxf(kit.precision,offset))
	return {"id":"joint/"+JSON.stringify([src,dst,patch.surface.position,patch.surface.size]),
		"a":src, "b":dst, "limit":patch.strength*leverage,"contact":patch.surface,
		"axis":patch.axis,"layers":patch.layers,"area":patch.area}

static func graph(parts: Dictionary, kit: Dictionary, loads := {}) -> Dictionary:
	var result := connections(parts,kit)
	result.balance = Balance.solve(result.nodes,result.joints,loads,kit.mass_step)
	return result

static func connections(parts: Dictionary, kit: Dictionary) -> Dictionary:
	var nodes = {}
	var joints = []
	var neighbors = {}
	var surfaces = {}
	var e: float = kit.precision
	for key in parts:
		var p = parts[key]
		if p.pieces.is_empty() or p.get("moving",false):
			continue
		nodes[key] = describe(p,kit)
		neighbors[key] = []
		surfaces[key] = []
	# A hung leaf transfers its load through the surviving mount, even
	# when fully open. A brush against another wall cannot become a weld.
	for id in nodes:
		var hinge: Dictionary = parts[id].get("hinge",{})
		if not hinge.has("model") or not nodes.has(hinge.host) or parts[id].get("loose",false): continue
		var host: Dictionary = parts[hinge.host]
		var anchor: AABB = host.frame*hinge.mount
		for leaf in parts[id].pieces:
			var foot: AABB = leaf.box.intersection(hinge.attachment)
			if not foot.has_volume(): continue
			for base in host.pieces:
				var joined := anchor.intersection(host.frame*base.box)
				if not joined.has_volume(): continue
				var surface := joined.intersection((hinge.rest*foot).grow(kit.precision))
				if not surface.has_volume(): continue
				var axis: int = surface.size.min_axis_index()
				var area: float = surface.get_volume()/surface.size[axis]
				var strength := minf(kit.materials[leaf.material].bond*(1-leaf.damage),kit.materials[base.material].bond*(1-base.damage))
				var patch := {"surface":surface,"area":area,"axis":axis,"layers":[leaf.layer,base.layer],"strength":area*strength}
				joints.append(_joint(id,hinge.host,patch,parts,nodes,kit))
				if not neighbors[id].has(hinge.host):
					neighbors[id].append(hinge.host)
					neighbors[hinge.host].append(id)
	var ids = nodes.keys()
	ids.sort_custom(func(a,b):
		var la = nodes[a].bounds.position.x
		var lb = nodes[b].bounds.position.x
		return a < b if la == lb else la < lb)
	for index in ids.size():
		var a: String = ids[index]
		var x: Dictionary = nodes[a]
		for j in range(index+1,ids.size()):
			var b: String = ids[j]
			var y: Dictionary = nodes[b]
			if y.bounds.position.x > x.bounds.end.x + e:
				break
			if not x.bounds.grow(e).intersects(y.bounds):
				continue
			if [a,b].any(func(k):return parts[k].get("hinge",{}).has("model") and not parts[k].get("loose",false)): continue
			for i in x.shapes:
				for k in y.shapes:
					var patch = Solid.face(i.box,k.box,e)
					if patch.is_empty():
						continue
					patch.strength = patch.area*minf(i.strength,k.strength)
					patch.layers = [i.layer,k.layer]
					if not b in neighbors[a]:
						neighbors[a].append(b)
						neighbors[b].append(a)
					if parts[a].walk and parts[b].walk:
						if not b in surfaces[a]:
							surfaces[a].append(b)
							surfaces[b].append(a)
					var horizontal: bool = patch.axis != 1
					var bonded: bool = not parts[a].get("loose",false) and not parts[b].get("loose",false)
					if (horizontal and bonded) or (not horizontal and patch.sign < 0):
						joints.append(_joint(a,b,patch,parts,nodes,kit))
					if (horizontal and bonded) or (not horizontal and patch.sign > 0):
						joints.append(_joint(b,a,patch,parts,nodes,kit))
	return {"nodes":nodes,"joints":joints,"neighbors":neighbors,"joins":surfaces}
