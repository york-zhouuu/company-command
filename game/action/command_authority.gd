extends RefCounted
## D1. A visible person is not a delegation target.
var directory
var _roster
var _feedback
var _inherit: bool
var decisions := []

func _init(roles, roster, feedback, inherit: bool) -> void:
	directory = roles
	_roster = roster
	_feedback = feedback
	_inherit = inherit

func choices(scope: Dictionary, list: Dictionary, at: int) -> Dictionary:
	var contacts := {}
	var assignments := {}
	if not scope.is_empty():
		var grant: Dictionary = _roster.active.call(scope.actor,at)
		if grant.get("term")==scope.term and "send" in grant.get("rights",[]):
			for kind in ["post","person"]:
				var known: Dictionary = list.posts if kind=="post" else list.people
				for id in known:
					var key: String = kind+"/"+id
					if key not in grant.get("contacts",[]): continue
					var contact := {"kind":kind,"id":id,"label":known[id].get("label",id)}
					contacts[key] = contact
					if kind=="post" and directory.controls.call(scope.post,id): assignments[id] = contact
	return {"contacts":contacts,"assignments":assignments}

func reject(scope: Dictionary, request: Dictionary, now: int, reason := "not_authorized") -> Dictionary:
	var notice := {"id":request.get("id",""),"order":request.get("order",""),"version":request.get("version",0),
		"kind":"clarify" if reason=="ambiguous" else "rejected","reason":reason}
	if not scope.is_empty(): _feedback.disclose(scope.actor,scope.term,notice,now)
	return {"status":notice.kind,"reason":reason}

func approves(scope: Dictionary, request: Dictionary, previous: Dictionary, now: int) -> bool:
	if scope.is_empty() or directory.seat.call(now)!=scope: return false
	var list: Dictionary = directory.briefing.call(scope,now)
	var allowed := choices(scope,list,now)
	if request.channel not in _roster.active.call(scope.actor,now).get("channels",[]): return false
	if request.kind in ["report","request"]:
		return allowed.contacts.has(request.target.kind+"/"+request.target.id)
	if request.target.kind!="post" or not allowed.assignments.has(request.target.id): return false
	if request.get("named","")!="" and list.posts[request.target.id].get("holder")!=request.named: return false
	if request.get("secret",false) and not directory.certified.call(request.target.id): return false
	if request.has("allocation") and request.allocation.has("actor"):
		if directory.holder.call(request.target.id,now).get("actor")!=request.allocation.actor: return false
	if previous.is_empty(): return request.kind=="order" and request.version==1
	return request.kind in ["amend","cancel"] and previous.sender.post==scope.post and previous.message.target==request.target and previous.message.kind!="cancel" and previous.message.version+1==request.version and (previous.sender==scope or (_inherit and previous.post_owned))

func applicable(record: Dictionary, actor: String, term: int, at: int) -> bool:
	var msg: Dictionary = record.message
	var current: Dictionary = directory.holder.call(msg.target.id,at)
	var issuer: Dictionary = directory.holder.call(record.sender.post,at)
	if current.get("actor")!=actor or current.get("term")!=term or msg.until<=at: return false
	if issuer!=record.sender and (not record.post_owned or not _inherit or issuer.is_empty()): return false
	if not directory.controls.call(record.sender.post,msg.target.id): return false
	if msg.get("named","")!="" and (msg.named!=actor or record.get("named_term")!=term): return false
	return not msg.get("secret",false) or directory.certified.call(msg.target.id)

func audit(scope: Dictionary, request: Dictionary, approved: bool, now: int) -> void:
	decisions.append({"from":scope,"id":request.id,"at":now,"approved":approved,"version":request.version})

func capture() -> Dictionary:
	return {"decisions":decisions}

func restore(saved: Dictionary) -> bool:
	if not saved.get("decisions") is Array: return false
	decisions = saved.decisions
	return true
