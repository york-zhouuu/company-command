extends RefCounted
## E2 projections. Consumers cannot request a world row, a pulse id or a trajectory.
const Health = preload("../health/service.gd")
var _world
var _through := 0
var _acts := {}
var _edition = preload("../runtime/edition.gd").new()

func _init(world) -> void:
	_world = world

# Only E2's sealed output links an actual emission to its E3 operator.
# The slot belongs to the emitting contribution, never to an aim alone.
static func _operator(effect: Dictionary, producer: Dictionary) -> String:
	if producer.owner!="E5" or not producer.record.has("projectile_output"): return ""
	var output: Dictionary = producer.record.projectile_output
	for issued in effect.get("releases",{}).values():
		if issued.subject!=producer.subject or issued.ordinal!=output.ordinal or issued.id!=output.id: continue
		for part in effect.intent:
			if part.owner!="E3" or part.key!=issued.id: continue
			var aim: Dictionary = part.record.get("aim",{})
			if aim.get("operator")==part.subject and aim.get("operation")==issued.operation and part.subject in part.record.get("team",[]):
				return part.subject
	return ""

func observe(sample: Dictionary, impression: Dictionary, exposed: Array, rules: Dictionary) -> Dictionary:
	var source: String = sample.get("subject","")
	var part: String = sample.get("part","")
	var exchange := false
	var basis: Dictionary = sample.basis
	if sample.has("ref"):
		var event: Dictionary = _world.entry(sample.ref[0])
		if event.is_empty(): return {}
		var pulse: Dictionary = event.pulses[sample.ref[1]]
		if pulse.has("recipient") or pulse.data.has("sentence") or pulse.data.has("interrupted") or pulse.data.has("contact"): return {}
		for effect in event.effects.values():
			if effect.ref!=pulse.effect: continue
			var producer: Dictionary = effect.intent[pulse.branch[-2]]
			if producer.owner=="H5": continue
			source = producer.subject
			var operator := _operator(effect,producer)
			if operator!="":
				source = operator
				exchange = impression.sense=="light"
	var location := {}
	var patch := {}
	var sensed: Dictionary = impression.location
	var pose: Dictionary = sample.frame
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
						var hit: Vector3 = sample.points[point].snapped(Vector3.ONE*step)
						if not samples.has(hit): samples.append(hit)
					patch = {"seq":basis.seq,"at":basis.at,"version":row.geometry.version,
						"entity":source,"part":part,"samples":samples,"error":step}
	return {"subject":source,"part":part,"engaged":exchange,"location":location,"patch":patch}

func _observe_act(actor: String, work: String, row: Dictionary) -> void:
	var acts: Dictionary = _acts.get_or_add(actor,{})
	acts.erase(work)
	acts[work] = row

func _commit(event: Dictionary) -> void:
	for effect in event.effects.values():
		for part in effect.intent:
			var operator := _operator(effect,part)
			if operator!="":
				_observe_act(operator,"fire",{"action":"fire","from":event.at,"to":event.at,"ended":true})
			if part.owner!="E3": continue
			var action: Dictionary = part.get("record",{})
			for released in action.get("released_controls",{}):
				var close: Dictionary = action.released_controls[released]
				for person in close.team:
					_observe_act(person,released,{"action":"interaction","from":close.from,"to":close.to,"ended":true})
			if action.get("outward") not in ["motion","rescue","interaction"]: continue
			var stopped: bool = effect.get("physical",{}).has("stopped")
			var finish: int = mini(event.at,action.to)
			if finish<action.from: continue
			if action.get("phase") in ["start","exchange"] and stopped: continue
			var work: String = action.get("work",action.outward)
			for actor in action.get("replaced",[]):
				_observe_act(actor,work,{"action":action.outward,"from":action.get("previous_start",event.at),"to":event.at,"ended":true})
			var performers: Array = action.get("active",action.get("participants",[part.subject]))
			for actor in performers:
				_observe_act(actor,work,{"action":action.outward,"from":action.from,"to":finish,"ended":stopped or action.get("end",true)})
			if action.get("carried",false) and action.recipient not in performers:
				_observe_act(action.recipient,work,{"action":"carried","from":action.from,"to":finish,"ended":stopped or action.get("end",true)})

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
		var visible := []
		for action in _acts.get(actor,{}).values():
			var finish: int = cut.at if action.action=="interaction" and not action.ended else action.to
			if finish<links[actor].since or finish+window<=cut.at: continue
			var disclosed: Dictionary = action.duplicate()
			disclosed.to = finish
			disclosed.from = maxi(action.from,links[actor].since)
			visible.append(disclosed)
		if not visible.is_empty():
			field.actions = visible
			field.action = visible.back().duplicate()
		output[actor] = {"observer":actor,"data":field}
	if _world.missing(): return {}
	_edition.publish(scope,output)
	return _edition.port()

var _declared_people := {}

func set_declared_people(people: Array) -> void:
	for id in people:
		_declared_people[id] = true

func fact(condition: Dictionary, cut: Dictionary) -> Dictionary:
	if cut!=_world.cursor(): return {}
	var id: String = condition.subject
	var row: Dictionary = _world.row_at(id,cut)
	if _world.missing(): return {}
	if row.is_empty():
		var kind: String = condition.kind
		var character_condition: bool = kind in ["present","zone","extracted"] or (kind=="pose" and condition.get("path",[]).is_empty() and condition.get("value") is String)
		if _declared_people.has(id) and character_condition:
			var met: bool = kind=="present" and not condition.get("value",true)
			return {"met":met,"status":"not_present","at":cut.at,"seq":cut.seq,"event":{}}
		return {}
	var exit := {}
	if not row.is_empty() and not row.get("present",false):
		exit = _world.departure(id,cut)
		if exit.has("error"): return {}
	if condition.kind=="extracted":
		var matches: bool = not exit.is_empty()
		if matches and condition.has("zone"): matches = condition.zone==exit.action.get("zone")
		return {"met":matches and exit.at==cut.at,"at":cut.at,"seq":exit.seq if matches else cut.seq,
			"event":{"seq":exit.seq,"at":exit.at} if matches else {}}
	var value := _match_row(condition,cut,row)
	if value.is_empty() or exit.is_empty(): return value
	value.event = {"seq":exit.seq,"at":exit.at}
	if exit.at!=cut.at: return value
	var prior := {"run":cut.run,"seq":exit.seq-1,"at":exit.at}
	var source: Dictionary = _world.row_at(id,prior)
	if not source.get("present",false): return {}
	var before := _match_row(condition,prior,source)
	if before.is_empty() or _world.missing(): return {}
	value.before = before
	value.exit_seq = exit.seq
	return value

func _match_row(condition: Dictionary, cut: Dictionary, row: Dictionary) -> Dictionary:
	var id: String = condition.subject
	var result: bool = row.get("present",false)
	match condition.kind:
		"zone":
			var pose: Dictionary = _world.location(id,cut) if result else {}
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
	return {"through":_through,"delivery":_edition.capture()}

func restore(saved: Dictionary) -> bool:
	if not saved.get("through") is int or saved.through<0 or saved.through>_world.cursor().seq: return false
	_acts.clear()
	_through = 0
	while _through<saved.through:
		var event: Dictionary = _world.entry(_through+1)
		if event.is_empty(): return false
		_commit(event)
		_through += 1
	return _edition.restore(saved.get("delivery",{}))
