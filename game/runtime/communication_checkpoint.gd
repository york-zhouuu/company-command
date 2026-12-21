extends RefCounted
## X2 never synthesizes addressees, fragments or receipt positions.
static func upgrade(saved: Dictionary, version: int) -> Dictionary:
	if saved.get("owners",{}).get("B1") != {} or not saved.get("agenda") is Dictionary:
		return {}
	for id in saved.agenda.get("generation",{}):
		if id.begins_with("[\"B1\","):
			return {}
	var next := saved.duplicate(true)
	next.versions.B1 = version
	next.owners.B1 = {"empty_history":true}
	return next

static func consistent(saved: Dictionary, world) -> bool:
	var state: Dictionary = saved.owners.get("B1",{})
	if state == {"empty_history":true}:
		for seq in range(1,world.cursor().seq+1):
			var event: Dictionary = world.entry(seq)
			if event.is_empty():
				return false
			for group in event.get("effects",{}).values():
				if "B1" in group.owners:
					return false
			for letter in event.get("mail",[]):
				if letter.recipient == "B1":
					return false
		return world.mail("B1").is_empty()
	if not state.get("working") is Dictionary or not state.get("claims") is Dictionary:
		return false
	var jobs := {}
	for job in saved.agenda.get("jobs",{}).values():
		if job.owner == "B1":
			jobs[job.id] = job
	if state.get("alarm","") != "":
		if not jobs.has(state.alarm) or not jobs[state.alarm].data.get("alarm",false):
			return false
		jobs.erase(state.alarm)
	var claims: Dictionary = state.claims.duplicate()
	for letter in world.mail("B1"):
		if claims.get(letter.id) != letter.data.get("work"):
			return false
		claims.erase(letter.id)
	if not claims.is_empty():
		return false
	for id in state.working:
		var work: Dictionary = state.working[id]
		var key: String = "take/" + id if work.has("effect") else id
		if not jobs.has(key) or jobs[key].data.get("work") != id:
			return false
		if work.has("effect"):
			if state.claims.get(jobs[key].data.get("claim")) != id:
				return false
		elif work.action.due != jobs[key].due or work.action.start != jobs[key].start:
			return false
		jobs.erase(key)
	return jobs.is_empty()
