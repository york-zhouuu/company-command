extends RefCounted
## D1. Issuer and evidence scope come from the installed owner, never from the text.
const KINDS := {"D5":["order","amend","cancel","progress","request","report","reply","correction","retell"], "D3":["assessment"],
	"D1":["appointment","report","mark","reply","request","correction","forward","excerpt","retell","bulletin","button"]}
var appointments


func allows(actor: String, use: String, medium: String, now: int) -> bool:
	var grant: Dictionary = appointments.active.call(actor, now)
	return use in grant.get("rights", []) and medium in grant.get("channels", [])

func permits_target(actor: String, target: Dictionary, medium: String, now: int) -> bool:
	if target.get("kind") not in ["person","post","group"] or not target.get("id") is String:
		return false
	return sender(appointments.active.call(actor,now),target,medium)

func sender(grant: Dictionary, target: Dictionary, medium: String) -> bool:
	return medium in grant.get("channels",[]) and "send" in grant.get("rights",[]) and target.kind + "/" + target.id in grant.get("contacts",[])

func authorize(actor: String, scope: Dictionary, request: Dictionary, now: int) -> bool:
	var kind: String = request.get("kind","")
	var medium: String = request.get("channel","")
	if not kind in KINDS.get(scope.role, []) or not permits_target(actor, request.get("target", {}), medium, now):
		return false
	if kind=="appointment" and (scope.get("owner")!="D1" or not scope.has("document")): return false
	if scope.role == "D5" and kind in ["order","amend","cancel"] and (not request.has("constraints") or not request.has("order")):
		return false
	if scope.role == "D3" and not request.has("assessment"):
		return false
	if kind in ["mark","progress"] and not allows(actor,"share",medium,now):
		return false
	if request.has("advance"): return false
	if kind == "mark":
		var evidence: Dictionary = scope.get("evidence", {})
		if scope.has("action_ref") and evidence.get("parts")!=request.get("parts"): return false
		if not request.has("basis") or evidence.get("version") != request.basis or now >= evidence.get("until",now):
			return false
		if kind == "mark" and (not request.get("mark") in evidence.get("marks", []) or request.get("precision") != evidence.get("precision") or request.get("observed") != evidence.get("observed")):
			return false
	return true

func receiving(actor: String, target: Dictionary, medium: String, now: int, use := "receive") -> bool:
	var grant: Dictionary = appointments.active.call(actor,now)
	if not recipient(grant,target,medium) or use not in grant.rights:
		return false
	return target.kind != "post" or appointments.holder.call(target.id,now) == actor

func recipient(grant: Dictionary, target: Dictionary, medium: String) -> bool:
	if medium not in grant.get("channels",[]) or "receive" not in grant.get("rights",[]):
		return false
	match target.kind:
		"person": return target.id == grant.actor
		"post": return target.id in grant.get("posts",[])
		"group": return target.id in grant.get("groups",[])
	return false

func share(actor: String, keys: Array, channel: String, now: int) -> bool:
	return publisher(appointments.active.call(actor,now),keys,channel)

func publisher(grant: Dictionary, keys: Array, channel: String) -> bool:
	return "share" in grant.get("rights",[]) and channel in grant.get("channels",[]) and keys.all(func(field): return field in grant.get("fields",[]))
