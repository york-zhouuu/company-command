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
		lines.append(str(labels.get(feature.kind,feature.kind)) + " " + str(feature.value.label if feature.kind=="control" and feature.value is Dictionary else feature.value))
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
	for field in ["appointment","judgement","action_trace","signal_cue","control_samples"]:
		if not row.raw.has(field): continue
		if (kind=="B2" and field in ["action_trace","signal_cue","control_samples"]) or (kind=="B1" and field=="judgement") or (kind=="C2" and field=="appointment"):
			row[field] = row.raw[field].duplicate(true)
		row.raw.erase(field)
		data = data.duplicate()
		data.erase(field)
	if kind=="B1" and data.get("temporary",false) and data.get("derived",false):
		# The impression belongs to this person. The ephemeral display is
		# not a second archival copy of a document.
		row.raw.erase("text")
		data = data.duplicate()
		data.erase("text")
	book.rows[id] = row
	book.events.append({"id":id,"at":now,"input":data.duplicate(true),"kind":kind,"episode":episode})
	change(book,touched,"formed",now)
	return id

# A judgement is independent of the medium it evaluated.
static func _inherits_restriction(row: Dictionary) -> bool:
	return row.kind!="interpretation" and row.raw.get("experience_kind")!="interpretation"

static func revoke(book: Dictionary, key: String, at: int) -> void:
	if key.is_empty() or book.revoked.has(key):
		return
	book.revoked[key] = at
	book.known.erase(key)
	for permit in book.permits.keys():
		if permit == key or book.permits[permit].reference == key:
			book.revoked[permit] = at
			book.permits.erase(permit)
	_restrict(book,at,key,{})

static func _restrict(book: Dictionary, at: int, key: String, expired: Dictionary) -> void:
	var affected := {}
	var changed := []
	for row in book.rows.values():
		var whole: bool = key!="" and (row.raw.get("reference")==key or book.revoked.has(row.raw.get("permit")))
		if whole or expired.has(row.id) or row.causes.any(func(id): return id in affected):
			# Invalidate dependent packets even when the person's judgement survives.
			changed.append(row.id)
			if _inherits_restriction(row):
				row.restricted = true
				affected[row.id] = true
	for note in book.notes.values():
		if book.revoked.has(note.get("permit")) or note.basis.any(func(id): return id in affected):
			note.closed = true
	for item in book.marks.values():
		if key!="" and item.reference == key:
			item.closed = true
	change(book,changed,"withdrawn",at)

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
	var expired := {}
	for row in book.rows.values():
		if not row.restricted and row.raw.has("part_until"):
			var until: int = row.raw.part_until
			if until<=now: expired[row.id] = true
			elif next<0 or until<next: next = until
		if not row.stale:
			if row.stale_at <= now:
				row.stale = true
				touched.append(row.id)
			elif next < 0 or row.stale_at < next:
				next = row.stale_at
		for facet in row.due:
			if row.lost.has(facet):
				continue
			var edge: int = maxi(row.due[facet],book.focus.get(row.id,{}).get("until",row.due[facet]))
			if edge <= now:
				row.lost[facet] = edge
				if row.id not in touched:
					touched.append(row.id)
			elif next < 0 or edge < next:
				next = edge
	if not expired.is_empty(): _restrict(book,now,"",expired)
	if not touched.is_empty():
		change(book,touched,"aged",now)
	return next

const QUALIFIERS := ["limits","resolution","sense","reason","change","stance","derived",
	"gaps","source_gaps","complete","coverage","document_kind","experience_kind"]

static func _qualifiers(raw: Dictionary) -> Dictionary:
	var result := {}
	var source: Dictionary = raw.get("recollection",raw)
	for field in QUALIFIERS:
		if source.has(field): result[field] = source[field]
	if raw.has("part") and raw.has("kind"): result.document_kind = raw.kind
	return result

static func _space(raw: Dictionary) -> Dictionary:
	raw = raw.get("recollection",raw)
	var impression := {"location":raw.get("location",{}).duplicate(true)}
	if raw.has("mark"):
		impression.mark = raw.mark
		impression.precision = raw.get("precision","reported")
	impression.features = raw.get("features",[]).filter(func(f): return f.kind in ["anchor","connection","area","clear_sightlines","travel","control","opening","sensation"])
	return impression

# Prior impressions remain personal history. A route from a different
# battle cannot resolve to this battle's similarly named handoff.
static func _historical_space(raw: Dictionary) -> Dictionary:
	var space := _space(raw)
	space.features = space.features.filter(func(f):
		var value = f.value
		if not value is Dictionary: return true
		var ids = preload("../resources/extraction_catalog.gd")
		if value.has("exit_zone") or ids.reserved(value.get("id")): return false
		if ids.reserved(value.get("from")) or ids.reserved(value.get("to")): return false
		return not value.get("anchors",[]).any(ids.reserved) if f.kind=="area" else true)
	return space

static func received(work: Dictionary, row: Dictionary) -> bool:
	if not work.get("incoming",false) or row.get("created",0)<=work.start: return true
	if row.kind not in ["B1","B2","C2","notice","D1","feeling"]: return true
	return work.received.has(row.id)

static func retrieve(book: Dictionary, id: String, at: int, effort: int, p: Dictionary, work := {}) -> Dictionary:
	if not received(work,book.rows[id]): return {}
	return _recallable(book.rows[id],book,at,effort,p,work)

static func _recallable(row: Dictionary, book: Dictionary, at: int, effort: int, p: Dictionary, work := {}) -> Dictionary:
	var id: String = row.id
	var value := {"id":id,"revision":row.revision,"kind":row.kind,"at":row.at,"stale":row.stale,
		"traces":{},"uncertain":[],"basis":[]}
	var missing := {}
	for field in row.due:
		if maxi(row.due[field],book.get("focus",{}).get(id,{}).get("until",row.due[field])) + effort*p.boost <= at:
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
	if row.kind=="prior": value.uncertain.append_array(raw.get("uncertain",[]))
	if row.kind == "recall":
		value.uncertain.append_array(raw.recollection.uncertain)
	value.merge(_qualifiers(raw))
	if raw.has("processing") and row.kind!="prior" and not row.restricted: value.processing = raw.processing
	if not missing.has("time"):
		value.observed = row.observed
		value.received = row.received
		value.sent_at = raw.get("sent_at")
		value.read_at = row.read_at
	if not missing.has("source"):
		value.source = row.source
	else:
		for field in ["document_kind","experience_kind"]: value.erase(field)
	if _personal_space(row) and not missing.has("space") and not missing.has("place"):
		value.merge(_space(raw))
	for field in ["place","subject","method","negative","condition"]:
		if row.traces.has(field) and missing.has(field):
			value.uncertain.append(field)
	if row.text!="" and not row.restricted and not missing.has("text") and value.uncertain.is_empty():
		value.text = row.text
		if row.kind == "D1":
			value.order = raw.order
			value.version = raw.version
	else:
		if "wording" not in value.uncertain: value.uncertain.append("wording")
	if effort > 0 and not book.is_empty() and not row.restricted and not row.similar.is_empty():
		for field in ["source","place","subject"]:
			if not missing.has(field) or field != "source" and not row.traces.has(field):
				continue
			for other_id in row.similar:
				var other: Dictionary = book.rows[other_id]
				if not received(work,other) or other.restricted or other.due[field] <= at or other.at <= row.at:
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
		for field in ["part","attachment_version","type","channel"]:
			if raw.has(field): value[field] = raw[field]
	if row.kind in ["interpretation","recall","note","prior"]:
		value.subjective = true
		value.confidence = raw.get("confidence","unknown")
	if value.has("gaps") and (value.get("source","")!="" or value.get("read_at")!=null):
		value.read_impression = true
	elif not value.has("text") and value.traces.is_empty() and value.get("location",{}).is_empty() and not value.has("reference") and not value.has("mark") and value.get("features",[]).is_empty():
		return {}
	value.conflicts = row.conflicts.duplicate()
	return value

static func _personal_space(row: Dictionary) -> bool:
	return not row.restricted or (row.raw.has("gaps") and not row.raw.has("permit") and not row.raw.get("temporary",false))

# Search only material that could be recalled at this effort.
static func matches_cue(value: Dictionary, cue: String) -> bool:
	if cue.is_empty() or value.is_empty(): return false
	for tags in value.traces.values():
		for tag in tags:
			if cue.contains(tag): return true
	if value.get("read_impression",false):
		for field in ["source","document_kind"]:
			var label = value.get(field)
			if label is String and label!="" and cue.contains(label): return true
	var words: String = value.get("text","")
	return words!="" and (words.contains(cue) or cue.contains(words))

# S7 uses the same time limits as recall. Only a personal impression crosses
# battles. Never export the document, an access handle, or a pending action.
const DATES := ["at","observed","available","received","read_at","stale_at"]
const LINKS := ["causes","similar","conflicts"]
const PERSONAL := ["id","episode","family","source","text","restricted","traces","due","lost","stale"]

static func carry(book: Dictionary, catalog, cut: int) -> Dictionary:
	var p: Dictionary = catalog.profiles[book.profile]
	var rows := {}
	var families := {}
	var limited := {}
	for row in book.rows.values():
		var limited_part: bool = row.raw.has("part_until") and row.raw.part_until<row.raw.retain
		var blocked: bool = row.restricted or limited_part or row.raw.has("permit") or (row.raw.get("temporary",false) and row.raw.get("derived",false))
		if blocked or (_inherits_restriction(row) and row.causes.any(func(id): return limited.has(id))): limited[row.id] = true
		if not row.due.values().any(func(edge): return edge+p.reserve*p.boost>cut): continue
		var traces: Dictionary = row.traces.duplicate(true)
		if limited.has(row.id):
			for tags in traces.values(): tags.erase(row.text)
		var recall: Dictionary = row.raw.get("recollection",{})
		var impression := {"id":row.id,"episode":row.episode,"family":families.get_or_add(row.family,row.id),
			"source":row.source,"text":"" if limited.has(row.id) else row.text,"restricted":limited.has(row.id),
			"traces":traces,"due":row.due.duplicate(),"lost":row.lost.duplicate(),"stale":row.stale,
			"confidence":row.raw.get("confidence","unknown"),"uncertain":recall.get("uncertain",row.raw.get("uncertain",[])).duplicate()}
		impression.qualifiers = _qualifiers(row.raw)
		impression.qualifiers.get_or_add("experience_kind",row.kind)
		impression.space = _historical_space(row.raw) if not impression.restricted or (row.restricted and _personal_space(row)) else {}
		impression.sent_at = row.raw.get("sent_at")
		for field in DATES: impression[field] = row[field]
		rows[row.id] = impression
	for id in rows:
		for field in LINKS:
			rows[id][field] = book.rows[id][field].filter(func(other): return rows.has(other))
	return {"version":1,"rules":catalog.revision,"profile":book.profile,"person":book.person,"cut":cut,"rows":rows}

static func can_continue(previous: Dictionary, catalog) -> bool:
	var data: Dictionary = previous.data
	if data.get("version")!=1 or data.get("rules")!=catalog.revision or data.get("profile")!=previous.profile or not catalog.profiles.has(previous.profile): return false
	if not data.get("cut") is int or data.cut<0 or data.cut>previous.at or previous.at>previous.start or not data.get("rows") is Dictionary: return false
	for id in data.rows:
		var row = data.rows[id]
		if not Vault.valid_key(id) or not row is Dictionary or row.get("id")!=id or not Vault.valid_key(row.get("family")) or not Vault.valid_key(row.get("episode")): return false
		if not row.get("text") is String or not row.get("restricted") is bool or (row.restricted and row.text!=""): return false
		if not row.get("stale") is bool or not row.get("uncertain") is Array or not row.has_all(["confidence","source"]): return false
		if not row.get("qualifiers") is Dictionary or not row.get("space") is Dictionary or (row.restricted and not row.space.is_empty() and not row.qualifiers.has("gaps")): return false
		if row.get("sent_at")!=null and not row.sent_at is int: return false
		if not row.space.get("location",{}) is Dictionary or not row.space.get("features",[]) is Array: return false
		for feature in row.space.get("features",[]):
			if not feature is Dictionary or not feature.has_all(["kind","value"]): return false
		if not row.get("traces") is Dictionary or not row.get("due") is Dictionary or not row.get("lost") is Dictionary: return false
		for tags in row.traces.values():
			if not tags is Array or not tags.all(func(tag): return tag is String): return false
		if not row.due.has_all(catalog.profiles[previous.profile].retention.keys()): return false
		for edge in row.due.values()+row.lost.values():
			if not edge is int: return false
		for field in LINKS:
			if not row.get(field) is Array or not data.rows.has_all(row[field]): return false
		if not row.has_all(DATES) or not row.at is int or row.at>data.cut or not row.stale_at is int: return false
		for field in DATES:
			if row[field]!=null and not row[field] is int: return false
	return true

static func resume_history(book: Dictionary, previous: Dictionary, profile: Dictionary, now: int) -> void:
	var offset: int = previous.data.cut+(previous.start-previous.at)
	for original in previous.data.rows.values():
		var row := {}
		for field in PERSONAL+DATES+LINKS: row[field] = original[field]
		row.due = original.due.duplicate()
		row.lost = original.lost.duplicate()
		for field in DATES:
			if row[field]!=null: row[field] -= offset
		for progress in [row.due,row.lost]:
			for facet in progress: progress[facet] -= offset
		row.kind = "prior"
		row.term = book.term
		row.created = book.revision+1
		row.raw = _qualifiers(original.qualifiers)
		row.raw.confidence = original.confidence
		row.raw.uncertain = original.uncertain
		if not original.space.is_empty(): row.raw.merge(_historical_space(original.space))
		if original.get("sent_at")!=null: row.raw.sent_at = original.sent_at-offset
		# Arrival delay counts. Do not keep an expired facet through another
		# battle just because an unrelated date is still recoverable.
		row.revision = 0
		var last := _recallable(row,{},now,profile.reserve,profile)
		if last.is_empty(): continue
		if not last.has("text"): row.text = ""
		if not last.has("source"):
			row.source = ""
			row.raw.erase("document_kind")
			# Internal provenance governs restriction inheritance even after
			# the source can no longer be recalled. _recallable hides it.
		if not last.has("observed"):
			for field in ["observed","received","read_at"]: row[field] = null
			row.raw.erase("sent_at")
		if not last.has("location"):
			for field in ["location","mark","precision","features"]: row.raw.erase(field)
		row.raw.uncertain = last.uncertain
		row.traces = last.traces
		book.rows[row.id] = row
		for tags in row.traces.values():
			for token in tags: book.subjects.get_or_add(token,[]).append(row.id)
	for row in book.rows.values():
		for field in LINKS:
			row[field] = row[field].filter(func(id): return book.rows.has(id))
	if not book.rows.is_empty():
		change(book,book.rows.keys(),"continued",now)
		refresh(book,profile,now)
