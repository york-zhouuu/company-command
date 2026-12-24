extends RefCounted
## P04. Both profiles use J, but each source retains its own quantum.
## Resolve equal-time contacts from the same available fronts.
const Measure = preload("../world/measure.gd")

static func _before(hit: Dictionary, time: float) -> bool:
	return hit.is_empty() or hit.leaving or time<hit.get("earliest",hit.seconds)

static func allocate(tracks: Dictionary, hits: Dictionary, pairs: Array, profiles: Dictionary) -> Dictionary:
	var remaining := {}
	for id in tracks: remaining[id] = tracks[id].amount
	var adjacent := {}
	var cursor := 0
	while cursor<pairs.size():
		var at: float = pairs[cursor].seconds
		var wave := []
		var demand := {}
		while cursor<pairs.size() and pairs[cursor].seconds==at:
			var event: Dictionary = pairs[cursor]
			cursor += 1
			var a: String = event.a
			var b: String = event.b
			if remaining[a]<=0 or remaining[b]<=0: continue
			var ah: Dictionary = hits.get(a,{})
			var bh: Dictionary = hits.get(b,{})
			if (not ah.get("regions",{}).is_empty() and ah.seconds<event.first) or (not bh.get("regions",{}).is_empty() and bh.seconds<event.second): continue
			var x: float = profiles[tracks[a].profile].get("interaction",{}).get(tracks[b].profile,0.0)
			var y: float = profiles[tracks[b].profile].get("interaction",{}).get(tracks[a].profile,0.0)
			var energy := minf(remaining[a],remaining[b])*maxf(x,y)
			if energy<=0: continue
			event = event.duplicate()
			event.energy = energy
			event.take_a = _before(ah,event.first)
			event.take_b = _before(bh,event.second)
			if not event.take_a and not event.take_b: continue
			for id in [a,b]: demand[id] = demand.get(id,0.0)+energy
			wave.append(event)
		# Resolve whole payments on the shared edge. Rounding two endpoint
		# totals independently can spend one whole unit against two zeros.
		var room := {}
		for id in demand:
			var q: float = profiles[tracks[id].profile].quantum
			room[id] = Measure.units(Measure.transferable(minf(remaining[id],demand[id]),q),q)
		for event in wave:
			var a: String = event.a
			var b: String = event.b
			var ratio := minf(1.0,minf(remaining[a]/demand[a],remaining[b]/demand[b]))
			var stride: float = maxf(profiles[tracks[a].profile].quantum,profiles[tracks[b].profile].quantum)
			var ideal: float = event.energy*ratio/stride
			event.units = floori(ideal)
			event.stride = stride
			event.fraction = ideal-event.units
			event.paid = {}
			_reserve(event,room,tracks,profiles,event.units)
		wave.sort_custom(func(a,b):
			if a.fraction!=b.fraction: return a.fraction>b.fraction
			if a.a!=b.a: return tracks[a.a].order<tracks[b.a].order
			return tracks[a.b].order<tracks[b.b].order)
		for event in wave:
			if event.fraction>0: _reserve(event,room,tracks,profiles,event.units+1)
			for id in [event.a,event.b]:
				var other: String = event.b if id==event.a else event.a
				var debit: bool = event.take_a if id==event.a else event.take_b
				var q: float = profiles[tracks[id].profile].quantum
				var count: int = event.paid.get(id,0) if debit else 0
				remaining[id] = (roundi(remaining[id]/q)-count)*q
				adjacent.get_or_add(id,{})[other] = {"at":at,"limit":count*q,"line":tracks[other].line}
	var result := {}
	for key in adjacent:
		if result.has(key): continue
		var pending := [key]
		var group := []
		while not pending.is_empty():
			var id: String = pending.pop_back()
			if result.has(id): continue
			var stock: float = remaining[id]
			var quantum: float = profiles[tracks[id].profile].quantum
			stock = roundi(stock/quantum)*quantum
			result[id] = {"remaining":stock,"links":adjacent[id],"cost":(roundi(tracks[id].amount/quantum)-roundi(stock/quantum))*quantum}
			group.append(id)
			pending.append_array(adjacent[id].keys())
		group.sort()
		for id in group: result[id].group = group.front()
	return result

static func _reserve(event: Dictionary,room: Dictionary,tracks: Dictionary,profiles: Dictionary,units: int) -> void:
	var requested := {}
	for id in [event.a,event.b]:
		var q: float = profiles[tracks[id].profile].quantum
		var count := Measure.units(Measure.transferable(units*event.stride,q),q)
		if count>room[id]+event.paid.get(id,0): return
		requested[id] = count
	for id in requested: room[id] -= requested[id]-event.paid.get(id,0)
	event.paid = requested
