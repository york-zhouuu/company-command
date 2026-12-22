extends RefCounted
## E2 projections. Consumers cannot request a world row, a pulse id or a trajectory.
const Health = preload("../health/service.gd")
var _world
var _through := 0
var _acts := {}
var _edition = preload("../runtime/edition.gd").new()

func _init(world) -> void:
	_world = world

# A fire contribution belongs to the same accepted E3 step as its E5
# emission. The item alone says nothing about a particular operator.
static func _operator(effect: Dictionary, gear: String) -> String:
	var action := ""
	for part in effect.intent:
		if part.owner=="E5" and part.subject==gear and part.record.has("emission"):
			action = part.record.emission.id
	if action!="":
		for part in effect.intent:
			if part.owner=="E3" and part.key==action and part.record.has("team"):
				return part.subject
	return ""

func observe(observer: String, proof: Array, impression: Dictionary, exposed: Array, rules: Dictionary) -> Dictionary:
	if proof.is_empty() or proof[0] not in ["surface","pulse"]: return {}
	var source := ""
	var part := ""
	var exchange := false
	var basis := {}
	if proof[0]=="surface":
		basis = {"run":_world.run,"at":proof[3],"seq":proof[2]}
		source = proof[1][0]
		part = proof[1][1]
	else:
		var event: Dictionary = _world.entry(proof[1][0])
		if event.is_empty(): return {}
		var pulse: Dictionary = event.pulses[proof[1][1]]
		if pulse.has("recipient") or pulse.data.has("sentence") or pulse.data.has("interrupted") or pulse.data.has("contact"): return {}
		basis = _world.point_at(impression.to)
		for effect in event.effects.values():
			if effect.ref!=pulse.effect: continue
			var producer: Dictionary = effect.intent[pulse.branch[-2]]
			source = producer.subject
			if producer.owner=="E5" and producer.record.has("emission"):
				var operator := _operator(effect,source)
				if operator!="":
					source = operator
					exchange = impression.sense=="light"
			elif producer.owner=="E3":
				exchange = producer.record.get("outward")=="fire" and impression.sense=="light"
	var location := {}
	var patch := {}
	var sensed: Dictionary = impression.location
	var pose: Dictionary = _world.location(observer,basis)
	if not sensed.is_empty() and not pose.is_empty():
		var step := maxf(rules.step,sensed.error)
		var offset: Vector3 = pose.basis*sensed.relative
		if impression.sense=="sound":
			location = {"bearing":snappedf(rad_to_deg(atan2(offset.x,-offset.z)),rules.bearing),"width":rules.bearing}
		else:
			location = {"point":(pose.point+offset).snapped(Vector3.ONE*step),"error":step}
			if rules.surface and not part.is_empty() and not exposed.is_empty() and impression.source=="direct":
				var row: Dictionary = _world.row_at(source,basis)
				if row.has("structure"):
					var samples := []
					for point in exposed:
						var sample: Vector3 = point.snapped(Vector3.ONE*step)
						if not samples.has(sample): samples.append(sample)
					patch = {"seq":basis.seq,"at":basis.at,"version":row.geometry.version,
						"entity":source,"part":part,"samples":samples,"error":step}
	return {"subject":source,"part":part,"engaged":exchange,"location":location,"patch":patch}

func _commit(event: Dictionary) -> void:
	for effect in event.effects.values():
		for part in effect.intent:
			if part.owner=="E5" and part.record.has("emission"):
				var operator := _operator(effect,part.subject)
				if operator!="":
					_acts[operator] = {"action":"fire","from":event.at,"to":event.at,"ended":true}
			if part.owner!="E3": continue
			var action: Dictionary = part.get("record",{})
			if action.get("outward") not in ["motion","rescue","fire"]: continue
			var stopped: bool = effect.get("physical",{}).has("stopped")
			var finish: int = mini(event.at,action.to)
			if finish<action.from: continue
			var performers: Array = action.get("active",action.get("participants",[part.subject]))
			for actor in performers:
				_acts[actor] = {"action":action.outward,"from":action.from,"to":finish,"ended":stopped or action.get("end",true)}
			if action.get("carried",false) and action.recipient not in performers:
				_acts[action.recipient] = {"action":"carried","from":action.from,"to":finish,"ended":stopped or action.get("end",true)}

func outward(scope: Dictionary, links: Dictionary, cut: Dictionary, step: float, window: int) -> Dictionary:
	while _through<cut.seq:
		var event: Dictionary = _world.entry(_through+1)
		if event.is_empty(): return {}
		_commit(event)
		_through += 1
	var output := {}
	for actor in links:
		var pose: Dictionary = _world.location(actor,cut)
		if pose.is_empty(): continue
		var row: Dictionary = _world.row_at(actor,cut)
		var field := {"kind":"friendly","location":{"point":pose.point.snapped(Vector3.ONE*step),"error":step},
			"pose":row.get("pose",""),"facing":-pose.basis.z,"signs":Health.outward(row)}
		if row.placement.has("floor"): field.location.floor = row.placement.floor
		var action: Dictionary = _acts.get(actor,{})
		if action.get("to",-1)>=links[actor].since and action.to+window>cut.at:
			field.action = action.duplicate()
			field.action.from = maxi(field.action.from,links[actor].since)
		output[actor] = {"observer":actor,"data":field}
	if _world.missing(): return {}
	_edition.publish(scope,output)
	return _edition.port()

func fact(condition: Dictionary, cut: Dictionary) -> Dictionary:
	var id: String = condition.subject
	var row: Dictionary = _world.row_at(id,cut)
	if row.is_empty() or _world.missing(): return {}
	var result: bool = row.get("present",false)
	match condition.kind:
		"zone":
			var pose: Dictionary = _world.location(id,cut)
			if result and pose.is_empty(): return {}
			result = result and condition.bounds.has_point(pose.point)
		"structure","functions","hull","passage","pose":
			if result and not row.has(condition.kind): return {}
			var value = row.get(condition.kind)
			for field in condition.get("path",[]):
				if result and (not value is Dictionary or not value.has(field)): return {}
				if result: value = value[field]
			result = result and value==condition.value
		"present": result = result==condition.get("value",true)
		_: return {}
	return {"met":result,"at":cut.at,"seq":cut.seq}

func capture() -> Dictionary:
	return {"through":_through,"acts":_acts,"delivery":_edition.capture()}

func restore(saved: Dictionary) -> bool:
	if not saved.get("through") is int or saved.through>_world.cursor().seq or not saved.get("acts") is Dictionary: return false
	_through = saved.through
	_acts = saved.acts
	return _edition.restore(saved.get("delivery",{}))
