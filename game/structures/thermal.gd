extends RefCounted
## H2. A line is the actual local coverage at its last physical change.
## The unspent amount is derived from elapsed time, never from frame count.
const Kit = preload("../resources/building_kit.gd")
const Dynamics = preload("dynamics.gd")

# End elapsed intervals first. Their own physical cuts can uncover a
# different face. Only a fresh survey may determine the successor.
static func changes(current: Dictionary,covered: Dictionary) -> Dictionary:
	var settling := {}
	for id in current:
		var old: Dictionary = current[id]
		if old.has("lines") and old.lines!=covered.get(id,{}):
			settling[id] = {}
	if not settling.is_empty(): return {"updates":settling,"changes":{},"closing":{}}
	var updates := {}
	var sources := {}
	var closing := {}
	var members := current.keys()
	for id in covered:
		if not current.has(id): members.append(id)
	for id in members:
		var old: Dictionary = current.get(id,{})
		var prior: Dictionary = old.get("lines",old.get("ended",{}))
		var next: Dictionary = covered.get(id,{})
		if not old.has("ended") and prior==next: continue
		if old.has("ended"): closing[id] = old
		updates[id] = next
		for source in prior.keys()+next.keys():
			if not old.has("ended") and prior.get(source)==next.get(source): continue
			var mode := "end" if not next.has(source) else ("begin" if not prior.has(source) else "change")
			var notices: Array = sources.get_or_add(source,[])
			if mode not in notices: notices.append(mode)
	return {"updates":updates,"changes":sources,"closing":closing}

# Only the accepted candidate may retire a segment. Keep its source
# references, including zero-duration contacts destroyed at this cut.
static func retire(current: Dictionary,next: Dictionary,record: Dictionary) -> void:
	for id in current:
		if next.has(id) or not current[id].has("lines"): continue
		var ended := {}
		for source in current[id].lines: ended[source] = current[id].lines[source].effect
		record.get_or_add("thermal_ends",{})[id] = ended
		next[id] = {"ended":ended,"proof":[]}

# Reconstruct the cell directly in H1 material coordinates. These are the
# same clipped half-open boxes and pool keys used by instantaneous impacts.
static func cells(part: Dictionary,lines: Dictionary,kit: Dictionary) -> Dictionary:
	var indices := {}
	for i in part.pieces.size():
		indices[Kit.slice_key(part.pieces[i],i)] = i
	var pool := {}
	var sources := lines.keys()
	sources.sort()
	for source in sources:
		var line = lines[source]
		if not line is Dictionary or not line.get("effect") is Array or line.effect.size()!=2 or not line.get("tiles") is Array or line.tiles.is_empty():
			return {"error":"missing_thermal_origin"}
		if not line.get("rate") is float or not is_finite(line.rate) or line.rate<=0.0:
			return {"error":"invalid_thermal_rate"}
		for tile in line.tiles:
			if not tile is Dictionary or not tile.get("address") is Vector3i or not indices.has(tile.get("piece")):
				return {"error":"missing_thermal_slice"}
			var i: int = indices[tile.piece]
			var piece: Dictionary = part.pieces[i]
			var key := str(tile.address)+"/"+str(i)
			if not pool.has(key):
				var grid := preload("solids.gd").grid_box(tile.address,kit.cell)
				var box: AABB = grid.intersection(piece.box)
				if not box.has_volume(): return {"error":"missing_thermal_cell"}
				if not kit.materials.has(piece.get("material")) or not piece.has("layer"): return {"error":"missing_original_material"}
				var limit: float = kit.materials[piece.material].work*box.get_volume()
				pool[key] = {"key":key,"address":tile.address,"slice":i,"box":box,"limit":limit,
					"left":limit*(1.0-piece.damage),"rates":{},"rate":0.0,"taken":0.0}
			var cell: Dictionary = pool[key]
			if cell.rates.has(source): return {"error":"duplicate_thermal_source"}
			var rate: float = line.rate*cell.box.get_volume()
			cell.rates[source] = rate
			cell.rate += rate
			if not is_finite(cell.rate) or cell.rate<=0.0: return {"error":"invalid_thermal_flux"}
	return {"pool":pool}

static func delay(amount: float,rate: float) -> int:
	return maxi(1,ceili(amount*Dynamics.US/rate))

static func deadline(part: Dictionary,segment: Dictionary,kit: Dictionary) -> int:
	if not segment.get("since") is int or not segment.get("lines") is Dictionary: return -1
	var state := cells(part,segment.lines,kit)
	if state.has("error"): return -1
	var edge := -1
	for cell in state.pool.values():
		var due: int = segment.since+delay(minf(cell.left,kit.energy_step),cell.rate)
		if edge<0 or due<edge: edge = due
	return edge

# Fracture subdivides one layer in its original coordinates. Another
# layer sharing the tile, or material beside a void, cannot vouch for it.
static func _covered(tile: Dictionary,cell: Dictionary,remnant: Dictionary) -> bool:
	if tile.address!=cell.address or tile.border: return false
	for original in tile.pieces:
		if original.layer!=remnant.layer or original.material!=remnant.material: continue
		var intersection: AABB = original.box.intersection(cell.box)
		if intersection.has_volume() and intersection.is_equal_approx(cell.box): return true
	return false

static func material_cells(part: Dictionary,lines: Dictionary,kit: Dictionary,original: Callable) -> Dictionary:
	var state := cells(part,lines,kit)
	if state.has("error"): return state
	for cell in state.pool.values():
		var window: Dictionary = original.call("material_window",part.source,{"region":cell.box})
		if window.status!="ok" or window.revision!=kit.revision or not window.cells.any(
			func(tile):return _covered(tile,cell,part.pieces[cell.slice])):
			return {"error":"missing_original/"+part.source}
	return state

# Apply only heat already received over [since, at). New arrivals at at
# compete for what remains. No residual work is passed to another cell.
static func accrue(part: Dictionary,segment: Dictionary,at: int,kit: Dictionary,original: Callable) -> Dictionary:
	var elapsed: int = at-segment.since
	if elapsed<0: return {"error":"future_material_segment"}
	if elapsed==0: return {"pool":{}}
	var state := material_cells(part,segment.lines,kit,original)
	if state.has("error"): return state
	var changes := []
	for cell in state.pool.values():
		var amount: float = cell.left if elapsed>=delay(cell.left,cell.rate) else minf(cell.left,cell.rate*elapsed/Dynamics.US)
		cell.taken = amount
		cell.left -= amount
		changes.append({"box":cell.box,"layer":part.pieces[cell.slice].layer,"used":amount,
			"rates":cell.rates})
	state.record = {"from":segment.since,"until":at,"sources":{},"cells":changes}
	for source in segment.lines: state.record.sources[source] = segment.lines[source].effect
	return state
