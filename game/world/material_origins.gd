extends RefCounted
## E2 links the last accepted contact to its activation time. No thermal
## integrator lives here. The lines refer to immutable published contacts.
var _open := {}
var _closing := {}
var had_heat := false

func accept(packets: Array,at: int) -> void:
	for packet in packets:
		var lines: Dictionary = packet.action.heating
		if lines.is_empty(): _open.erase(packet.target)
		else: _open[packet.target] = {"since":at,"lines":lines}

func proof(covered: Dictionary) -> Dictionary:
	if not _closing.is_empty() or _open.size()!=covered.size(): return {"error":"incomplete_thermal_boundary"}
	for id in _open:
		if _open[id].lines!=covered.get(id): return {"error":"changed_thermal_coverage"}
	return {"prior":had_heat,"rows":_open}

static func _origins(lines: Dictionary) -> Dictionary:
	var refs := {}
	for key in lines: refs[key] = lines[key].effect
	return refs

# An independent collision or a support failure can close an interval
# even if no field changed. Its final receipt must arrive at the same time.
func reopen(event: Dictionary,live: Dictionary,profiles: Dictionary,world) -> String:
	if not _closing.is_empty() and _closing.values().front().at!=event.at: return "missed_thermal_transfer"
	var deliveries := []
	var endings := {}
	var contributors := {}
	for group in event.effects.values():
		var part: Dictionary = group.intent.front()
		if part.owner=="H5" and part.record.has("thermal") and not group.get("physical",{}).has("stopped"):
			deliveries.append(group)
		if part.owner!="H2": continue
		for cause in group.get("causes",[]): contributors[cause] = group.ref
		var ends: Dictionary = part.record.get("thermal_ends",{})
		var accrued: Dictionary = part.record.get("thermal",{})
		if not ends.has_all(accrued.keys()): return "unclosed_material_amount"
		for id in ends:
			var old: Dictionary = _open.get(id,{})
			if old.is_empty() or endings.has(id) or part.record.thermal_ends[id]!=_origins(old.lines):
				return "different_thermal_origin"
			var cut := {"at":event.at,"seq":group.ref[0]-1,"run":world.run}
			if accrued.has(id)!=(event.at>old.since) or not world.collective.heat_closed(cut,id,old,accrued.get(id,{})):
				return "unproven_thermal_amount"
			endings[id] = {"at":event.at,"proof":group.ref}

	if deliveries.size()>1: return "competing_heat_inputs"
	for group in deliveries:
		var physical = group.get("physical",{}).get("effect")
		if physical==null or contributors.get(group.ref)!=physical: return "unconfirmed_thermal_delivery"
		var part: Dictionary = group.intent.front()
		if part.basis!=[group.ref[0]-1,event.at] or part.contacts.is_empty(): return "misplaced_thermal_input"
		var prior := {}
		var seen := {}
		for packet in part.contacts:
			var id: String = packet.target
			if seen.has(id) or not packet.action.get("heating") is Dictionary: return "invalid_thermal_contact"
			seen[id] = true
			if _open.has(id) and (not packet.action.heating.is_empty() or not endings.has(id)):
				return "unsettled_prior_material"
			if _closing.has(id):
				prior[id] = _closing[id].proof
				_closing.erase(id)
			elif packet.action.heating.is_empty() and not endings.has(id):
				return "unconfirmed_thermal_end"
			for source in packet.action.heating:
				var head: Dictionary = live.get(source,{})
				if head.is_empty(): return "missing_thermal_field"
				var field: Dictionary = profiles[head.row.profile].field
				var line: Dictionary = packet.action.heating[source]
				if head.effect!=line.get("effect") or not field.has("heat") or field.heat*head.row.intensity!=line.get("rate"):
					return "different_thermal_flux"
		if prior!=part.record.get("prior_heat"): return "missing_thermal_cut"
		accept(part.contacts,event.at)
	for id in endings:
		_open.erase(id)
		_closing[id] = endings[id]
	return ""

func close() -> void:
	_open.clear()
	_closing.clear()
