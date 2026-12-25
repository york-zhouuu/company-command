extends RefCounted
## H4. One materialized anchor per person. Deadlines are derived from
## changed rates, never from the number of engine or observation frames.
const US := 1000000.0

static func _blocks(entries: Dictionary) -> Dictionary:
	var result := {}
	for key in entries:
		result[key] = {"blocks":entries[key].blocks.duplicate()}
	return result

static func declaration() -> Dictionary:
	return {"version":3,"fields":{"injuries":{"type":TYPE_DICTIONARY},
		"body_limits":{"type":TYPE_DICTIONARY,"indexed":true,"project":{"E4":_blocks}}}}

static func initial(profile: String, version: String) -> Dictionary:
	return {"profile":profile,"version":version,"at":0,"loss":0.0,"dead":false,
		"regions":{},"pressure":{},"support":{},"revision":0,"last":[]}

static func _region(state: Dictionary, zone: String) -> Dictionary:
	return state.regions.get_or_add(zone,{"damage":0.0,"bleed":0.0,"treated":0.0,"sources":[]})

static func hit(state: Dictionary, body: Dictionary, portions: Dictionary, key: String) -> Dictionary:
	var used := 0.0
	var remaining := 0.0
	var affected := {}
	for zone in portions:
		var tissue: Dictionary = body.zones[zone]
		var absorbed := minf(portions[zone],tissue.capacity)
		remaining += portions[zone]-absorbed
		used += absorbed
		if absorbed<=0:
			continue
		var harm: float = absorbed*tissue.impact
		var wound := _region(state,zone)
		wound.damage += harm
		wound.bleed += harm*tissue.loss
		wound.sources.append({"share":key,"at":state.at,"damage":harm,"bleed":harm*tissue.loss})
		affected[zone] = harm
	return {"used":used,"remaining":remaining,"affected":affected}

static func care(state: Dictionary, event: Dictionary, step: Dictionary, at: int) -> void:
	if step.op=="release":
		state.support.erase(event.action)
		return
	if step.op in ["handover","evacuate"]:
		state.custody = {"action":event.action,"to":event.receiver,"at":at,"stage":step.op}
		_drop_superseded_support(state)
		if step.has("aftercare") and not state.dead:
			state.support[event.action] = {"zone":event.zone,"amount":step.aftercare.strength,
				"until":at+step.aftercare.duration,"custody":state.custody.duplicate()}
		return
	if state.dead:
		return
	var wound: Dictionary = state.regions.get(event.zone,{})
	match step.op:
		"dress":
			if not wound.is_empty():
				wound.bleed *= 1.0-step.strength
				wound.treated = maxf(step.strength,wound.treated)
		"support":
			state.support[event.action] = {"zone":event.zone,"amount":step.strength,"until":at+step.hold}
		"recover":
			if not wound.is_empty():
				wound.treated = maxf(step.strength,wound.treated)

static func exposure(state: Dictionary, profile: Dictionary) -> Dictionary:
	var loads := {}
	for pressure in state.pressure.values():
		for zone in pressure.loads:
			var medium: String = pressure.get("medium","pressure")
			var rate_factor: float = profile.zones[zone].pressure if medium=="pressure" else profile.zones[zone].get("exposure",{}).get(medium,0.0)
			if rate_factor>0 and pressure.loads[zone]>0:
				loads[zone] = loads.get(zone,0.0)+pressure.loads[zone]*rate_factor
	return loads

static func _rates(state: Dictionary, profile: Dictionary) -> Dictionary:
	var rate := {"net":0.0,"regions":exposure(state,profile)}
	var affected: bool = not rate.regions.is_empty()
	for zone in state.regions:
		var wound: Dictionary = state.regions[zone]
		var aid := 0.0
		for item in state.support.values():
			if item.zone==zone:
				aid = maxf(aid,item.amount)
		rate.net += wound.bleed*(1.0-aid)
		if not rate.regions.has(zone) and wound.bleed<=0 and wound.damage>0 and wound.treated>0:
			rate.regions[zone] = -wound.treated*profile.zones[zone].heal
	if rate.net==0 and state.loss>0 and not affected:
		rate.net = -profile.recover
	return rate

static func finish(state: Dictionary, profile: Dictionary) -> void:
	if state.dead:
		return
	state.dead = state.loss>=profile.fatal
	for zone in state.regions:
		if state.regions[zone].damage>=profile.zones[zone].critical and profile.zones[zone].get("vital",false):
			state.dead = true
	if state.dead:
		state.death_at = state.at
		state.support.clear()

static func _cross(value: float, rate: float, limits: Array, edge: int, at: int) -> int:
	if rate==0:
		return edge
	for limit in limits:
		if (rate>0 and value>=limit) or (rate<0 and value<limit) or (limit==0 and value==0):
			continue
		var duration: float = (limit-value)*US/rate
		if duration<0:
			continue
		var delay := floori(duration)+1 if rate<0 and limit>0 else ceili(duration)
		var stamp := at+maxi(1,delay)
		if edge<0 or stamp<edge:
			edge = stamp
	return edge

static func deadline(state: Dictionary, profile: Dictionary) -> int:
	if state.dead:
		return -1
	var rate := _rates(state,profile)
	var edge := _cross(state.loss,rate.net,[0,profile.effort_limit,profile.faint,profile.fatal],-1,state.at)
	for aid in state.support.values():
		if edge<0 or aid.until<edge:
			edge = aid.until
	for zone in rate.regions:
		var tissue: Dictionary = profile.zones[zone]
		var value: float = state.regions.get(zone,{}).get("damage",0.0)
		edge = _cross(value,rate.regions[zone],[0,tissue.disable,tissue.critical],edge,state.at)
	return edge

# Advance the open interval first. The caller combines all achieved steps
# and hits at its right edge before deriving the final capacities.
static func advance(state: Dictionary, profile: Dictionary, at: int) -> void:
	while state.at<at and not state.dead:
		var edge := deadline(state,profile)
		var through := at if edge<0 else mini(at,edge)
		var dt: float = (through-state.at)/US
		var rate := _rates(state,profile)
		state.loss = maxf(0,state.loss+rate.net*dt)
		for zone in rate.regions:
			var wound := _region(state,zone)
			wound.damage = maxf(0,wound.damage+rate.regions[zone]*dt)
		state.at = through
		for action in state.support.keys():
			if state.support[action].until<=through:
				state.support.erase(action)
		if through<at:
			finish(state,profile)
	state.at = at

# Rebuild from the last on-field fact, never from a previous query.
static func after_handoff(last: Dictionary, profile: Dictionary, at: int) -> Dictionary:
	var state: Dictionary = last.facts.injuries.duplicate(true)
	advance(state,profile,last.departure.at)
	finish(state,profile)
	leave_field(state)
	advance(state,profile,at)
	finish(state,profile)
	return state

static func _drop_superseded_support(state: Dictionary) -> void:
	for id in state.support.keys():
		var aid: Dictionary = state.support[id]
		if aid.has("custody") and aid.custody!=state.get("custody"): state.support.erase(id)

static func leave_field(state: Dictionary) -> void:
	state.pressure.clear()
	_drop_superseded_support(state)
	for id in state.support.keys():
		var support: Dictionary = state.support[id]
		if not support.has("custody"): state.support.erase(id)

static func options(state: Dictionary, profile: Dictionary, function: String) -> Array:
	if state.dead or state.loss>=profile.faint: return []
	if state.loss>=profile.effort_limit and function in profile.get("strenuous",[]): return []
	var choices := []
	var chains: Array = profile.functions.get(function,[])
	for i in chains.size():
		if chains[i].any(func(z):return state.regions.get(z,{}).get("damage",0)>=profile.zones[z].disable): continue
		var parts: Array = profile.exclusive[function][i] if profile.get("exclusive",{}).has(function) else []
		if parts not in choices: choices.append(parts.duplicate())
	return choices

static func limits(state: Dictionary, profile: Dictionary) -> Dictionary:
	var awake: bool = not state.dead and state.loss<profile.faint
	var blocked := []
	var gains := {}
	for zone in state.regions:
		var tissue: Dictionary = profile.zones[zone]
		if state.regions[zone].damage>=tissue.disable:
			for sense in tissue.get("gain",{}):
				gains[sense] = gains.get(sense,1.0)*tissue.gain[sense]
	for function in profile.functions:
		if options(state,profile,function).is_empty(): blocked.append(function)
	if not awake:
		for function in ["move","service","observe","communicate","rescue"]:
			if function not in blocked:
				blocked.append(function)
	var limits := {"blocks":blocked,"sensory":{"conscious":awake,"dead":state.dead,"gain":gains,
		"load":minf(1.0,state.loss/profile.fatal)},"from":state.at,"review":deadline(state,profile)}
	return limits

static func signs(state: Dictionary, profile: Dictionary, zone: String) -> Dictionary:
	var wound: Dictionary = state.regions.get(zone,{})
	var sign: Dictionary = profile.zones[zone].signs
	var result := {}
	for key in sign:
		match key:
			"bleeding":
				if wound.get("bleed",0)>0:
					result[key] = sign[key]
			"injury":
				if wound.get("damage",0)>0:
					result[key] = sign[key]
			"unresponsive":
				if state.dead or state.loss>=profile.faint:
					result[key] = sign[key]
	return result
