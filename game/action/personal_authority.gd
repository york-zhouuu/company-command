extends RefCounted
## D1. Only disclosures addressed to the operator are admitted here.
var roster
var queued := []
var versions := {}

func _init(appointments) -> void:
	roster = appointments

func permits(actor: String, term: int, channel: String, purpose: String, now: int) -> bool:
	var grant: Dictionary = roster.active.call(actor,now)
	if purpose=="emergency": return grant.get("term")==term and channel in grant.get("channels",[])
	var need := "read" if purpose == "file" else "notes"
	return grant.get("term") == term and channel in grant.get("channels",[]) and need in grant.get("rights",[])

func disclose(actor: String, term: int, data: Dictionary, now: int) -> Dictionary:
	if data.get("kind") not in ["rejected","clarify","expired","accepted"] or not data.get("version") is int or not data.get("order") is String:
		return {"status":"unavailable"}
	if data.get("reason","") not in ["","not_authorized","no_longer_valid","ambiguous","confirm_scope","occupied"]:
		return {"status":"forbidden"}
	var key := JSON.stringify([actor,term,data.order])
	if versions.get(key,-1) > data.version:
		return {"status":"obsolete"}
	versions[key] = data.version
	queued.append({"actor":actor,"term":term,"at":now,"id":data.id,"order":data.order,
		"version":data.version,"kind":data.kind,"reason":data.get("reason","")})
	return {"status":"accepted"}

func collect() -> Array:
	var rows := queued
	queued = []
	return rows

func capture() -> Dictionary:
	return {"queued":queued,"versions":versions}

func restore(data: Dictionary) -> bool:
	if not data.get("queued") is Array or not data.get("versions") is Dictionary:
		return false
	queued = data.queued
	versions = data.versions
	return true
