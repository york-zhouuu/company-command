extends RefCounted
## One material-space grid per source. Partition a live slice only when
## at least one incident packet intersects it. Halo cells are never writers.
const Solid = preload("solids.gd")
var kit
var original: Callable

func _init(catalog, source: Callable) -> void:
	kit = catalog
	original = source

static func accepts(action: Dictionary) -> bool:
	if action.get("impulse") is Vector3:
		return action.get("point") is Vector3 and action.impulse.length_squared()>0
	if not (action.get("work") is float or action.get("work") is int) or action.work<=0:
		return false
	if action.has("projectile"):
		var span: Dictionary = action.projectile
		if not action.get("local") is float or action.local<0 or action.local>action.work+action.quantum*0.0000001: return false
		if span.has("area") and (not span.area is AABB or not span.area.has_volume()): return false
		return span.get("from") is Vector3 and span.get("to") is Vector3 and span.get("region") is AABB and span.get("radius",-1)>=0 and action.get("quantum",0)>0
	if action.has("region"):
		return action.region is AABB and action.region.has_volume()
	return (action.get("radius",0.0) is float or action.get("radius",0.0) is int) and action.get("a") is Vector3 and action.get("b") is Vector3 and action.a != action.b and action.get("radius",0.0)>=0

func _samples(part: Dictionary, packet: Dictionary) -> Dictionary:
	var inv: Transform3D = part.frame.affine_inverse()
	var incoming: Dictionary = packet.action
	var area: AABB
	var ray = not incoming.has("region")
	var a = Vector3.ZERO
	var b = Vector3.ZERO
	var spread = incoming.get("radius",0.0)
	if incoming.has("projectile"):
		a = incoming.projectile.from
		b = incoming.projectile.to
		spread = incoming.projectile.radius
		ray = not incoming.projectile.has("area")
		area = AABB(a.min(b),(b-a).abs()).grow(maxf(kit.data.precision,spread)) if ray else incoming.projectile.area
	elif ray:
		a = inv*incoming.a
		b = inv*incoming.b
		area = AABB(a.min(b),(b-a).abs()).grow(maxf(kit.data.precision,spread))
	else:
		area = inv*incoming.region
	if not area.intersects(part.bounds):
		return {"cells":[]}
	var window: Dictionary = original.call("material_window",part.source,{"region":area})
	if window.status!="ok" or window.revision!=kit.revision:
		return {"error":"missing_original/"+part.source}
	var chosen = []
	for tile in window.cells:
		if tile.border or tile.pieces.is_empty():
			continue
		var cell = Solid.grid_box(tile.address,kit.data.cell)
		if ray and Solid.segment(cell.grow(spread),a,b).is_empty():
			continue
		for i in part.pieces.size():
			var piece: Dictionary = part.pieces[i]
			if incoming.has("projectile") and piece.box!=incoming.projectile.region: continue
			if not cell.intersects(piece.box):
				continue
			var box: AABB = cell.intersection(piece.box)
			if not box.has_volume():
				continue
			var depth = 0.0
			var leave = 0.0
			var weight = box.get_volume()
			if ray:
				var range_hit = Solid.segment(box.grow(spread),a,b)
				if range_hit.is_empty() or range_hit[0]>=range_hit[1]:
					continue
				depth = range_hit[0]
				leave = range_hit[1]
				weight *= range_hit[1]-depth
			else:
				weight = box.intersection(area).get_volume() if incoming.has("projectile") else (part.frame*box).intersection(incoming.region).get_volume()
				if weight<=0:
					continue
			chosen.append({"slice":i,"box":box,"depth":depth,"leave":leave,"weight":weight,
				"address":tile.address,"chunk":tile.chunk,"key":str(tile.address)+"/"+str(i)})
	return {"cells":chosen}

# Establish actual contact before deciding whether the load path
# needs its elapsed heat and strain. Empty probes never settle a tail.
func prepare(part: Dictionary,packets: Array) -> Dictionary:
	var samples := {}
	var touched := false
	for packet in packets:
		var sample := _samples(part,packet)
		if sample.has("error"): return sample
		samples[packet.id] = sample.cells
		if not sample.cells.is_empty() and packet.action.get("local",packet.action.work)>0:
			touched = true
	return {"samples":samples,"touched":touched}

# All simultaneous offers for a slice share its remaining resistance.
# An absorbed unit cannot also emerge behind a wall.
func apply(part: Dictionary, packets: Array,samples: Dictionary,pools: Dictionary) -> Dictionary:
	var order = {}
	var receipts = {}
	var scale: float = kit.data.energy_step
	for packet in packets:
		var offer: String = packet.id
		var layers = {}
		var exits = {}
		for cell in samples[offer]:
			# Heat up to this cut precedes every incoming packet. Build
			# every layer before any of the simultaneous packets spends it.
			if pools.has(cell.key) and pools[cell.key].left<=0.0: continue
			if not pools.has(cell.key):
				var p = part.pieces[cell.slice]
				cell.limit = kit.data.materials[p.material].work*cell.box.get_volume()
				cell.left = cell.limit*(1.0-p.damage)
				cell.taken = 0.0
				pools[cell.key] = cell
			else:
				# The packet supplies the H1 window identity. Preserve any prior heat debit.
				pools[cell.key].chunk = cell.chunk
			layers.get_or_add(cell.depth,[]).append(cell)
			exits[cell.key] = [cell.depth,cell.leave]
		var keys = layers.keys()
		keys.sort()
		order[offer] = []
		for k in keys:
			order[offer].append(layers[k])
		receipts[offer] = {"source":packet.get("source",{}),"target":part.key,"spent":0.0,
			"remaining":float(packet.action.work),"segments":exits,"intervals":[],"lost":0.0}
		# A local split is a conditional instruction. Until solid material
		# is sampled, the full input remains available to its old path.
		if packet.action.has("projectile") and not keys.is_empty():
			var local: float = minf(packet.action.local,packet.action.work)
			receipts[offer].remaining = local
			if local==0:
				for cell in layers[keys.front()]:
					receipts[offer].intervals.append({"box":cell.box,"chunk":cell.chunk,"segment":exits[cell.key],
						"layer":part.pieces[cell.slice].layer,"used":0.0})
	var ids = order.keys()
	ids.sort()
	while true:
		var offers = {}
		for id in ids:
			var receipt = receipts[id]
			if order[id].is_empty() or receipt.remaining<=0:
				continue
			var layer = order[id].pop_front()
			var total = 0.0
			for c in layer:
				total += c.weight
			for c in layer:
				offers.get_or_add(c.key,{})[id] = receipt.remaining*c.weight/total
		if offers.is_empty():
			break
		for key in offers:
			var cell = pools[key]
			var sum = 0.0
			for amount in offers[key].values():
				sum += amount
			var fraction = minf(1.0,cell.left/sum)
			for id in offers[key]:
				var used: float = offers[key][id]*fraction
				var receipt = receipts[id]
				receipt.spent += used
				receipt.remaining = maxf(0.0,receipt.remaining-used)
				receipt.intervals.append({"box":cell.box,"chunk":cell.chunk,"segment":receipt.segments[key],"layer":part.pieces[cell.slice].layer,"used":used})
				cell.taken += used
			cell.left = maxf(0.0,cell.left-sum)
	for packet in packets:
		var receipt: Dictionary = receipts[packet.id]
		if packet.action.has("projectile"):
			# Empty space spends nothing. Only the reached local volume can
			# absorb energy. A physical endpoint retires any unused tail.
			var path: Dictionary = packet.action.projectile
			var quantum: float = packet.action.quantum
			if not receipt.intervals.is_empty():
				var depth := 0.0
				for cell in receipt.intervals: depth = maxf(depth,cell.segment[1])
				var available := 0.0
				if not path.has("area"):
					receipt.exit = part.frame*path.from.lerp(path.to,depth)
					# Only reached material that actually took work locates a stop.
					# Keep exit and reached unchanged for a surviving carrier.
					for cell in receipt.intervals:
						if cell.used>0: receipt.last_spent = maxf(receipt.get("last_spent",0.0),cell.segment[1])
					available = preload("../world/measure.gd").transferable(receipt.remaining,quantum)
				receipt.lost += receipt.remaining-available
				receipt.remaining = available
			if path.terminal:
				receipt.lost += receipt.remaining
				receipt.remaining = 0.0
			receipt.reached = path.end
			receipt.erase("segments")
			continue
		if packet.action.has("region"):
			receipt.lost = receipt.remaining
			receipt.remaining = 0.0
		receipt.erase("segments")
		if packet.action.has("a") and not receipt.intervals.is_empty():
			var last = 0.0
			for interval in receipt.intervals:
				last = maxf(last,interval.segment[1])
			receipt.exit = packet.action.a.lerp(packet.action.b,last)
		if receipt.remaining<scale:
			receipt.lost += receipt.remaining
			receipt.remaining = 0.0
	var cuts = {}
	var pieces = []
	var dust = 0.0
	var locations = []
	for cell in pools.values():
		if cell.taken<=0:
			continue
		cuts.get_or_add(cell.slice,[]).append(cell.box)
		var p = part.pieces[cell.slice]
		locations.append(part.frame*cell.box.get_center())
		if cell.left>0:
			var weakened = Solid.fragment(p,cell.box)
			weakened.damage = 1.0-cell.left/cell.limit
			pieces.append(weakened)
		else:
			dust += kit.data.materials[p.material].density*cell.box.get_volume()
	for index in part.pieces.size():
		var rest = [part.pieces[index]]
		for box in cuts.get(index,[]):
			rest = Solid.trim(rest,box)
		pieces.append_array(rest)
	return {"pieces":pieces,"lost_mass":dust,"changed":not cuts.is_empty(),"receipts":receipts,"locations":locations}

# A surviving hinge anchors identity ahead of the original material datum.
func split(part: Dictionary, pieces: Array, stamp: String) -> Dictionary:
	var groups = Solid.islands(pieces,kit.data.precision)
	groups.sort_custom(func(a,b): return Solid.extent(a).position<Solid.extent(b).position)
	var datum: Vector3 = part.get("datum",part.prototype.front().box.position)
	var result = {}
	var selected := -1
	var area := 0.0
	var joints: Array = part.get("joints",{}).values()
	if part.get("hinge",{}).has("attachment"): joints.append(part.hinge.attachment)
	if not joints.is_empty() and not part.get("loose",false):
		for i in groups.size():
			var remaining := 0.0
			for piece in groups[i]:
				for joint in joints: remaining += piece.box.intersection(joint).get_volume()
			if remaining>area:
				selected = i
				area = remaining
	for i in groups.size():
		var body = part.duplicate(true)
		body.pieces = groups[i]
		# Reordering the material grid cannot change the member's grade.
		var primary: Dictionary = body.pieces.front()
		for remnant in body.pieces:
			if remnant.material==part.material:
				primary = remnant
				break
			if remnant.layer<primary.layer: primary = remnant
		body.material = primary.material
		if part.has("resting"):
			body.resting = {}

		if selected==i:
			if not groups[i].any(func(p):return p.box.has_point(datum)): body.datum = body.pieces.front().box.get_center()
		elif selected>=0 or not groups[i].any(func(p): return p.box.has_point(datum)):
			body.key = JSON.stringify(["split",part.key,stamp,i])
			body.datum = body.pieces.front().box.get_center()
			body.parent = part.key
			body.erase("hinge")
			body.erase("joints")
		result[body.key] = body
	# Retain a contact on at most one island. A contact on the shared
	# boundary belongs to the remnant on the loaded side of the normal.
	if part.has("resting"):
		var inv: Transform3D = part.frame.affine_inverse()
		for support in part.resting:
			var hit: Dictionary = part.resting[support]
			if support=="":
				# The ground is a plane, unlike a discrete contact with a
				# person or vehicle. Each remaining footprint can support itself.
				for island in result.values():
					for remnant in island.pieces:
						var footprint: AABB = part.frame*remnant.box
						if absf(footprint.position.y-part.base)>kit.data.precision: continue
						var ground := footprint.get_center()
						ground.y = part.base
						island.resting[""] = hit.duplicate()
						island.resting[""].point = ground
						break
				continue
			var point: Vector3 = inv*hit.point
			var inward: Vector3 = inv.basis*hit.normal
			var owner := ""
			for id in result:
				var island: Dictionary = result[id]
				if not island.pieces.any(func(piece):return piece.box.grow(kit.data.precision).has_point(point)): continue
				if owner.is_empty(): owner = id
				if island.pieces.any(func(piece):return piece.box.has_point(point+inward*kit.data.precision)):
					owner = id
					break
			if not owner.is_empty():
				result[owner].resting[support] = hit
	return result

# Project surviving slices across the full thickness of the original.
# Subtract authored voids. A filled inner layer closes the projected region.
static func openings(source: Dictionary, parts: Dictionary, axis: int) -> Array:
	var free = [source.bounds]
	for member in parts.values():
		if member.source!=source.key or (member.key!=source.key and member.frame!=parts.get(source.key,source).frame):
			continue
		for piece in member.pieces:
			var wall: AABB = piece.box
			wall.position[axis] = source.bounds.position[axis]
			wall.size[axis] = source.bounds.size[axis]
			var next = []
			for patch in free:
				next.append_array(Solid.subtract(patch,wall))
			free = next
	# Intersect with the union of the original solid projection.
	var result = []
	for piece in source.pieces:
		var wall: AABB = piece.box
		wall.position[axis] = source.bounds.position[axis]
		wall.size[axis] = source.bounds.size[axis]
		var later = []
		for patch in free:
			if patch.intersects(wall):
				result.append(patch.intersection(wall))
			later.append_array(Solid.subtract(patch,wall))
		free = later
	return result
