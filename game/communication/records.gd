extends RefCounted
## Sealed originals and the copies that actually arrived. A readable copy has
## its own audience, gaps, retention and rights. Revocation never edits history.
const Vault = preload("../runtime/vault.gd")
var originals := {}
var docs := {}
var refs := {}
var seen := {}
var attempts := {}
var delivered := {}
var notices := {}
var reads := {}

static func target_key(target: Dictionary) -> String:
	return JSON.stringify([target.kind,target.id])

static func individual(actor: String, term: int) -> String:
	return JSON.stringify([actor,term])

static func units(request: Dictionary) -> Array:
	var out := []
	for part in request.get("parts", []):
		if not part is String or part.is_empty():
			return []
		out.append({"type":"body","text":part})
	for file in request.get("attachments", []):
		if not file is Dictionary or not file.get("text") is String or not file.has("version") or not file.get("audience",[]) is Array or not file.get("until",0) is int:
			return []
		out.append({"type":"attachment","text":file.text,"version":file.version,
			"audience":file.get("audience",[]).duplicate(),"until":file.get("until",9223372036854775807)})
	return out

func create(actor: String, term: int, role: String, data: Dictionary, rule: Dictionary, at: int, audience: Array) -> Dictionary:
	var letter := {"id":Vault.identity(),"actor":actor,"term":term,"role":role,"kind":data.kind,
		"target":data.target,"audience":audience.duplicate(),"channel":data.channel,"version":data.version,
		"sent_at":at,"until":mini(at+rule.ttl,data.get("until",at+rule.ttl)),"retain":at+rule.retain,
		"rights":data.get("rights",["read"]),"units":units(data),"emitted":{},"attempts":[],
		"origin":actor,"observed":data.get("observed"),"persistent":data.kind == "bulletin"}
	for field in ["assessment","order","constraints","mark","basis","relation","previous","source","provenance","original","precision","sample","ack","grouping","advance","revision","processor"]:
		if data.has(field):
			letter[field] = data[field]
	originals[letter.id] = letter
	return letter

func attempt(letter: Dictionary, at: int) -> Dictionary:
	var row := {"id":Vault.identity(),"original":letter.id,"at":at,"stopped":false,"routes":{}}
	attempts[row.id] = row
	letter.attempts.append(row.id)
	return row

func accept(letter: Dictionary, actor: String, term: int, channel: String, unit: int, at: int, recorded: bool) -> Dictionary:
	var shared: bool = letter.target.kind == "post" or letter.persistent
	var key := JSON.stringify([letter.id,target_key(letter.target) if shared else actor])
	var item: Dictionary = letter.units[unit]
	if item.get("until",letter.retain) <= at or (not item.get("audience",[]).is_empty() and actor not in item.audience):
		return {}
	if not delivered.has(key):
		var doc := {"id":Vault.identity(),"original":letter.id,"channel":channel,"recipient":actor,
			"target":letter.target,"persistent":letter.persistent,"retain":letter.retain,
			"rights":letter.rights,"version":letter.version,"kind":letter.kind,"arrived":at,
			"author":letter.actor,"observed":letter.observed,"parts":{},"recorded":recorded,
			"count":letter.units.size(),"issuer_term":term}
		docs[doc.id] = doc
		delivered[key] = doc.id
	var doc: Dictionary = docs[delivered[key]]
	if doc.parts.has(unit):
		return {}
	doc.parts[unit] = {"value":item.duplicate(true),"arrived":at,"term":term}
	return doc

func derived(source: Dictionary, index: int, kind: String, text: String, at: int, retain: int) -> Dictionary:
	var row: Dictionary = source.duplicate(true)
	row.id = Vault.identity()
	row.kind = kind
	row.parent = source.id
	row.retain = mini(retain,source.retain)
	row.recorded = false
	row.arrived = at
	row.parts = {}
	var piece: Dictionary = source.parts[index].value
	row.parts[index] = {"value":{"type":kind,"text":text,"audience":piece.get("audience",[]),
		"until":mini(row.retain,piece.get("until",source.retain))},"arrived":at}
	docs[row.id] = row
	return row

func visible(doc: Dictionary, actor: String, part: int, now: int) -> bool:
	if not doc.parts.has(part):
		return false
	var piece: Dictionary = doc.parts[part].value
	return now < piece.get("until",doc.retain) and (piece.get("audience",[]).is_empty() or actor in piece.audience)

func expose(doc: Dictionary, actor: String, term: int) -> String:
	var personal: Dictionary = seen.get_or_add(individual(actor,term),{})
	if not personal.has(doc.id) or personal[doc.id].get("revoked",false):
		personal[doc.id] = {"handle":Vault.identity(),"read":{},"id":doc.id}
		refs[personal[doc.id].handle] = {"actor":actor,"term":term,"doc":doc.id}
	return personal[doc.id].handle

func resolve(handle: String, actor: String, term: int) -> Dictionary:
	var ref: Dictionary = refs.get(handle,{})
	if ref.get("actor") != actor or ref.term != term:
		return {}
	return docs.get(ref.doc,{})

func progress(doc: Dictionary, actor: String, term: int) -> Dictionary:
	return seen.get(individual(actor,term),{}).get(doc.id,{}).get("read",{})

func describe(doc: Dictionary, actor: String, term: int) -> Dictionary:
	var letter: Dictionary = originals[doc.original]
	var result := {"reference":expose(doc,actor,term),"author":doc.author,"kind":doc.kind,
		"arrived":doc.arrived,"version":doc.version,"observed":doc.observed,"retain":doc.retain}
	if letter.has("source"):
		result.source = letter.source
	if doc.has("parent"):
		result.derived = true
	if letter.has("relation"):
		var known: Dictionary = seen.get(individual(actor,term),{})
		for id in known:
			if docs[id].original == letter.relation and not known[id].get("revoked",false) and not known[id].read.is_empty():
				result.relates_to = known[id].handle
	return result

func portion(doc: Dictionary, actor: String, term: int, part: int, link: String, now: int) -> Dictionary:
	var result := describe(doc,actor,term)
	var read := progress(doc,actor,term)
	var message: Dictionary = originals[doc.original]
	result.sent_at = message.sent_at
	# Only the custodian and B3 see this correlation key. Never export it as evidence.
	result.family = message.get("original",message.id)
	if message.kind == "mark" and part == 0 and message.has("mark"):
		result.mark = message.mark
		result.precision = message.get("precision","reported")
	read[part] = now
	var piece: Dictionary = doc.parts[part].value
	result.merge({"part":part,"type":piece.type,"text":piece.text,"link":link,
		"read_at":now,"received":doc.parts[part].arrived})
	if piece.has("version"):
		result.attachment_version = piece.version
	var letter: Dictionary = originals[doc.original]
	var missing := []
	var body_read := true
	for n in doc.count:
		var unit: Dictionary = letter.units[n]
		if unit.type == "body":
			if not read.has(n):
				missing.append(n)
				body_read = false
		elif visible(doc,actor,n,now) and not read.has(n):
			missing.append(n)
	result.gaps = missing
	result.complete = missing.is_empty()
	if body_read and not doc.has("parent") and letter.role in ["D5","D3"]:
		for field in ["order","constraints","assessment"]:
			if letter.has(field):
				result[field] = letter[field]
	return result

func capture() -> Dictionary:
	return {"originals":originals,"docs":docs,"refs":refs,"seen":seen,"attempts":attempts,
		"delivered":delivered,"notices":notices,"reads":reads}

func restore(data: Dictionary) -> bool:
	for field in capture():
		if not data.get(field) is Dictionary:
			return false
		set(field,data[field])
	for doc in docs.values():
		if not originals.has(doc.original) or not doc.get("parts") is Dictionary or doc.count != originals[doc.original].units.size():
			return false
		for part in doc.parts:
			if not part is int or part < 0 or part >= doc.count:
				return false
	for ref in refs.values():
		if not docs.has(ref.doc):
			return false
	for attempt_row in attempts.values():
		if not attempt_row is Dictionary or not originals.get(attempt_row.get("original")) is Dictionary:
			return false
	return true
