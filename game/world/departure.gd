extends RefCounted
## A withdrawal has one E3 action and independent origin contributions.
## Projection, admission and recovery use the same original bundle.

static func read(intent: Array, seq: int, at: int, log, world) -> Dictionary:
	if intent.is_empty(): return {"error":"missing_exit_intent"}
	for part in intent:
		if not part is Dictionary or not part.get("retired") is Array or not part.get("record") is Dictionary or not part.has_all(["key","owner","subject"]):
			return {"error":"invalid_contribution"}
	var lead: Dictionary = intent.front()
	var required := false
	var ids := {}
	for part in intent:
		if part.record.has("extraction") and part.key!=lead.key: return {"error":"secondary_extraction"}
		for id in part.retired:
			if part.owner=="E1": continue
			if ids.has(id): return {"error":"duplicate_retirement"}
			ids[id] = part.owner
			required = true
	if not required and not lead.record.has("extraction"): return {}
	var action = lead.record.get("extraction")
	if lead.owner!="E3" or not action is Dictionary or not ids.has(lead.subject): return {"error":"unauthorized_extraction"}
	if not action.get("work") is String or action.work=="" or not action.get("roots") is Array or action.roots.is_empty():
		return {"error":"missing_exit_action"}
	if action.has("zone")==action.has("rear"): return {"error":"ambiguous_exit"}
	if action.has("zone") and (not action.zone is String or action.zone==""): return {"error":"missing_exit_zone"}
	if action.has("rear") and (not action.rear is Array or action.rear.size()!=2): return {"error":"missing_rear_receipt"}
	for part in intent:
		if part.owner=="B1":
			var interrupted: Dictionary = part.record.get("withdrawal",{})
			if interrupted.get("group")!=lead.key or not (ids.has(interrupted.get("speaker")) or ids.has(part.subject)):
				return {"error":"unrelated_utterance"}
			for field in ["edits","entries","created","retired","letters","ack","paths","contacts","acquisitions","footprint"]:
				if not part[field].is_empty(): return {"error":"speech_mutation"}
			if part.pulses.size()!=1 or part.basis[0]>=seq or part.basis[1]>=at: return {"error":"invalid_utterance"}
			var pulse: Dictionary = part.pulses.front()
			if pulse.start!=part.basis[1] or pulse.end!=at or not pulse.data.get("interrupted",false) or pulse.data.has("sentence"):
				return {"error":"invalid_fragment"}
		elif part.get("basis")!=[seq-1,at]: return {"error":"stale_extraction"}
		if part.owner=="E1" and not part.retired.is_empty(): return {"error":"mixed_retirement"}
	var pending := []
	for root in action.roots: pending.append([root,""])
	var found := {}
	while not pending.is_empty():
		var link: Array = pending.pop_back()
		var id = link[0]
		if not ids.has(id) or found.has(id): return {"error":"incomplete_exit_tree"}
		var state: Dictionary = log.row(id,seq-1)
		if not state.get("present",false) or state.get("origin")!=ids[id]: return {"error":"missing_exit_origin"}
		if not world.permits_exit(ids[id],state):
			return {"error":"invalid_exit_owner"}
		var host: String = state.get("placement",{}).get("host","")
		if host!=link[1]:
			return {"error":"invalid_exit_root"}
		found[id] = true
		for child in state.get("members",[]): pending.append([child,id])
	if found.size()!=ids.size(): return {"error":"unrelated_exit_member"}
	var issue := _original(action,lead.subject,intent,log,seq,at,world.exit_zones)
	if issue!="": return {"error":issue}
	return {"ids":ids,"action":action,"seq":seq,"at":at}

static func _original(action: Dictionary, actor: String, parts: Array, log, seq: int, at: int, zones: Dictionary) -> String:
	var roots: Array = action.roots
	if actor!=roots.front(): return "different_exit_actor"
	var first: Dictionary = log.row(actor,seq-1)
	if action.has("zone"):
		if not zones.has(action.zone): return "unknown_exit_zone"
		for id in roots:
			var row: Dictionary = log.row(id,seq-1)
			if not preload("zone.gd").contains(zones[action.zone],row.placement.point): return "outside_extraction"
	if action.work.begins_with("E3.walk/"):
		if not action.has_all(["term","revision","zone"]) or roots.size()!=1 or first.kind!="person" or not first.get("carriers",[]).is_empty():
			return "invalid_walk_exit"
		return ""
	var vehicle: bool = action.work.begins_with("E3.vehicle/")
	var ref = action.get("effect" if vehicle else "origin")
	if not ref is Array or ref.size()!=2 or not ref[0] is int or ref[0]>=seq: return "missing_exit_origin"
	var prior: Dictionary = log.effect(ref)
	if prior.is_empty() or prior.get("physical",{}).has("stopped"): return "unconfirmed_arrival"
	var operator: Dictionary = prior.intent.front()
	var operation: Dictionary = operator.record
	if operator.owner!="E3" or operation.get("work")!=action.work or operation.get("to",at+1)>at: return "different_exit_work"
	if not vehicle:
		if not action.work.begins_with("rescue/") or not action.has_all(["patient","team","zone"]): return "unknown_exit_method"
		if roots!=action.team+[action.patient] or first.kind!="person" or operation.get("arrived")!=action.zone: return "different_rescue"
		if operation.get("recipient")!=action.patient or operation.get("participants")!=action.team: return "different_team"
		if log.row(action.patient,seq-1).get("carriers")!=action.team or not prior.owners.has("H4"): return "unconfirmed_carriers"
		return ""
	if first.kind!="vehicle": return "invalid_fleet_root"
	var claim: Dictionary = first.hull.recovery
	if claim.get("motion",claim.get("receipt"))!=operator.key or claim.get("operator")!=operator.subject or claim.get("at")!=operation.to: return "unconfirmed_operator"
	if not prior.intent.any(func(part):return part.owner=="H3" and part.subject==actor and part.edits.get(actor,{}).get("hull",{}).get("recovery")==claim): return "unconfirmed_fleet"
	if action.has("rear"):
		if action.rear!=ref or claim.get("completed")!="received" or not claim.has("rear") or claim.rear!=operation.get("rear"): return "unconfirmed_rear"
	elif claim.get("zone")!=action.zone or operation.get("zone")!=action.zone: return "different_exit_zone"
	var units := [actor]
	if claim.get("source")=="tow":
		if not claim.get("attached",false): return "detached_tow"
		units.append(claim.tractor)
	if units!=roots: return "different_fleet"
	for id in units:
		var vehicle_row: Dictionary = log.row(id,seq-1)
		if vehicle_row.kind!="vehicle" or not parts.any(func(part): return part.owner=="H3" and part.subject==id and part.record.get("recovery")==ref): return "missing_fleet_receipt"
		if log.row(id,ref[0]).placement!=vehicle_row.placement: return "displaced_vehicle"
	return ""

static func recover(event: Dictionary, seq: int, log, world) -> String:
	var exited := {}
	for group in event.effects.values():
		if not group.get("intent") is Array: return "missing_effect_intent"
		var receipt := read(group.intent,seq,event.at,log,world)
		if receipt.has("error"): return receipt.error
		for id in receipt.get("ids",{}):
			if exited.has(id) or event.patch.get(id,{}).get("present")!=false: return "unconfirmed_exit"
			exited[id] = true
	for id in event.patch:
		if event.patch[id].get("present")!=false or exited.has(id): continue
		var state: Dictionary = log.row(id,seq-1)
		if state.get("origin")!="E1" or state.get("kind")!="resource": return "missing_exit_reason"
	return ""
