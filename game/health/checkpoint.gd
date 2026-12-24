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
		var block: Dictionary = store.chunk.call(saved.battle,part.key)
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
	next.empty_evidence["C2.attendance"] = "H4"
	next.empty_evidence["E3.rescue"] = "H4"
	next.empty_evidence["E3.gravity"] = "H4"
	return next

static func same_boundary(medical: Dictionary, evidence: Callable, holds: Dictionary, expected: Callable) -> bool:
	var basis: Dictionary = evidence.call("boundary",{})
	if medical.version not in [4,5] or basis.is_empty() or basis.pending: return false
	var recorded := {}
	for record in medical.history:
		if not record is Dictionary or not medical.actors.has(record.get("subject")): return false
		recorded.get_or_add(record.subject,[]).append(record)
	for entry in medical.shares.values():
		if not entry is Dictionary or not entry.get("response") is Dictionary or not entry.get("source") is Dictionary: return false
		if not entry.response.get("confirmed") is Array or not entry.source.get("effect") is Array: return false
		var confirmed: Array = entry.response.confirmed
		var source: Array = entry.source.get("effect",[])
		if confirmed.size()!=2 or source.size()!=2: return false
		for value in confirmed+source:
			if not value is int or value<0: return false
		if confirmed[0]>basis.point.seq or source[0]>=confirmed[0]: return false
	for actor in medical.actors:
		var body: Dictionary = evidence.call("body",{"subject":actor,"identity":medical.actors[actor]})
		if body.is_empty(): return false
		if body.get("absent",false):
			if not expected.call(actor) or recorded.has(actor): return false
			continue
		if body.at>basis.point.at or recorded.get(actor,[])!=body.medical: return false
		if not body.medical.is_empty() and body.medical.back().body.revision!=body.revision: return false
		var delivered := {}
		for change in body.medical:
			for link in change.body.get("sources",[]):
				if not link is Dictionary or not link.has("share"): return false
				delivered[link.share] = {"link":link,"effect":change.effect}
		for part in body.pressure:
			var segment: Dictionary = body.pressure[part]
			if segment.since>basis.point.at: return false
			var owner := preload("../world/load_sources.gd").direct(part)
			if owner=="H5":
				var key: String = segment.get("source","")
				var original: Dictionary = delivered.get(key,{})
				var reply: Dictionary = medical.shares.get(key,{})
				if original.is_empty() or reply.get("source")!=original.link or reply.get("response",{}).get("confirmed")!=original.effect:
					return false
			if owner!="H2":
				if not segment.has("medium"): return false
				if segment.medium!="pressure":
					var raw: Dictionary = segment.get("unprotected",{})
					if raw.is_empty() or raw.size()!=segment.loads.size(): return false
					for zone in segment.loads:
						var load_value = segment.loads[zone]
						if not raw.has(zone) or not is_finite(raw[zone]) or not is_finite(load_value) or raw[zone]<load_value or load_value<0: return false
			holds.get_or_add(part,{})[actor] = segment
	return true
