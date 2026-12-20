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

static func consistent(saved: Dictionary) -> bool:
	var state: Dictionary = saved.owners.get("B3",{})
	if state == {"empty_history":true}:
		return true
	var people: Dictionary = state.get("people",{})
	var observed: Dictionary = saved.owners.get("B2",{}).get("books",{})
	var streams: Dictionary = saved.owners.get("B1",{}).get("journal",{}).get("streams",{})
	var progress: Dictionary = state.get("sources",{}).get("cursors",{})
	var pending: Dictionary = state.get("sources",{}).get("pending",{})
	if state.get("point") != [saved.point[1],saved.point[0]] or observed.size() != people.size():
		return false
	var upstream := {}
	for actor in observed:
		if not people.has(actor) or observed[actor].get("active") != people[actor].get("active"):
			return false
		var stream: Dictionary = observed[actor].get("B3",{})
		var id := JSON.stringify([actor,0,"B2"])
		if stream.get("offset",0) > 0 and not progress.has(id):
			return false
		upstream[id] = stream.get("cursor")
	for key in streams:
		var fields = JSON.parse_string(key)
		if not fields is Array or fields.size() != 4 or fields[2] != "B3":
			continue
		var id := JSON.stringify([fields[0],int(fields[1]),fields[3]])
		if streams[key].get("last","") != "" and not progress.has(id):
			return false
		upstream[id] = streams[key].get("cursor")
	for key in progress:
		if not upstream.has(key) or upstream[key] != progress[key] and pending.get(key,{}).get("next") != upstream[key]:
			return false
	var physical: Dictionary = state.get("physical",{}).get("work",{})
	var tracked := {}
	for row in physical.values():
		var task: Dictionary = people.get(row.actor,{}).get("reading",{}).get(row.id,{})
		if task.get("term") != row.term or task.get("provider") != "E3":
			return false
		if row.stage == "operating":
			tracked[row.active] = row.id
	var alarm: String = state.get("schedule",{}).get("alarm","")
	for job in saved.agenda.jobs.values():
		if job.owner == "B3":
			if alarm != job.id or not job.data.get("deadline",false):
				return false
			alarm = ""
		if job.owner == "E3.reading":
			if not tracked.has(job.id) or tracked[job.id] != job.data.get("operation"):
				return false
			tracked.erase(job.id)
	return tracked.is_empty() and alarm.is_empty()
