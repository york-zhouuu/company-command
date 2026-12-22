extends RefCounted
## Personal history is append-only. Retrieval and access are separate state.
const Vault = preload("../runtime/vault.gd")

static func create(actor: String, grant: Dictionary, profile: Dictionary, at: int) -> Dictionary:
	return {"actor":actor,"person":grant.person,"term":grant.term,"profile":grant.profile,
		"active":true,"awake":true,"revision":0,"rows":{},"contacts":{},"known":{},"revoked":{},
		"attention":{},"energy":profile.reserve,"recovered":at,"events":[],"changes":[],"focus":{},
		"requests":{},"jobs":{},"reading":{},"notes":{},"marks":{},"permits":{},"work":{},
		"packets":{},"receipts":[],"processing":{},"understood":{},"moods":{},"subjects":{}}

static func change(book: Dictionary, ids: Array, reason: String, at: int) -> void:
	book.revision += 1
	for id in ids:
		if book.rows.has(id):
			book.rows[id].revision = book.revision
	book.changes.append({"revision":book.revision,"ids":ids.duplicate(),"reason":reason,"at":at})

static func _text(data: Dictionary, profile: Dictionary) -> String:
	if data.has("text"):
		return data.text
	var lines := PackedStringArray()
	var labels: Dictionary = profile.get("labels",{})
	for feature in data.get("features",[]):
		lines.append(str(labels.get(feature.kind,feature.kind)) + " " + str(feature.value))
	if not lines.is_empty():
		return " · ".join(lines)
	if data.has("reason"):
		lines.append(data.kind)
		if data.reason != "":
			lines.append(data.reason)
		return " · ".join(lines)
	var name: String = data.get("label",data.get("sense",data.get("kind",data.get("change",""))))
	return str(labels.get(name,name))

static func _similar(a: Dictionary, b: Dictionary) -> bool:
	if a.episode == b.episode or a.family == b.family or a.kind == "feeling" or b.kind == "feeling":
		return false
	for field in ["place","subject","condition","method"]:
		for cue in a.traces.get(field,[]):
			if cue in b.traces.get(field,[]):
				return true
	return false

static func add(book: Dictionary, kind: String, data: Dictionary, now: int, catalog, bases: Array = []) -> String:
	var p: Dictionary = catalog.profiles[book.profile]
	var id := Vault.identity()
	var link: String = data.get("link","")
	var episode: String = book.contacts.get_or_add(link,id) if not link.is_empty() else id
	var text := _text(data,p)
	var reference: String = data.get("reference","")
	var family: String = data.get("family",reference if reference != "" else episode)
	var tags: Dictionary = catalog.facets(text)
	for feature in data.get("features",[]):
		if feature.kind in ["landmark","opening","edge"] and feature.value is String:
			var aliases: Array = tags.get_or_add("place",[])
			if not feature.value in aliases:
				aliases.append(feature.value)
	var row := {"id":id,"kind":kind,"episode":episode,"family":family,"source":data.get("author",data.get("source",kind)),
		"term":book.term,"at":now,"observed":data.get("observed",data.get("from",data.get("at"))),
		"available":data.get("available",now),"received":data.get("received",data.get("arrived")),
		"read_at":data.get("read_at"),"text":text,"traces":tags,"causes":bases.duplicate(),
		"raw":data.duplicate(true),"due":{},"lost":{},"similar":[],"conflicts":[],"revision":0,
		"stale":false,"stale_at":now+p.fresh,"restricted":false}
	for facet in p.retention:
		row.due[facet] = now + p.retention[facet]
	if data.has("until"):
		row.stale_at = mini(row.stale_at,data.until)
	if reference != "" and kind in ["B1","C2","notice"]:
		book.known[reference] = {"provider":"C2" if kind == "C2" else "B1","version":data.version,
			"term":book.term,"until":data.get("retain",data.get("until",9223372036854775807)),
			"channel":data.get("channel",""),"kind":data.get("kind",""),"last":id}
	var touched := [id]
	if reference != "":
		for existing in book.rows.values():
			if existing.raw.get("reference") == reference and existing.raw.get("version") == data.get("version"):
				touched.append(existing.id)
	if episode != id:
		touched.append(episode)
	for previous in book.attention:
		if previous in bases:
			touched.append_array(book.attention[previous].related)
	var nearby := {}
	for field in tags:
		for token in tags[field]:
			var peers: Array = book.subjects.get_or_add(token,[])
			for peer in peers:
				nearby[peer] = true
			peers.append(id)
	for peer in nearby:
		var other: Dictionary = book.rows[peer]
		if other.lost.has("source") and other.lost.has("text"):
			continue
		if not _similar(row,other):
			continue
		row.similar.append(peer)
		other.similar.append(id)
		for facet in ["source","place","subject","condition","text"]:
			if other.lost.has(facet) or book.focus.has(peer):
				continue
			other.due[facet] = maxi(other.at+p.protect,other.due[facet]-p.interference)
		touched.append(peer)
	for corrected in data.get("disputes",[]):
		if book.rows.has(corrected):
			row.conflicts.append(corrected)
	var replaces: String = data.get("relates_to","")
	if replaces != "":
		for prev in book.rows.values():
			if prev.raw.get("reference") == replaces:
				row.conflicts.append(prev.id)
	for prev in row.conflicts:
		book.rows[prev].conflicts.append(id)
		touched.append(prev)
	row.created = book.revision+1
	for field in ["appointment","judgement","action_trace","signal_cue"]:
		if not row.raw.has(field): continue
		if (kind=="B2" and field in ["action_trace","signal_cue"]) or (kind=="B1" and field=="judgement") or (kind=="C2" and field=="appointment"):
			row[field] = row.raw[field].duplicate(true)
		row.raw.erase(field)
		data = data.duplicate()
		data.erase(field)
	book.rows[id] = row
	book.events.append({"id":id,"at":now,"input":data.duplicate(true),"kind":kind,"episode":episode})
	change(book,touched,"formed",now)
	return id

static func revoke(book: Dictionary, key: String, at: int) -> void:
	if key.is_empty() or book.revoked.has(key):
		return
	book.revoked[key] = at
	book.known.erase(key)
	var affected := []
	for permit in book.permits.keys():
		if permit == key or book.permits[permit].reference == key:
			book.revoked[permit] = at
			book.permits.erase(permit)
	for row in book.rows.values():
		if row.raw.get("reference") == key or book.revoked.has(row.raw.get("permit")) or row.causes.any(func(id): return id in affected):
			row.restricted = true
			affected.append(row.id)
	for note in book.notes.values():
		if book.revoked.has(note.get("permit")) or note.basis.any(func(id): return id in affected):
			note.closed = true
	for item in book.marks.values():
		if item.reference == key:
			item.closed = true
	change(book,affected,"withdrawn",at)

static func refresh(book: Dictionary, p: Dictionary, now: int) -> int:
	var next := -1
	var touched := []
	var steps := floori(float(now-book.recovered)/p.recover)
	if steps > 0:
		book.energy = mini(p.reserve,book.energy+steps)
		book.recovered += steps*p.recover
	for ref in book.known.keys():
		var until: int = book.known[ref].until
		if until <= now:
			revoke(book,ref,now)
		elif next < 0 or until < next:
			next = until
	for key in book.permits.keys():
		var until: int = book.permits[key].until
		if until <= now:
			revoke(book,key,now)
		elif next < 0 or until < next:
			next = until
	for id in book.focus.keys():
		var focus: Dictionary = book.focus[id]
		if focus.until <= now:
			book.focus.erase(id)
			touched.append(id)
		elif next < 0 or focus.until < next:
			next = focus.until
	for row in book.rows.values():
		if not row.stale:
			if row.stale_at <= now:
				row.stale = true
				touched.append(row.id)
			elif next < 0 or row.stale_at < next:
				next = row.stale_at
		for facet in row.due:
			if row.lost.has(facet):
				continue
			var edge: int = maxi(row.due[facet],book.focus.get(row.id,{}).get("until",0))
			if edge <= now:
				row.lost[facet] = edge
				if row.id not in touched:
					touched.append(row.id)
			elif next < 0 or edge < next:
				next = edge
	if not touched.is_empty():
		change(book,touched,"aged",now)
	return next

static func retrieve(book: Dictionary, id: String, at: int, effort: int, p: Dictionary) -> Dictionary:
	var row: Dictionary = book.rows[id]
	var value := {"id":id,"revision":row.revision,"kind":row.kind,"at":row.at,"stale":row.stale,
		"traces":{},"uncertain":[],"basis":[]}
	var missing := {}
	for field in row.due:
		if maxi(row.due[field],book.focus.get(id,{}).get("until",0)) + effort*p.boost <= at:
			missing[field] = true
	for facet in row.traces:
		if not missing.has(facet):
			value.traces[facet] = row.traces[facet].duplicate()
	var raw: Dictionary = row.raw
	if row.restricted:
		for facet in value.traces.keys():
			value.traces[facet].erase(row.text)
			if value.traces[facet].is_empty():
				value.traces.erase(facet)
	if row.kind == "recall":
		value.uncertain.append_array(raw.recollection.uncertain)
		if not missing.has("place") and not missing.has("space") and not row.restricted:
			value.location = raw.recollection.get("location",{}).duplicate(true)
	for field in ["limits","resolution","sense","reason","change","stance","derived","processing"]:
		if raw.has(field):
			value[field] = raw[field]
	if not missing.has("time"):
		value.observed = row.observed
		value.received = row.received
		value.sent_at = raw.get("sent_at")
		value.read_at = row.read_at
	if not missing.has("source"):
		value.source = row.source
	if not row.restricted and not missing.has("space") and not missing.has("place"):
		value.location = raw.get("location",value.get("location",{})).duplicate(true)
		if raw.has("mark"):
			value.mark = raw.mark
			value.precision = raw.get("precision","reported")
		value.features = raw.get("features",[]).filter(func(f): return f.kind in ["anchor","connection","area","clear_sightlines","travel"])
	for field in ["place","subject","method","negative","condition"]:
		if row.traces.has(field) and missing.has(field):
			value.uncertain.append(field)
	if not row.restricted and not missing.has("text") and value.uncertain.is_empty():
		value.text = row.text
		if row.kind == "D1":
			value.order = raw.order
			value.version = raw.version
	else:
		value.uncertain.append("wording")
	if effort > 0 and not row.restricted and not row.similar.is_empty():
		for field in ["source","place","subject"]:
			if not missing.has(field) or field != "source" and not row.traces.has(field):
				continue
			for other_id in row.similar:
				var other: Dictionary = book.rows[other_id]
				if other.restricted or other.due[field] <= at or other.at <= row.at:
					continue
				if field == "source" and other.source != row.source:
					value.source = other.source
				elif field != "source" and other.traces.has(field) and other.traces[field] != row.traces[field]:
					value.traces[field] = other.traces[field].duplicate()
				else:
					continue
				value.basis.append({"facet":field,"from":other_id})
				value.uncertain.append(field)
				break
	if raw.has("reference") and book.known.has(raw.reference) and not row.restricted and not raw.get("temporary",false):
		value.reference = raw.reference
		value.version = raw.version
		for field in ["part","attachment_version","gaps","source_gaps","complete","type","kind","channel"]:
			if raw.has(field):
				value["document_kind" if field == "kind" else field] = raw[field]
	if row.kind in ["interpretation","recall","note","prior"]:
		value.subjective = true
		value.confidence = raw.get("confidence","unknown")
	if not value.has("text") and value.traces.is_empty() and value.get("location",{}).is_empty() and not value.has("reference") and value.get("features",[]).is_empty():
		return {}
	value.conflicts = row.conflicts.duplicate()
	return value
