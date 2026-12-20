extends RefCounted
## X2. An empty prior domain may acquire a new schema. No upgrade can infer
## anatomical history, contacts or consent from an old list of restrictions.
static func empty_upgrade(saved: Dictionary, store) -> Dictionary:
	if saved.get("owners",{}).get("H4")!={} or not saved.get("content",{}).get("entities",{}).get("C2",{}).is_empty():
		return {}
	if not saved.get("owners",{}).get("H2",{}).get("work",{}).get("held",{}).is_empty():
		return {}
	for job in saved.get("agenda",{}).get("jobs",{}).values():
		if job.owner=="H4":
			return {}
	for part in saved.get("world",{}).get("segments",[]):
		var block: Dictionary = store.chunk(saved.battle,part.key)
		if not block.get("records") is Array:
			return {}
		for event in block.records:
			for row in event.patch.values():
				if row.get("kind")=="person" or row.has("injuries") or row.has("body_limits"):
					return {}
			for letter in event.mail:
				if letter.recipient=="H4":
					return {}
	var next := saved.duplicate(true)
	next.versions.H4 = 3
	next.owners.H4 = {"version":3,"prior":{},"actors":{},"due":{},"shares":{},"history":[]}
	next.owners["C2.attendance"] = {"active":{},"actors":{},"prior":{}}
	next.owners["E3.rescue"] = {"version":1,"serial":0,"actions":{},"releases":{}}
	next.owners["E3.gravity"] = {}
	for owner in ["E3","H3","E5"]:
		next.owners[owner+".personnel"] = {}
	return next

static func same_boundary(saved: Dictionary, world) -> bool:
	var owners: Dictionary = saved.owners
	var medical: Dictionary = owners.get("H4",{})
	var work: Dictionary = owners.get("E3.rescue",{})
	if medical.get("version")!=3 or work.get("version")!=1 or not world.mail("H4").is_empty():
		return false
	var last := {}
	for record in medical.get("history",[]):
		if not world.owned_effect("H4",record.subject,record.effect) or record.body.at>world.now:
			return false
		last[record.subject] = record.body.revision
	for actor in medical.get("actors",{}):
		var row: Dictionary = world.row_at(actor,world.cursor())
		if row.is_empty():
			continue
		if row.get("identity")!=medical.actors[actor] or not row.has("injuries"):
			return false
		if last.has(actor) and last[actor]!=row.injuries.revision:
			return false
		for part in row.injuries.pressure:
			var holds: Dictionary = owners.H2.work.held.get(part,{}).get(actor,{})
			if holds.get("since")!=row.injuries.pressure[part].since:
				return false
	for entry in medical.get("shares",{}).values():
		if not entry.response.get("confirmed") is Array or not entry.source.get("effect") is Array:
			return false
		if entry.response.confirmed[0]>world.cursor().seq or entry.source.effect[0]>=entry.response.confirmed[0]:
			return false
	for job in saved.agenda.jobs.values():
		if job.owner=="E3.rescue" and work.get("actions",{}).get(job.data.id,{}).get("ticket")!=job.id:
			return false
		if job.owner=="E3.gravity" and owners.get("E3.gravity",{}).get(job.data.actor)!=job.id:
			return false
	return true
