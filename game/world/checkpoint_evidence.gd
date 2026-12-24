extends RefCounted
## E2 answers a single purpose from the original history. No mutable owner,
## saved copy of an answer or general event/row lookup crosses the boundary.

static func initial(world, declared: Dictionary) -> Dictionary:
	var first: Dictionary = world.entry(1)
	if not first.get("patch") is Dictionary: return {}
	var items := {}
	for id in first.patch:
		if not first.patch[id] is Dictionary or not first.patch[id].has("origin"): return {}
		var row: Dictionary = first.patch[id]
		if row.get("origin")!="E5": continue
		var values := {}
		for field in declared.get(id,{}):
			if not row.has(field): return {}
			values[field] = row[field]
		items[id] = values
	return {"items":items.duplicate(true)}

static func empty_history(world) -> bool:
	if not world.mail("B1").is_empty(): return false
	for seq in range(1,world.cursor().seq+1):
		var event: Dictionary = world.entry(seq)
		if not event.get("effects") is Dictionary or not event.get("mail") is Array: return false
		for group in event.effects.values():
			if not group is Dictionary or not group.get("owners") is Array or group.owners.has("B1"): return false
		for letter in event.mail:
			if not letter is Dictionary or not letter.get("recipient") is String or letter.recipient=="B1": return false
	return not world.missing()

static func claims(world) -> Dictionary:
	var pending := {}
	for letter in world.mail("B1"):
		if not letter.data.has("work") or not letter.has("effect"): return {}
		pending[letter.id] = {"work":letter.data.work,"effect":letter.effect,"subject":letter.subject}
	return {"point":world.cursor(),"pending":pending}

static func body(world, actor: String, identity) -> Dictionary:
	var row: Dictionary = world.row_at(actor,world.cursor())
	if world.missing(): return {}
	if row.is_empty(): return {"absent":true}
	if row.get("kind")!="person" or row.get("identity")!=identity or not row.has("injuries"): return {}
	# Only in-battle changes have H4 receipts. A deployment can already
	# carry injuries from another battle.
	var medical := []
	for seq in world.changes(actor,0,world.cursor().seq):
		var event: Dictionary = world.entry(seq)
		if not event.has("patch") or not event.has("effects"): return {}
		var patch: Dictionary = event.patch.get(actor,{})
		if not patch.has("injuries") or patch.has("kind"): continue
		var found := false
		for effect in event.effects.values():
			for part in effect.intent:
				if part.owner!="H4" or part.subject!=actor or not part.record.has("revision"): continue
				if found or part.record.at!=event.at or part.record.revision!=patch.injuries.revision: return {}
				medical.append({"subject":actor,"effect":effect.ref,"body":part.record})
				found = true
		if not found: return {}
	if world.missing(): return {}
	var state: Dictionary = row.injuries
	var segments := {}
	for key in state.pressure if row.present else []:
		var segment: Dictionary = state.pressure[key]
		var values := {"since":segment.since}
		for field in ["medium","loads","unprotected","source"]:
			if segment.has(field): values[field] = segment[field]
		segments[key] = values
	return {"medical":medical.duplicate(true),"at":state.at,"revision":state.revision,"pressure":segments.duplicate(true)}
