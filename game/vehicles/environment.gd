extends RefCounted
const Fixed = preload("structure.gd")
const Geometry = preload("../spatial/vehicle_contact.gd")

# A period is a content unit. Only a relevant topology change splits it.
static func connected(patch: Dictionary,rule: Dictionary) -> bool:
	return patch.remaining<=rule.get("seal_loss",0) or (patch.open and (patch.free or patch.remaining>rule.strength*rule.get("jam",-1.0)))

static func _edges(parts: Dictionary,spec: Dictionary,medium: String) -> Dictionary:
	var edges := {}
	for key in spec.parts:
		var p: Dictionary = spec.parts[key]
		var passage: Dictionary = p.get("passage",{})
		var sides: Array = passage.get("sides",[])
		var rate: float = passage.get("flow",{}).get(medium,0.0)
		if sides.size()!=2 or rate<=0 or not connected(parts[key],p): continue
		for i in 2:
			var outgoing: Dictionary = edges.get_or_add(sides[i],{})
			outgoing[sides[1-i]] = outgoing.get(sides[1-i],0.0)+rate
	return edges

static func _transport(s: Dictionary,rule: Dictionary,edges: Dictionary,isolated: bool,period: int,at: int) -> void:
	var elapsed: int = at-s.since
	if elapsed<=0: return
	var fraction := float(elapsed)/period
	var next := {}
	for room in s.rooms:
		var links: Dictionary = edges.get(room,{})
		var total := 0.0
		for weight in links.values(): total += weight*fraction
		var left: float = s.rooms[room]
		for dest in links:
			var flow := minf(left,s.rooms[room]*links[dest]*fraction/maxf(1.0,total))
			next[dest] = next.get(dest,0.0)+flow
			left -= flow
		next[room] = next.get(room,0.0)+left
	s.rooms.clear()
	for room in next:
		var held: float = next[room]*pow(1.0-rule.decay,fraction)
		if held>rule.get("resolution",0.000001): s.rooms[room] = held
	var released := 0.0 if isolated else minf(s.remaining,rule.rate*fraction)
	s.remaining -= released
	if released>0: s.rooms[rule.room] = s.rooms.get(rule.room,0.0)+released
	s.since = at
	if at==s.due: s.due += period

static func _rule(spec: Dictionary,k:String,source:Dictionary) -> Dictionary:
	if not source.has("external"): return spec.parts[k].release
	var rule: Dictionary = spec.reservoirs[source.external].duplicate()
	rule.type = source.external
	return rule

static func changed(state: Dictionary,spec: Dictionary,before: Dictionary,at: int) -> void:
	for k in state.sources.keys():
		var s: Dictionary = state.sources[k]
		var rule := _rule(spec,k,s)
		var edges := _edges(before,spec,rule.type)
		var next := _edges(state.parts,spec,rule.type)
		var isolated: bool = s.has("external") or before[k].isolated
		var closed: bool = s.has("external") or state.parts[k].isolated
		if isolated!=closed or s.rooms.keys().any(func(room):return edges.get(room,{})!=next.get(room,{})):
			_transport(s,rule,edges,isolated,spec.period,at)
		if closed: s.remaining = 0.0
		if s.remaining<=0 and s.rooms.is_empty(): state.sources.erase(k)

static func advance(state: Dictionary,spec: Dictionary,at: int) -> void:
	for k in state.sources.keys():
		var s: Dictionary = state.sources[k]
		if s.due>at: continue
		var rule := _rule(spec,k,s)
		_transport(s,rule,_edges(state.parts,spec,rule.type),s.has("external") or state.parts[k].isolated,spec.period,s.due)
		if s.remaining<=0 and s.rooms.is_empty(): state.sources.erase(k)
	var due := {}
	for p in state.pressure.values():
		if p.due>=0 and p.due<=at: due[p.part] = true
	if due.is_empty(): return
	var before: Dictionary = state.parts.duplicate(true)
	settle_loads(state,spec,at,due)
	settle_support_changes(state,spec,before,at,due)
	changed(state,spec,before,at)
	reschedule(state,spec,at,due)

static func _groups(state: Dictionary) -> Dictionary:
	var parts := {}
	for p in state.pressure.values():
		var entry: Dictionary = parts.get_or_add(p.part,{"load":0.0,"forces":[]})
		entry.load += p.load
		entry.forces.append(p)
	return parts

static func _rate(state: Dictionary,spec: Dictionary,k: String,load_value: float) -> float:
	var rule: Dictionary = spec.parts[k]
	var capacity := Fixed.capacity(state,spec,k)
	return maxf(0.0,load_value-capacity)*rule.get("creep",0.0)

static func settle_loads(state: Dictionary,spec: Dictionary,at: int,affected: Dictionary) -> void:
	if state.pressure.is_empty(): return
	var grouped := _groups(state)
	var work := {}
	for k in grouped:
		if not affected.has(k): continue
		var entry: Dictionary = grouped[k]
		var elapsed: int = at-entry.forces.front().last
		if elapsed<=0: continue
		var rate := _rate(state,spec,k,entry.load)
		work[k] = rate*elapsed/1000000.0
		for p in entry.forces: p.last = at
	for k in work: Fixed.absorb(state,spec,k,work[k],at)

# Settle the previous rate up to the instant a support path changes.
# Only dependants whose effective bearing changed are rescheduled.
static func settle_support_changes(state: Dictionary,spec: Dictionary,before: Dictionary,at: int,affected: Dictionary) -> void:
	var prior := {"parts":before}
	var grouped := _groups(state)
	while true:
		var changed := false
		for k in grouped:
			if affected.has(k) or Fixed.capacity(prior,spec,k)==Fixed.capacity(state,spec,k): continue
			var entry: Dictionary = grouped[k]
			var elapsed: int = at-entry.forces.front().last
			if elapsed>0:
				Fixed.absorb(state,spec,k,_rate(prior,spec,k,entry.load)*elapsed/1000000.0,at)
			for p in entry.forces: p.last = at
			affected[k] = true
			changed = true
		if not changed: return

static func reschedule(state: Dictionary,spec: Dictionary,at: int,affected: Dictionary) -> void:
	var grouped := _groups(state)
	for k in grouped:
		if not affected.has(k): continue
		var rule: Dictionary = spec.parts[k]
		var entry: Dictionary = grouped[k]
		var left: float = state.parts[k].remaining
		var rate := _rate(state,spec,k,entry.load)
		var due := -1
		if rate>0 and left>0:
			var delta: int = spec.period
			for threshold in [0.0,rule.get("failure",0.0)*rule.strength,rule.get("detach",0.0)*rule.strength,rule.get("jam",-1)*rule.strength,rule.get("disconnect",0.0)*rule.strength,rule.get("release",{}).get("threshold",0),rule.get("seal_loss",0)]:
				if threshold>=0 and left>threshold: delta = mini(delta,maxi(1,ceili((left-threshold)*1000000.0/rate)))
			due = at+delta
		for p in entry.forces: p.due = due

static func deadline(state: Dictionary) -> int:
	var edge := -1
	for item in state.sources.values()+state.pressure.values(): edge = Fixed.earlier(edge,item.due)
	return edge

static func _add(output: Dictionary,root: String,source: String,id: String,kind: String,where: Vector3,normal: Vector3,amount: float,medium: String,zones := {}) -> void:
	if amount<=0: return
	var key := JSON.stringify(["H3",root,source,id])
	output[key] = {"subject":id,"to":"H4" if kind=="person" else "E5","point":where,
		"normal":normal,"load":amount,"part":key,"medium":medium,"zones":zones.duplicate()}

static func loads(root: String,state: Dictionary,spec: Dictionary,scene: Dictionary) -> Dictionary:
	var result := {}
	for k in state.sources:
		var rule := _rule(spec,k,state.sources[k])
		for room in state.sources[k].rooms:
			var recipients: Dictionary = scene.inside.get(room,{})
			var amount: float = state.sources[k].rooms[room]*rule.dose
			for id in recipients:
				var local: Dictionary = recipients[id]
				_add(result,root,JSON.stringify([k,room]),id,local.kind,local.point,Vector3.ZERO,amount*local.coverage,rule.type,local.zones)
	var supports := _groups(state)
	for source in state.pressure:
		var p: Dictionary = state.pressure[source]
		var path: Dictionary = scene.rays.get(source,{})
		var remaining: float = p.load
		var layers: Array = path.get("layers",[])
		var i := 0
		while i<layers.size() and remaining>0:
			var first: float = layers[i].start
			var total := 0.0
			var parallel := []
			while i<layers.size() and layers[i].start-first<=spec.tolerance:
				parallel.append(layers[i])
				total += layers[i].weight
				i += 1
			var incoming := remaining
			for z in parallel:
				var portion: float = incoming*z.weight/total
				if z.kind=="component":
					var fraction: float = p.load/supports[p.part].load if supports[p.part].load>0 else 0.0
					remaining -= minf(portion,Fixed.capacity(state,spec,z.zone)*fraction)
					continue
				var ref := JSON.stringify(["H3",root,source,z.id])
				if result.has(ref):
					result[ref].load += portion
					result[ref].zones[z.zone] = result[ref].zones.get(z.zone,0.0)+portion
				else:
					_add(result,root,source,z.id,z.kind,z.point,p.normal,portion,"pressure",{z.zone:portion})
				remaining -= portion
	return result

static func changes(old: Dictionary,current: Dictionary,at: int) -> Array:
	var out := []
	for k in old.keys()+current.keys().filter(func(k):return not old.has(k)):
		var prev: Dictionary = old.get(k,{})
		var value: Dictionary = current.get(k,{})
		if not value.is_empty():
			value.since = prev.get("since",at)
			if not prev.is_empty() and value.medium!="pressure" and value.zones==prev.zones:
				# Co-motion does not restart a dose or generate a sensation.
				if value.load==prev.load and value.medium==prev.medium:
					value.point = prev.point
			if value==prev: continue
			value.since = at
		var msg: Dictionary = (value if not value.is_empty() else prev).duplicate(true)
		msg.from = prev.get("since",at)
		msg.until = at
		msg.change = "end" if value.is_empty() else ("begin" if prev.is_empty() else "change")
		if value.is_empty(): msg.load = 0.0
		out.append(msg)
	return out
