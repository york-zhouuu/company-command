extends RefCounted
## Immutable presentation and replay projections. A consumer can only
## resolve a publication and target already covered by its signed grant.
static func project(log, at: int, seq: int, ids: Array, exact: bool, playback: bool) -> Dictionary:
	var event: Dictionary = log.record(seq)
	if event.is_empty() or event.at>at:
		return {"status":"missing_history"}
	var result = {"status":"ok","at":event.at,"seq":seq,"parts":{},"occurrences":[]}
	for id in ids:
		var row: Dictionary = log.row(id,seq)
		if not row.get("present",false) or not row.has("structure"):
			continue
		var item = {"version":row.geometry.version}
		if exact:
			item.placement = row.placement.duplicate(true)
			item.shape = row.geometry.duplicate(true)
			if event.paths.has(id):
				item.path = event.paths[id].duplicate(true)
		if playback:
			for field in ["structure","parent_source","support","passage"]:
				if row.has(field):
					item[field] = preload("contract.gd").copy(row[field])
		result.parts[id] = item
	for effect in event.effects.values():
		for part in effect.intent:
			if not part.get("record",{}).has("reactions"):
				continue
			for change in part.record.reactions:
				if ids.has(change.part):
					var detail = {"kind":change.kind,"from":change.from,"to":change.to}
					if exact:
						detail.point = change.point
						detail.part = change.part
					result.occurrences.append(detail)
			if playback:
				result.get_or_add("effects",[]).append({"effect":effect.ref.duplicate(),
					"causes":effect.get("causes",[]).duplicate(true),"record":part.record.duplicate(true)})
	return result
