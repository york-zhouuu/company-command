extends RefCounted
## D1. Issuer and evidence scope come from the installed owner, never from the text.
const KINDS := {"D5":["order","amend","cancel","progress"], "D3":["assessment"],
	"D1":["report","mark","reply","request","correction","forward","excerpt","retell","bulletin","button"]}
var appointments
var standing := {}

func allows(actor: String, use: String, medium: String, now: int) -> bool:
	var grant: Dictionary = appointments.active(actor, now)
	return use in grant.get("rights", []) and medium in grant.get("channels", [])

func permits_target(actor: String, target: Dictionary, medium: String, now: int) -> bool:
	if target.get("kind") not in ["person","post","group"] or not target.get("id") is String:
		return false
	return sender(appointments.active(actor,now),target,medium)

func sender(grant: Dictionary, target: Dictionary, medium: String) -> bool:
	return medium in grant.get("channels",[]) and "send" in grant.get("rights",[]) and target.kind + "/" + target.id in grant.get("contacts",[])

func authorize(actor: String, scope: Dictionary, request: Dictionary, now: int) -> bool:
	var kind: String = request.get("kind","")
	var medium: String = request.get("channel","")
	if not kind in KINDS.get(scope.role, []) or not permits_target(actor, request.get("target", {}), medium, now):
		return false
	if scope.role == "D5" and (not request.has("constraints") or not request.has("order")):
		return false
	if scope.role == "D3" and not request.has("assessment"):
		return false
	if kind in ["mark","progress"] and not allows(actor,"share",medium,now):
		return false
	if kind == "mark" or request.has("advance"):
		var evidence: Dictionary = scope.get("evidence", {})
		if not request.has("basis") or evidence.get("version") != request.basis or now >= evidence.get("until",now):
			return false
		if kind == "mark" and (not request.get("mark") in evidence.get("marks", []) or request.get("precision") != evidence.get("precision") or request.get("observed") != evidence.get("observed")):
			return false
	if request.has("advance"):
		var grant: Dictionary = standing.get(actor, {}).get(request.advance, {})
		if grant.is_empty() or grant.term != scope.term or grant.revision != request.get("revision") or now >= grant.until:
			return false
		if grant.target != request.target or grant.channel != medium or grant.kind != kind or grant.condition != scope.evidence.get("trigger"):
			return false
		if not request.basis in scope.evidence.get("allowed", []):
			return false
		for part in request.get("parts", []):
			if not part in scope.evidence.get("parts", []):
				return false
	return true

func delegate(grant: Dictionary, scope: Dictionary, now: int) -> String:
	var grants: Dictionary = standing.get_or_add(scope.actor, {})
	if not grant.get("id") is String or not grant.get("revision") is int or grants.get(grant.id, {}).get("revision", -1) >= grant.revision:
		return "obsolete"
	if not grant.get("revoke", false):
		if not grant.has("condition") or grant.get("until", now) <= now or grant.get("kind") not in ["mark","report"] or not permits_target(scope.actor,grant.get("target",{}),grant.get("channel",""),now):
			return "forbidden"
	var row := grant.duplicate(true)
	row.term = scope.term
	if grant.get("revoke", false):
		row.until = now
	grants[grant.id] = row
	return "recorded"

func receiving(actor: String, target: Dictionary, medium: String, now: int) -> bool:
	var grant: Dictionary = appointments.active(actor,now)
	return recipient(grant,target,medium) and (target.kind != "post" or appointments.holder(target.id,now) == actor)

func recipient(grant: Dictionary, target: Dictionary, medium: String) -> bool:
	if medium not in grant.get("channels",[]) or "receive" not in grant.get("rights",[]):
		return false
	match target.kind:
		"person": return target.id == grant.actor
		"post": return target.id in grant.get("posts",[])
		"group": return target.id in grant.get("groups",[])
	return false

func can_use(actor: String, doc: Dictionary, use: String, now: int) -> bool:
	if now >= doc.retain or not receiving(actor,doc.target,doc.channel,now):
		return false
	if doc.target.kind != "post" and doc.recipient != actor and not doc.persistent:
		return false
	return allows(actor,use,doc.channel,now) and use in doc.rights

func share(actor: String, keys: Array, channel: String, now: int) -> bool:
	return publisher(appointments.active(actor,now),keys,channel)

func publisher(grant: Dictionary, keys: Array, channel: String) -> bool:
	return "share" in grant.get("rights",[]) and channel in grant.get("channels",[]) and keys.all(func(field): return field in grant.get("fields",[]))
