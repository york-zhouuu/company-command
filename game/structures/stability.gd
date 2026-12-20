extends RefCounted
const Frame = preload("frame.gd")
const Dynamics = preload("dynamics.gd")
const Solid = preload("solids.gd")
var kit
var fixed: Dictionary

func _init(resources: Dictionary, fixtures: Dictionary) -> void:
	kit = resources
	fixed = fixtures

func settle(parts: Dictionary, present: Dictionary) -> Dictionary:
	var drops = {}
	var graph = {}
	var assigned = {}
	var rates = {}
	while true:
		assigned = {}
		for key in present:
			var weights = {}
			var sum = 0.0
			for id in present[key].shares:
				if parts.has(id) and not parts[id].get("moving",false) and not parts[id].pieces.is_empty():
					weights[id] = present[key].shares[id]
					sum += weights[id]
			if sum==0:
				continue
			for id in weights:
				weights[id] /= sum
			assigned[key] = present[key].duplicate()
			assigned[key].shares = weights
		var applied = assigned.duplicate()
		for anchor in fixed:
			if parts.has(anchor) and not parts[anchor].pieces.is_empty() and not parts[anchor].get("moving",false):
				applied[JSON.stringify(["load",anchor])] = fixed[anchor]
		graph = Frame.graph(parts,kit,applied)
		if graph.balance.has("error"):
			return {"error":graph.balance.error}
		var failed = graph.balance.isolated.duplicate()
		rates.clear()
		for id in graph.balance.excess:
			var excess: float = graph.balance.excess[id]
			var node: Dictionary = graph.nodes[id]
			var material = kit.materials[parts[id].material]
			var ratio = excess/maxf(kit.mass_step,node.limit)
			if ratio+1.0>=material.failure_ratio or parts[id].wear>=1:
				failed.append(id)
			else:
				rates[id] = ratio/material.failure_seconds
		if failed.is_empty():
			break
		# Remove all failed connections in the cut before reallocating.
		for id in failed:
			var item = parts[id]
			if item.get("moving",false):
				return {"error":"unresolved_support/"+id}
			drops[id] = true
			var pivot = null
			if item.has("hinge") and not item.get("loose",false):
				for edge in graph.joints:
					if edge.a==id and not edge.b in failed:
						var box: AABB = edge.contact
						var axis = Vector3.ZERO
						axis[box.size.max_axis_index()] = 1
						if axis.y==0:
							pivot = {"point":box.get_center(),"axis":axis,"host":edge.b}
							break
			if item.get("loose",false) and item.has("resting") and graph.balance.excess.has(id):
				# Crushed material has no load path or persistent collider.
				item.crushed_mass = graph.nodes[id].mass
				item.pieces = []
				item.inactive = true
			else:
				Dynamics.release(item,Vector3.ZERO,pivot)
	for member in parts.values():
		if member.has("pivot") and not graph.nodes.has(member.pivot.host):
			member.erase("pivot")
	return {"graph":graph,"loads":assigned,"drops":drops,"rates":rates}

# A surface may survive under the same ID but no longer exist at the foot.
func contact(load: Dictionary, parts: Dictionary) -> Dictionary:
	var actual = {}
	var samples = load.get("footprint",[])
	if samples.is_empty():
		for id in load.shares:
			if parts.has(id) and not parts[id].pieces.is_empty() and not parts[id].get("moving",false):
				actual[id] = load.shares[id]
	else:
		for sample in samples:
			var root = parts.get(sample.part,{}).get("source",sample.part)
			for id in parts:
				var piece = parts[id]
				if piece.source!=root or piece.get("moving",false):
					continue
				var site: Vector3 = piece.frame.affine_inverse()*sample.point
				if piece.pieces.any(func(remnant): return remnant.box.grow(kit.precision).has_point(site)):
					actual[id] = actual.get(id,0.0)+sample.get("area",1.0)
					break
	if actual.is_empty():
		return {}
	var result = load.duplicate()
	result.shares = actual
	return result
