extends RefCounted
## C2 joins the stable person to a particular attendance, never to a seat.
const Vault = preload("../runtime/vault.gd")
var appointments
var reader
var store
var campaign := ""
var profiles := {}
var command := []
var documents := {}
var directory := {}
var prior := {}
var continuity := {}
var log := []

func configure(settings: Dictionary, source, roster, archive) -> String:
	reader = source
	appointments = roster
	store = archive
	profiles = settings.get("memory",{}).duplicate(true)
	command = settings.get("command_posts",[]).duplicate()
	campaign = settings.get("campaign","")
	for entry in settings.get("records",[]):
		if not entry is Dictionary or not publish(entry,0):
			return "invalid_personal_file"
	for person in settings.get("continuity",{}):
		var ticket: Dictionary = settings.continuity[person]
		if campaign == "" or not ticket.has("battle") or not ticket.has("key"):
			return "missing_continuity_grant"
		var row: Dictionary = store.chunk.call(ticket.battle,ticket.key)
		if row.get("format") != "settled-memory/1" or row.campaign != campaign or row.person != person or not row.get("experiences") is Array:
			return "foreign_continuity"
		prior[person] = row.experiences
	return ""

func grant(actor: String, now: int) -> Dictionary:
	var row: Dictionary = reader.call(actor).read(actor,["identity"]).get("facts",{})
	if not row.has("identity"):
		return {}
	var term: Dictionary = appointments.active(actor,now)
	return {"person":row.identity,"profile":profiles.get(row.identity,""),"term":term.get("term",0),
		"until":term.get("until",9223372036854775807),"posts":term.get("posts",[]).duplicate(),
		"command":command,"channels":term.get("channels",[]).duplicate()}

func publish(input: Dictionary, now: int) -> bool:
	if not input.get("id") is String or input.id == "" or not input.get("version") is int or input.get("until",now) <= now:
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
		if selected.is_empty() or selected.term!=ref.get("term") or ref.get("post") not in selected.get("posts",[]): return false
		if now<selected.since or now>=selected.get("until",9223372036854775807): return false
	for index in input.get("maps",{}):
		if not index is int or index < 0 or index >= input.get("parts",[]).size():
			return false
		for detail in input.maps[index]:
			if not detail is Dictionary or detail.get("kind") not in ["anchor","connection","area"] or not detail.get("value") is Dictionary:
				return false
			var feature: Dictionary = detail.value
			if not feature.get("id") is String:
				return false
			if detail.kind == "anchor" and (not feature.get("aliases",[]) is Array or feature.has("point") and (not feature.point is Vector3 or not feature.has("frame") or not feature.has("floor") or not feature.has("error"))):
				return false
			if detail.kind == "connection" and (not feature.get("from") is String or not feature.get("to") is String):
				return false
			if detail.kind == "area" and (not feature.get("bounds") is AABB or not feature.get("anchors") is Array or not feature.has("frame") or not feature.has("floor")):
				return false
	var item := input.duplicate(true)
	for proof in item.get("appointments",{}).values():
		var issued: Dictionary = appointments.terms[proof.actor]
		proof.since = issued.since
		proof.until = mini(item.until,issued.get("until",item.until))
		proof.index = appointments.changes.rfind(issued)
	item.since = now
	item.key = Vault.identity()
	documents[input.id] = item
	log.append(item.duplicate(true))
	return true

func withdraw(id: String, version: int, now: int) -> bool:
	if documents.get(id,{}).get("version") != version:
		return false
	documents[id].until = now
	log.append({"id":id,"version":version,"revoked":now})
	return true

func _allowed(row: Dictionary, scope: Dictionary, now: int) -> bool:
	return now < row.until and row.channel in scope.channels and (row.get("person") == scope.person or row.get("post") in scope.posts)

func list_for(actor: String, now: int) -> Array:
	var scope := grant(actor,now)
	var out := []
	if not scope.is_empty():
		for row in documents.values():
			if _allowed(row,scope,now):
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
	for id in list_for(actor,now):
		var entry := header(actor,id,now)
		if entry.reference == ref and entry.version == version:
			return documents[id]
	return {}

func transfer(person: String, decision: String, entries: Array) -> bool:
	if campaign.is_empty() or decision == "" or continuity.has(person):
		return false
	continuity[person] = {"format":"settled-memory/1","campaign":campaign,"person":person,
		"decision":decision,"experiences":entries.duplicate(true)}
	return true

func seal(battle: String, survivors: Array) -> Dictionary:
	var tickets := {}
	for person in continuity:
		if person not in survivors:
			continue
		var key: String = store.put_chunk.call(battle,continuity[person])
		if key.is_empty():
			return {"error":"C2/continuity_write"}
		tickets[person] = {"battle":battle,"key":key}
	return {"tickets":tickets}

func capture() -> Dictionary:
	return {"documents":documents,"directory":directory,"prior":prior,"continuity":continuity,"log":log}

func restore(saved: Dictionary) -> bool:
	for key in capture():
		if typeof(saved.get(key)) != typeof(get(key)):
			return false
		set(key,saved[key])
	return true

func inherited(person: String) -> Array:
	return prior.get(person,[]).duplicate(true)
