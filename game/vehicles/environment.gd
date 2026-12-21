extends RefCounted
const Fixed = preload("structure.gd")
const Geometry = preload("../spatial/vehicle_contact.gd")

# Flow uses the same starting concentrations on all edges. Changing an
# aperture accrues its previous open time without introducing a new tick.
static func accrue(state: Dictionary,spec: Dictionary,at: int) -> void:
	for k in state.sources:
		var s: Dictionary = state.sources[k]
		var medium: String = spec.parts[k].release.type
		var elapsed: int = at-s.get("since",s.due-spec.period)
		if elapsed<=0: continue
		for gate in spec.parts:
			var rule: Dictionary = spec.parts[gate]
			if not rule.has("passage") or rule.passage.get("sides",[]).size()!=2: continue
			var p: Dictionary = state.parts[gate]
			if not p.open and p.remaining>rule.get("seal_loss",0): continue
			var rate: float = rule.passage.get("flow",{}).get(medium,0)
			if rate>0:
				var weights: Dictionary = s.get_or_add("weights",{})
				weights[gate] = weights.get(gate,0.0)+rate*elapsed/spec.period
		s.since = at

static func _transport(source: Dictionary,rule: Dictionary,spec: Dictionary) -> void:
	var released := minf(rule.rate,source.remaining)
	source.remaining -= released
	var stock: Dictionary = source.rooms.duplicate()
	stock[rule.room] = stock.get(rule.room,0.0)+released
	var transfers := {}
	for k in source.get("weights",{}):
		var ends: Array = spec.parts[k].passage.sides
		for i in 2:
			var link: Dictionary = transfers.get_or_add(ends[i],{})
			link[ends[1-i]] = link.get(ends[1-i],0.0)+source.weights[k]
	var next := {}
	for room in stock:
		var edges: Dictionary = transfers.get(room,{})
		var total := 0.0
		for weight in edges.values(): total += weight
		var left: float = stock[room]
		for destination in edges:
			var flow := minf(left,stock[room]*edges[destination]/maxf(1.0,total))
			next[destination] = next.get(destination,0.0)+flow
			left -= flow
		next[room] = next.get(room,0.0)+left
	source.rooms.clear()
	for room in next:
		var held: float = next[room]*(1.0-rule.decay)
		if held>rule.get("resolution",0.000001): source.rooms[room] = held
	source.weights = {}
	source.since = source.due
	source.due += spec.period

static func advance(state: Dictionary,spec: Dictionary,at: int) -> void:
	var due := []
	for s in state.sources.values():
		if s.due<=at and s.due not in due: due.append(s.due)
	due.sort()
	for edge in due: accrue(state,spec,edge)
	for key in state.sources.keys():
		var s: Dictionary = state.sources[key]
		if s.due>at: continue
		var rule: Dictionary = spec.parts[key].release
		if state.parts[key].isolated: s.remaining = 0.0
		_transport(s,rule,spec)
		if s.remaining<=0 and s.rooms.is_empty(): state.sources.erase(key)
	for force in state.pressure.values():
		if force.due>=0 and force.due<=at:
			settle_loads(state,spec,at)
			reschedule(state,spec,at)
			break

# All sources bearing on one part share its support. Settle the old
# interval before changing any source, restraint or local reserve.
static func _groups(state: Dictionary) -> Dictionary:
	var parts := {}
	for p in state.pressure.values():
		var entry: Dictionary = parts.get_or_add(p.part,{"load":0.0,"forces":[]})
		entry.load += p.load
		entry.forces.append(p)
	return parts

static func _rate(state: Dictionary,rule: Dictionary,k: String,load_value: float) -> float:
	var capacity: float = rule.get("brace_load",0.0) if state.parts[k].braced else rule.get("bearing",0.0)
	return maxf(0.0,load_value-capacity)*rule.get("creep",0.0)

static func settle_loads(state: Dictionary,spec: Dictionary,at: int) -> void:
	if state.pressure.is_empty(): return
	accrue(state,spec,at)
	var grouped := _groups(state)
	for k in grouped:
		var entry: Dictionary = grouped[k]
		var elapsed: int = at-entry.forces.front().last
		if elapsed<=0: continue
		var rate := _rate(state,spec.parts[k],k,entry.load)
		Fixed.absorb(state,spec,k,rate*elapsed/1000000.0,at)
		for p in entry.forces: p.last = at

static func reschedule(state: Dictionary,spec: Dictionary,at: int) -> void:
	var grouped := _groups(state)
	for k in grouped:
		var rule: Dictionary = spec.parts[k]
		var entry: Dictionary = grouped[k]
		var left: float = state.parts[k].remaining
		var rate := _rate(state,rule,k,entry.load)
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

static func _add(output: Dictionary,root: String,source: String,id: String,kind: String,where: Vector3,normal: Vector3,amount: float,medium: String) -> void:
	if amount<=0: return
	var key := JSON.stringify(["H3",root,source,id])
	output[key] = {"subject":id,"to":"H4" if kind=="person" else "E5","point":where,
		"normal":normal,"load":amount,"part":key,"medium":medium}

static func loads(root: String,state: Dictionary,spec: Dictionary,scene: Dictionary) -> Dictionary:
	var result := {}
	for k in state.sources:
		var rule: Dictionary = spec.parts[k].release
		for room in state.sources[k].rooms:
			var recipients: Dictionary = scene.inside.get(room,{})
			var amount: float = state.sources[k].rooms[room]*rule.dose/maxi(1,recipients.size())
			for id in recipients:
				var local: Dictionary = recipients[id]
				_add(result,root,JSON.stringify([k,room]),id,local.kind,local.point,Vector3.ZERO,amount,rule.type)
	var supports := _groups(state)
	for source in state.pressure:
		var p: Dictionary = state.pressure[source]
		var path := Geometry.trace(scene,p,[])
		var remaining: float = p.load
		for z in path.get("layers",[]):
			if z.kind=="component":
				var rule: Dictionary = spec.parts[z.zone]
				var allowance: float = rule.get("brace_load",0.0) if state.parts[z.zone].braced else rule.get("bearing",0.0)*state.parts[z.zone].remaining/rule.strength
				var portion: float = p.load/supports[p.part].load if supports[p.part].load>0 else 0.0
				remaining = maxf(0,remaining-allowance*portion)
				continue
			_add(result,root,source,z.id,z.kind,z.point,p.normal,remaining,"pressure")
			break
	return result

static func changes(old: Dictionary,current: Dictionary,at: int) -> Array:
	var out := []
	for k in old.keys()+current.keys().filter(func(k):return not old.has(k)):
		var prev: Dictionary = old.get(k,{})
		var value: Dictionary = current.get(k,{})
		if not value.is_empty():
			value.since = prev.get("since",at)
			if value==prev: continue
			value.since = at
		var msg: Dictionary = (value if not value.is_empty() else prev).duplicate(true)
		msg.from = prev.get("since",at)
		msg.until = at
		msg.change = "end" if value.is_empty() else ("begin" if prev.is_empty() else "change")
		if value.is_empty(): msg.load = 0.0
		out.append(msg)
	return out
