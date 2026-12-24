extends RefCounted
## C2 joins the stable person to a particular attendance, never to a seat.
const Vault = preload("../runtime/vault.gd")
var permission: Callable
var mandate: Callable
var appointments
var reader
var _source: Callable
var _deployed := []
var _own := []
var _returning := []
var _requested := []
var start := 0
var profiles := {}
var command := []
var documents := {}
var directory := {}
var _pending := {}
var _available := []
var log := []
var _emergency_originals := {}
var _opening_originals := {}

func configure(settings: Dictionary, source, roster, source_records: Callable, deployed: Array, restoring: bool, own: Array, returning: Array, emergency: Dictionary) -> String:
	reader = source
	appointments = roster
	_source = source_records
	_deployed = deployed
	_own = own
	_returning = returning
	_emergency_originals = emergency.duplicate(true)
	for document in settings.get("records",[]):
		if document is Dictionary and emergency.has(document.get("id")):
			_opening_originals[document.id] = document.duplicate(true)
	profiles = settings.get("memory",{}).duplicate(true)
	command = settings.get("command_posts",[]).duplicate()
	if settings.get("continuity",{})!={} and not restoring: return "unproven_continuity"
	if restoring: return ""
	for entry in settings.get("records",[]):
		if not entry is Dictionary or not publish(entry,0,true):
			return "invalid_personal_file"
	return "" if not _source.is_valid() else _fetch(_own,false)

func scope() -> Dictionary:
	return {"deployed":_requested,"roster":_own,"hosts":{}}

func _fetch(ids: Array, resuming: bool) -> String:
	_requested = ids
	var selected: Dictionary = _source.call()
	_requested = []
	if selected.has("error"): return selected.error
	start = selected.start
	if resuming:
		_available = selected.available
		for id in _returning:
			if id not in _available: return "missing_personal_history/"+id
	for id in ids:
		var row: Dictionary = selected.records[id]
		if not resuming and row.status=="unseen" and id not in _returning: continue
		if row.status!="found" or row.version!=2 or row.destination!="party" or row.data.get("person")!=id:
			return "invalid_continuity"
		_pending[id] = {"profile":profiles.get(id,""),"data":row.data,"at":row.at,"start":start}
	return ""

func pending(adopted: Array) -> Dictionary:
	for person in _available:
		if not _pending.has(person) and person not in adopted: return {"error":"missing_continuity"}
	_available = []
	var required := {}
	for id in _deployed: required[id] = profiles.get(id,"")
	return {"records":_pending.duplicate(),"profiles":required}

func consume(person: String) -> Dictionary:
	var original: Dictionary = _pending.get(person,{})
	_pending.erase(person)
	return original

func grant(actor: String, now: int) -> Dictionary:
	var row: Dictionary = reader.call(actor).read(actor,["identity"]).get("facts",{})
	if not row.has("identity"):
		return {}
	var term: Dictionary = appointments.active(actor,now)
	return {"actor":actor,"person":row.identity,"profile":profiles.get(row.identity,""),"term":term.get("term",0),
		"until":term.get("until",9223372036854775807),"posts":term.get("posts",[]).duplicate(),
		"command":command,"channels":term.get("channels",[]).duplicate()}

static func _valid_maps(input: Dictionary) -> bool:
	if not input.get("maps",{}) is Dictionary: return false
	for index in input.get("maps",{}):
		if not index is int or index < 0 or index >= input.get("parts",[]).size():
			return false
		if not input.maps[index] is Array: return false
		for detail in input.maps[index]:
			if not detail is Dictionary or detail.get("kind") not in ["anchor","connection","area"] or not detail.get("value") is Dictionary:
				return false
			var feature: Dictionary = detail.value
			if feature.has("exit_zone") or (detail.kind=="anchor" and preload("../resources/extraction_catalog.gd").reserved(feature.get("id"))):
				return false
			if not feature.get("id") is String:
				return false
			if detail.kind == "anchor" and (not feature.get("aliases",[]) is Array or feature.has("point") and (not feature.point is Vector3 or not feature.has("frame") or not feature.has("floor") or not feature.has("error"))):
				return false
			if detail.kind == "connection" and (not feature.get("from") is String or not feature.get("to") is String):
				return false
			if detail.kind == "area" and (not feature.get("bounds") is AABB or not feature.get("anchors") is Array or not feature.has("frame") or not feature.has("floor")):
				return false
	return true

func publish(input: Dictionary, now: int, opening := false) -> bool:
	if input.has("register"): return false
	return _store(input,now,opening)

func register_for(actor: String, post: String, mandate: Dictionary, document: String, now: int) -> bool:
	var issued: Dictionary = documents.get(document,{})
	if issued.is_empty() or issued.until<=now: return true
	var ref := {"actor":actor,"post":post,"term":mandate.term,"authority":mandate.id}
	return _store({"id":Vault.identity(),"register":post,"kind":"handover","version":1,"person":issued.person,
		"channel":issued.channel,"carrier":issued.carrier,"until":mini(issued.until,mandate.until),
		"parts":["%s 任职记录，开始 %s，截止 %s" % [post,mandate.since,mandate.until]],"appointments":{0:ref}},now,false)

func _store(input: Dictionary, now: int, opening: bool) -> bool:
	if not input.get("id") is String or input.id == "" or not input.get("version") is int or input.get("until",now) <= now:
		return false
	if input.has("emergency_posts") or (_emergency_originals.has(input.id) and not opening):
		return false
	if input.get("kind") not in ["briefing","dossier","handover","message"] or not input.get("channel") is String:
		return false
	if input.has("person") == input.has("post") or documents.get(input.id,{}).get("version",0) >= input.version:
		return false
	if input.kind == "message":
		if input.has("parts"):
			return false
	elif not input.get("parts") is Array or input.parts.is_empty() or not input.parts.all(func(p): return p is String and p != ""):
		return false
	for index in input.get("appointments",{}):
		if not index is int or index<0 or index>=input.get("parts",[]).size(): return false
		var ref: Dictionary = input.appointments[index]
		var selected: Dictionary = appointments.terms.get(ref.get("actor"),{})
		if selected.is_empty() or selected.term!=ref.get("term") or (not input.has("register") and ref.get("post") not in selected.get("posts",[])): return false
		if now<selected.since or now>=selected.get("until",9223372036854775807): return false
	if input.has("personnel"):
		if not opening or input.kind!="dossier" or not input.personnel is Dictionary: return false
		if not input.personnel.has_all(["id","op","revision","actor","text","disclosure","post"]): return false
		if input.personnel.text not in input.parts: return false
	if not _valid_maps(input): return false
	var item := input.duplicate(true)
	for proof in item.get("appointments",{}).values():
		var issued: Dictionary = appointments.terms[proof.actor]
		proof.since = issued.since
		proof.until = mini(item.until,issued.get("until",item.until))
		proof.index = appointments.changes.rfind(issued)
	item.since = now
	item.key = Vault.identity()
	if _emergency_originals.has(input.id):
		item.emergency_posts = _emergency_originals[input.id].duplicate()
	documents[input.id] = item
	log.append(item.duplicate(true))
	return true

func withdraw(id: String, version: int, now: int) -> bool:
	if _emergency_originals.has(id) or documents.get(id,{}).get("version") != version:
		return false
	documents[id].until = now
	log.append({"id":id,"version":version,"revoked":now})
	return true

func _allowed(row: Dictionary, scope: Dictionary, now: int) -> bool:
	if now>=row.until or row.channel not in scope.channels: return false
	if row.get("person")!=scope.person and row.get("post") not in scope.posts: return false
	return permission.call(scope.actor,scope.term,row.channel,row.get("post",""),row.has("emergency_posts") or row.has("register"),now)

func list_for(actor: String, now: int) -> Array:
	var scope := grant(actor,now)
	var out := []
	if not scope.is_empty():
		for row in documents.values():
			if not row.has("register") and _allowed(row,scope,now):
				out.append(row.id)
	return out

func header(actor: String, id: String, now: int) -> Dictionary:
	var scope := grant(actor,now)
	var row: Dictionary = documents.get(id,{})
	if scope.is_empty() or row.is_empty() or not _allowed(row,scope,now):
		return {}
	var key := JSON.stringify([actor,scope.term,row.key])
	var handle: String = directory.get_or_add(key,Vault.identity())
	return {"reference":handle,"version":row.version,"kind":row.kind,"channel":row.channel,
		"label":row.get("label",row.kind),"until":row.until,"source":"C2"}

func resolve(actor: String, ref: String, version: int, now: int) -> Dictionary:
	return _lookup(actor,ref,version,now).duplicate(true)

func available(actor: String, ref: String, version: int, now: int) -> bool:
	return not _lookup(actor,ref,version,now).is_empty()

func _lookup(actor: String, ref: String, version: int, now: int) -> Dictionary:
	var scope := grant(actor,now)
	if scope.is_empty(): return {}
	for id in documents:
		if not _allowed(documents[id],scope,now): continue
		var entry := header(actor,id,now)
		if entry.reference == ref and entry.version == version:
			return documents[id]
	return {}

func capture() -> Dictionary:
	return {"documents":documents,"directory":directory,"pending":_pending.keys(),"log":log}

func restore(saved: Dictionary) -> bool:
	if saved.get("prior",{})!={} or saved.get("continuity",{})!={}: return false
	for key in ["documents","directory","log"]:
		if typeof(saved.get(key))!=typeof(get(key)): return false
		set(key,saved[key])
	for document in documents.values():
		if not document is Dictionary or not _valid_maps(document): return false
		if document.has("emergency_posts") and document.emergency_posts!=_emergency_originals.get(document.id,[]):
			return false
	for id in _opening_originals:
		var original: Dictionary = _opening_originals[id]
		var document: Dictionary = documents.get(id,{})
		if document.get("since")!=0:
			return false
		var authored := document.duplicate(true)
		for field in ["since","key","emergency_posts"]:
			authored.erase(field)
		if authored!=original:
			return false
		# Earlier work may have used this same original as an ordinary
		# briefing. Its stored text and version are still authoritative.
		if not document.has("emergency_posts"):
			document.emergency_posts = _emergency_originals[id].duplicate()
	if not _source.is_valid(): return saved.get("pending",[])==[]
	if not saved.get("pending") is Array: return false
	for id in saved.pending:
		if not id in _own: return false
	return _fetch(saved.pending,true)=="" and _pending.size()==saved.pending.size()

func emergency(actor: String, post: String, at: int, register := false) -> Dictionary:
	if register:
		for entry in documents.values():
			if entry.get("register")!=post: continue
			var selected: Dictionary = mandate.call(post,at)
			if selected.get("actor")==actor and entry.has("appointments") and selected.id==entry.appointments[0].authority:
				return header(actor,entry.id,at)
		var binding := emergency(actor,post,at,false)
		if binding.is_empty(): return {}
		var source := resolve(actor,binding.reference,binding.version,at)
		if not source.get("registry",false): return {}
		var slot := JSON.stringify(["vacant_record",actor,post,source.key])
		if not documents.has(slot):
			if not _store({"id":slot,"register":post,"kind":"handover","version":1,"person":source.person,
				"channel":source.channel,"carrier":source.carrier,"until":source.until,"parts":["未查到本人已生效的任职记录"]},at,false): return {}
		return header(actor,slot,at)
	var scope := grant(actor,at)
	for id in _emergency_originals:
		if post not in _emergency_originals[id]: continue
		var original: Dictionary = documents.get(id,{})
		if original.get("person")==scope.get("person") and _allowed(original,scope,at):
			return header(actor,id,at)
	return {}

func origin(actor: String, term: int, evidence: Array, now: int, historical: bool) -> Dictionary:
	if evidence.is_empty(): return {}
	var ref: String = evidence.front().reference
	for doc in log:
		if not doc.has("key") or directory.get(JSON.stringify([actor,term,doc.key]))!=ref: continue
		if not historical and not available(actor,ref,doc.version,now): return {}
		var seen := {}
		for row in evidence:
			if row.reference!=ref or row.version!=doc.version or row.part<0 or row.part>=doc.parts.size(): return {}
			if row.text!=doc.parts[row.part] or row.read_at<doc.since or row.read_at>=doc.until: return {}
			seen[row.part] = true
		if seen.size()!=doc.parts.size(): return {}
		return {"personnel":doc.get("personnel",{}).duplicate(true),"file":doc.id,"version":doc.version,"posts":doc.get("emergency_posts",[]),"until":doc.until,
			"register":doc.get("register",""),"appointments":doc.get("appointments",{}),"post":doc.get("post","")}
	return {}
