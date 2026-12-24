extends RefCounted
## C2. One organizational event per source and category. The roster
## carries references only. Publication is derived for one reader at a time.
static func collect(proof: Dictionary, members: Dictionary, start: int) -> Dictionary:
	var records := {}
	for id in proof.persons:
		var row: Dictionary = proof.persons[id]
		for fact in row.get("contributions",[]):
			var key := JSON.stringify([fact.source,fact.category])
			var shared: Dictionary = fact.duplicate(true)
			var role := {}
			for field in ["role","us","interruption"]:
				if shared.has(field): role[field] = shared[field]
				shared.erase(field)
			shared.id = key
			shared.revision = fact.get("revision",1)
			shared.since_us = start+fact.at
			var event: Dictionary = records.get_or_add(key,{"fact":shared,"members":{}})
			if event.fact!=shared: return {"error":"conflicting_service_origin"}
			var profile: Dictionary = members[id].profile
			role.unit = preload("career.gd").affiliation(profile.unit,profile.get("career",[]),shared.since_us).serving
			if event.members.get(id,role)!=role: return {"error":"conflicting_service_role"}
			event.members[id] = role
	return {"records":records,"unattributed":proof.get("unattributed",[]).duplicate(true),
		"amendments":proof.get("amendments",[]).duplicate(true)}

static func refs(events: Dictionary, person: String) -> Array:
	var result := []
	for key in events.records:
		if events.records[key].members.has(person): result.append(key)
	return result

static func entries(ledger: Dictionary, row: Dictionary, person: String) -> Array:
	if not row.has("batch"): return row.get("contributions",[]).duplicate(true)
	var group: Dictionary = ledger.get(row.batch,{})
	var result := []
	for key in row.links:
		var item: Dictionary = group.records[key]
		var fact: Dictionary = item.fact.duplicate(true)
		fact.merge(item.members[person])
		for change in group.amendments:
			if {"source":fact.source,"revision":fact.revision} in change.previous:
				fact.revised = true
		result.append(fact)
	return result

static func citations(ledger: Dictionary, member: Dictionary, id: String) -> Array:
	var result := []
	for row in member.history:
		if row.outcome=="missing" and member.status=="missing": continue
		for fact in entries(ledger,row,id):
			if not fact.has("id"): continue
			result.append({"id":fact.id,"source":fact.source,"revision":fact.revision,"since":fact.since_us,
				"disclosure":"unit","revised":fact.get("revised",false),"op":"contribution","author":""})
	return result
