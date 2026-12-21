extends RefCounted
## An empty history can only be introduced before anyone has perceived
## anything. Never synthesize an individual's memories from a replay.
static func upgrade(saved: Dictionary, version: int) -> Dictionary:
	var owners: Dictionary = saved.get("owners",{})
	if owners.has("B3") or not owners.get("B2",{}).get("books",{}).is_empty():
		return {}
	if not owners.get("B1",{}).get("journal",{}).get("streams",{}).is_empty():
		return {}
	if not saved.get("content",{}).get("modules",{}).get("C2",{}).get("sensory",{}).is_empty():
		return {}
	for key in saved.get("agenda",{}).get("generation",{}):
		if key.begins_with("[\"B3\",") or key.begins_with("[\"E3.reading\","):
			return {}
	var result := saved.duplicate(true)
	result.versions.B3 = version
	result.owners.B3 = {"empty_history":true}
	return result

static func consistent(state: Dictionary, inputs: Dictionary, cut: Dictionary, jobs: Dictionary) -> bool:
	var people: Dictionary = state.people
	if state.point != [cut.seq,cut.at] or people.size()!=inputs.B2.active.size(): return false
	for actor in inputs.B2.active:
		if people.get(actor,{}).get("active") != inputs.B2.active[actor]: return false
	var upstream: Dictionary = inputs.B2.streams.duplicate()
	upstream.merge(inputs.B1.streams)
	var adopted: Dictionary = state.sources.cursors
	var pending: Dictionary = state.sources.pending
	for key in upstream:
		if upstream[key].used and not adopted.has(key): return false
	for key in adopted:
		if not upstream.has(key): return false
		if upstream[key].cursor!=adopted[key] and pending.get(key,{}).get("next")!=upstream[key].cursor: return false
	for row in inputs.E3.reading:
		var task: Dictionary = people.get(row.actor,{}).get("reading",{}).get(row.id,{})
		if task.get("term")!=row.term or task.get("provider")!="E3": return false
	var alarm: String = state.schedule.alarm
	if alarm == "": return jobs.is_empty()
	return jobs.size()==1 and jobs.has(alarm) and jobs[alarm].data.get("deadline",false)
