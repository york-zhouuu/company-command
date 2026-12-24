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
	for field in ["sentence_version","assessment","order","constraints","mark","basis","relation","previous","source","provenance","original","precision","sample","ack","grouping","revision","processor"]:
		if data.has(field):
			letter[field] = data[field]
	if data.has("judgement") and data.kind in ["report","request"] and not data.has("original"):
		var j := {}
		for key in ["part","action","step","version","risk"]:
			if data.judgement.has(key): j[key] = data.judgement[key]
		if j.size()==5 and j.part is int and j.part>=0 and j.part<data.parts.size() and j.action is String and j.step is int and j.version is int and (j.risk is int or j.risk is float) and is_finite(j.risk) and j.risk>=0:
			j.actor = actor
			j.term = term
			j.until = letter.until
			letter.judgement = j
	originals[letter.id] = letter
	return letter

func attempt(letter: Dictionary, at: int) -> Dictionary:
	var row := {"id":Vault.identity(),"original":letter.id,"at":at,"stopped":false,"routes":{}}
	attempts[row.id] = row
	letter.attempts.append(row.id)
	return row

static func _address(letter: Dictionary, actor: String) -> String:
	var shared: bool = letter.target.kind == "post" or letter.persistent
	return JSON.stringify([letter.id,target_key(letter.target) if shared else actor])

func accept(letter: Dictionary, actor: String, term: int, task: Dictionary, at: int) -> Dictionary:
	var unit: int = task.part
	var key := _address(letter,actor)
	var item: Dictionary = letter.units[unit]
	if at >= letter.retain or at >= item.get("until",letter.retain) or (not item.get("audience",[]).is_empty() and actor not in item.audience):
		return {}
	if not delivered.has(key):
		var doc := {"id":Vault.identity(),"original":letter.id,"recipient":actor,
			"target":letter.target,"persistent":letter.persistent,"retain":letter.retain,
			"rights":letter.rights,"version":letter.version,"kind":letter.kind,"arrived":at,
			"author":letter.actor,"observed":letter.observed,"parts":{},
			"count":letter.units.size()}
		docs[doc.id] = doc
		delivered[key] = doc.id
	var doc: Dictionary = docs[delivered[key]]
	if doc.parts.has(unit):
		return doc
	doc.parts[unit] = {"value":item.duplicate(true),"arrived":at,"term":term,
		"recipient":actor,"attempt":task.attempt,"channel":task.channel}
	return doc

func derived(source: Dictionary, index: int, kind: String, text: String, at: int, retain: int) -> Dictionary:
	var row: Dictionary = source.duplicate(true)
	row.id = Vault.identity()
	row.kind = kind
	row.parent = source.id
	row.retain = mini(retain,source.retain)
	row.arrived = at
	row.parts = {}
	row.origin_part = index
	row.count = 1
	var piece: Dictionary = source.parts[index].value
	row.parts[0] = {"attempt":source.parts[index].attempt,"channel":source.parts[index].channel,"value":{"type":kind,"text":text,"audience":piece.get("audience",[]),
		"until":mini(row.retain,piece.get("until",source.retain))},"arrived":at}
	docs[row.id] = row
	return row

static func expiry(doc: Dictionary, part: int) -> int:
	return mini(doc.retain,doc.parts[part].value.get("until",doc.retain))

static func visible(doc: Dictionary, actor: String, part: int, now: int) -> bool:
	if not doc.parts.has(part):
		return false
	var piece: Dictionary = doc.parts[part].value
	return now < expiry(doc,part) and (piece.get("audience",[]).is_empty() or actor in piece.audience)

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
	if doc.has("parent"):
		result.derived = true
		return result
	if letter.has("source"):
		result.source = letter.source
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
	result.channel = doc.parts[part].channel
	if not doc.has("parent") and message.get("judgement",{}).get("part")==part and doc.parts[part].value==message.units[part]:
		result.judgement = message.judgement.duplicate(true)
	# Only the custodian and B3 see this correlation key. Never export it as evidence.
	result.family = message.get("original",message.id)
	if not doc.has("parent") and message.kind == "mark" and part == 0 and message.has("mark"):
		result.mark = message.mark
		result.precision = message.get("precision","reported")
	read[part] = now
	var piece: Dictionary = doc.parts[part].value
	result.merge({"part":part,"type":piece.type,"text":piece.text,"link":link,
		"read_at":now,"received":doc.parts[part].arrived})
	if piece.has("version"):
		result.attachment_version = piece.version
	if doc.has("parent"):
		result.gaps = doc.gaps.duplicate()
		result.complete = false
		result.coverage = "unknown"
		return result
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
		"notices":notices,"reads":reads}

func restore(data: Dictionary) -> bool:
	for field in capture():
		if not data.get(field) is Dictionary:
			return false
		set(field,data[field])
	delivered.clear()
	for id in docs:
		var doc = docs[id]
		if not doc is Dictionary or doc.get("id") != id or not originals.get(doc.get("original")) is Dictionary or not doc.get("parts") is Dictionary:
			return false
		var letter: Dictionary = originals[doc.original]
		if letter.get("id") != doc.original or not letter.get("units") is Array or doc.get("count") != (1 if doc.has("parent") else letter.units.size()) or not letter.get("attempts") is Array:
			return false
		if doc.parts.is_empty() or not doc.get("recipient") is String or doc.get("target") != letter.get("target") or not letter.get("target") is Dictionary:
			return false
		if doc.get("version") != letter.get("version") or doc.get("rights") != letter.get("rights") or doc.get("persistent") != letter.get("persistent"):
			return false
		if not doc.has("parent"):
			if doc.get("retain") != letter.get("retain") or doc.get("kind") != letter.get("kind"):
				return false
			var address := _address(letter,doc.recipient)
			if delivered.has(address):
				return false
			delivered[address] = id
		for part in doc.parts:
			if not part is int or part < 0 or part >= doc.count or not doc.parts[part] is Dictionary:
				return false
			var piece: Dictionary = doc.parts[part]
			if not piece.get("channel") is String or not piece.get("value") is Dictionary or not piece.value.get("text") is String:
				return false
			if not doc.has("parent") and piece.value != letter.units[part]:
				return false
			if doc.has("parent"):
				var parent = docs.get(doc.parent)
				if not parent is Dictionary or doc.parent == id or parent.get("original") != doc.original or not parent.get("parts") is Dictionary:
					return false
				var source = parent.parts.get(doc.get("origin_part"))
				if not source is Dictionary or source.get("channel") != piece.channel or source.get("attempt") != piece.get("attempt"):
					return false
			# A document-wide attempt only proves the unit when unambiguous.
			if not piece.has("attempt") and letter.attempts.size() == 1 and doc.get("attempt") == letter.attempts.front():
				piece.attempt = doc.attempt
			if not piece.get("attempt") is String or piece.attempt not in letter.attempts or not attempts.get(piece.attempt) is Dictionary or attempts[piece.attempt].get("original") != doc.original:
				return false
		doc.erase("attempt")
	for ref in refs.values():
		if not docs.has(ref.doc):
			return false
	for attempt_row in attempts.values():
		if not attempt_row is Dictionary or not originals.get(attempt_row.get("original")) is Dictionary:
			return false
	return true
