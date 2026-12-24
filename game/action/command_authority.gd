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

func _mandate(scope: Dictionary, at: int) -> Dictionary:
	var current: Dictionary = directory.mandate.call(scope.post,at)
	if current.get("actor")!=scope.actor or current.term!=scope.term or not current.fit or not current.known: return {}
	var policy: Dictionary = rules[scope.post].get("authority",{})
	var grant: Dictionary = _roster.active.call(scope.actor,at)
	if policy.is_empty() and current.source=="opening" and grant.posts.size()==1 and not current.acting: return grant
	var rights := {}
	for field in ["rights","channels","contacts","fields"]:
		var permitted: Array = policy.get("acting_rights",[]) if current.acting and field=="rights" else policy.get(field,[])
		rights[field] = grant.get(field,[]).filter(func(value):return value in permitted)
	rights.term = current.term
	return rights

func choices(scope: Dictionary, list: Dictionary, at: int) -> Dictionary:
	var contacts := {}
	var assignments := {}
	if not scope.is_empty():
		var grant := _mandate(scope,at)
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

var member: Callable
var rules: Dictionary
var criteria: Callable
var transmission: Callable
var obtain: Callable
var _standing := {}
var _uses := {}

func issuer(identity: Dictionary, post: String, now: int) -> Dictionary:
	var who: Dictionary = directory.holder.call(post,now)
	if who.is_empty() or who.actor!=identity.get("actor") or who.term!=identity.get("term"): return {}
	return who

func contact(identity: Dictionary, target: Dictionary, channel: String, now: int) -> bool:
	if identity.is_empty() or target.get("kind") not in ["person","post","group"]: return false
	var grant: Dictionary = _mandate(identity,now) if identity.has("post") else _roster.active.call(identity.actor,now)
	return grant.get("term")==identity.term and "send" in grant.get("rights",[]) and channel in grant.get("channels",[]) and target.kind+"/"+target.id in grant.get("contacts",[])

func approves(scope: Dictionary, request: Dictionary, previous: Dictionary, now: int, parent: Dictionary) -> bool:
	if scope.is_empty() or issuer(scope,scope.post,now)!=scope or not contact(scope,request.target,request.channel,now): return false
	if request.kind in ["report","request","retell","reply","correction"]: return true
	var list: Dictionary = directory.briefing.call(scope,now)
	var target: String = request.target.id
	if request.target.kind=="person":
		if parent.is_empty() or member.call(target,scope.post,now).is_empty() or target==scope.actor: return false
		if request.has("allocation") or request.get("secret",false): return false
	elif not choices(scope,list,now).assignments.has(target): return false
	elif request.get("named","")!="" and list.posts[target].get("holder")!=request.named: return false
	if request.get("secret",false) and not directory.certified.call(target): return false
	if request.has("allocation") and request.allocation.has("actor") and list.posts[target].get("holder")!=request.allocation.actor: return false
	if not parent.is_empty():
		if parent.until<request.until or not parent.get("delegable",false): return false
		if request.kind!="cancel":
			if not parent.get("prohibited",[]).all(func(v):return v in request.get("prohibited",[])): return false
			if not parent.get("constraints",[]).all(func(v): return v in request.constraints): return false
			if not request.get("methods",[]).all(func(v): return v in parent.get("methods",[])): return false
			if not parent.get("methods",[]).is_empty() and request.get("methods",[]).is_empty(): return false
			if request.get("risk",0)>parent.get("risk",0): return false
			if not parent.get("assignees",[]).is_empty() and target not in parent.assignees: return false
			if not parent.get("targets",[]).is_empty() and request.get("targets",[]).is_empty(): return false
			if not parent.get("targets",[]).is_empty() and not request.get("targets",[]).all(func(v):return v in parent.targets): return false
	if request.has("replaces") and not directory.controls.call(scope.post,target): return false
	if previous.is_empty(): return request.version==1 and (request.kind=="order" or (request.has("initial_version") and request.has("replaces")))
	return request.kind in ["amend","cancel"] and previous.sender.post==scope.post and previous.message.target==request.target and previous.message.kind!="cancel" and previous.message.version+1==request.version and request.get("previous_version")==previous.message.version and (previous.sender==scope or (_inherit and previous.post_owned))

func condition(scope: Dictionary, request: Dictionary, known: Array, now: int) -> String:
	var rule: Dictionary = request.get("condition",{})
	if rule.is_empty(): return ""
	var checked: Dictionary = criteria.call().call(rule,request.until-now,rules[scope.post].side)
	if checked.status!="accepted": return checked.status
	for entry in known:
		if not entry is Dictionary or entry.get("subject")!=rule.subject or entry.get("until",0)<=now: continue
		if entry.get("condition")==rule: return ""
	return "unknown_condition"

func retraction(scope: Dictionary, child: Dictionary, at: int) -> bool:
	if scope.is_empty() or scope.post!=child.sender.post or scope!=directory.holder.call(scope.post,at): return false
	var msg: Dictionary = child.message
	if msg.until<=at or not contact(scope,msg.target,msg.channel,at) or not child.has("parent"): return false
	if msg.target.kind=="person": return not member.call(msg.target.id,scope.post,at).is_empty()
	return directory.controls.call(scope.post,msg.target.id)

func applicable(record: Dictionary, actor: String, term: int, at: int, receipt: Dictionary) -> bool:
	var msg: Dictionary = record.message
	if msg.until<=at or receipt.get("order")!=msg.order or receipt.get("version")!=msg.version or receipt.get("target")!=msg.target: return false
	if receipt.get("kind")!=msg.kind or receipt.get("role")!="D5" or receipt.actor!=record.sender.actor or receipt.term!=record.sender.term: return false
	if receipt.reader!=actor or receipt.reader_term!=term or not receipt.attempts.all(func(id):return id in record.attempts): return false
	if msg.target.kind=="person":
		if actor!=msg.target.id or member.call(actor,record.sender.post,at).get("term")!=term: return false
	else:
		var current: Dictionary = directory.holder.call(msg.target.id,at)
		if current.get("actor")!=actor or current.term!=term or not directory.controls.call(record.sender.post,msg.target.id): return false
		if msg.get("named","")!="" and (msg.named!=actor or record.named_term!=term): return false
		if msg.secret and not directory.certified.call(msg.target.id): return false
	if record.get("transferable",false) and receipt.get("handling","")!="" and receipt.get("stance")=="accept": return true
	if record.has("withdrawal"):
		return msg.kind=="cancel" and receipt.attempts.any(func(id):return transmission.call(id).get("complete",false))
	var sender: Dictionary = directory.holder.call(record.sender.post,at)
	return sender==record.sender or (_inherit and record.post_owned and not sender.is_empty() and contact(sender,msg.target,msg.channel,at))

func standing(identity: Dictionary, rule: Dictionary, now: int) -> Dictionary:
	if identity.is_empty() or not rule.get("revision") is int or not rule.get("id") is String: return {"status":"unavailable"}
	var key := JSON.stringify([identity.actor,identity.term,rule.id])
	var chain: Array = _standing.get_or_add(key,[])
	if rule.revision!=chain.size()+1:
		if rule.revision>0 and rule.revision<=chain.size() and chain[rule.revision-1].rule==rule: return {"status":"recorded"}
		return {"status":"conflict"}
	if not _valid_rule(rule,now,identity.until): return {"status":"incomplete"}
	chain.append({"actor":identity.actor,"term":identity.term,"rule":rule.duplicate(true),"at":now,"index":identity.index,"basis":identity.basis,"until":identity.until})
	return {"status":"recorded","revision":rule.revision}

static func _valid_rule(rule: Dictionary, now: int, end_at: int) -> bool:
	if not rule.get("withdraw",false) is bool or now>=end_at: return false
	if not rule.get("withdraw",false):
		if not rule.has_all(["sender","kind","constraints","methods","risk","until","target","stop","latest"]): return false
		if rule.kind not in ["order","amend","cancel"] or not rule.until is int or rule.until<=now or rule.until>end_at or rule.stop!="term_or_revocation": return false
		if not rule.latest is int or not rule.constraints is Array or not rule.methods is Array: return false
	return true

func reconcile_standing(point: Dictionary, staff: Callable, conscious: Callable) -> bool:
	for key in _standing:
		var previous := -1
		var revision := 0
		for row in _standing[key]:
			revision += 1
			if not row.has_all(["actor","term","index","at","basis","until","rule"]): return false
			if row.rule.get("revision")!=revision or key!=JSON.stringify([row.actor,row.term,row.rule.get("id")]): return false
			if row.at<previous or row.at>point.at or not _valid_rule(row.rule,row.at,row.until): return false
			if not staff.call("original",row.actor,row.term,{"index":row.index,"basis":row.basis,"at":row.at}): return false
			if not conscious.call(row.actor,{"run":point.run,"at":row.at,"seq":row.basis.seq},point): return false
			previous = row.at
	for record in _uses.values():
		if not record.has("held"): continue
		var proof: Dictionary = record.held
		if record.at>point.at or proof.at>record.at or proof!=obtain.call(proof.reader,proof.reader_term,{"handling":proof.handling,"refs":proof.refs},true): return false
	return true

func watch() -> Array:
	var readers := []
	for chain in _standing.values():
		if chain.is_empty(): continue
		var row: Dictionary = chain.back()
		if row.rule.get("withdraw",false): continue
		var owner := [row.actor,row.term]
		if owner not in readers: readers.append(owner)
	return readers

func _covered(approval: Dictionary, record: Dictionary, proof: Dictionary, at: int) -> bool:
	var rule: Dictionary = approval.rule
	if approval.actor!=proof.reader or approval.term!=proof.reader_term or approval.at>=proof.received or rule.get("withdraw",false): return false
	var msg: Dictionary = record.message
	if rule.until<=at or rule.latest<msg.until or rule.sender!=record.sender.post or rule.kind!=msg.kind: return false
	if rule.target!=msg.target or rule.constraints!=msg.constraints or rule.methods!=record.get("methods",[]) or rule.risk!=record.get("risk",0): return false
	if rule.get("allocation",{})!=record.allocation or rule.get("condition",{})!=record.condition or rule.get("secret",false)!=msg.secret: return false
	if rule.get("goal")!=record.goal or rule.get("named","")!=msg.named or rule.get("delegable",false)!=record.delegable: return false
	for field in ["assignees","targets","prohibited","release","report","review","priority","stop_on_success","parent","replaces","initial_version","previous_version"]:
		if rule.get(field)!=record.input.get(field): return false
	return true

func endorsement(record: Dictionary, proof: Dictionary, now: int) -> Dictionary:
	if proof.is_empty() or not applicable(record,proof.reader,proof.reader_term,now,proof): return {}
	var id := JSON.stringify([record.message.id,proof.reader,proof.reader_term])
	var decision := {}
	if proof.handling!="":
		if proof.stance!="accept":
			if not _uses.has(id) or _uses[id].has("held"):
				_uses[id] = {"held":proof.duplicate(true),"at":now}
			return {}
		decision.handling = proof.handling
	elif not _uses.has(id):
		for key in _standing:
			if _standing[key].is_empty(): continue
			var approval: Dictionary = _standing[key].back()
			if not _covered(approval,record,proof,now): continue
			decision = {"standing":key,"revision":approval.rule.revision}
			break
	if decision.is_empty(): return {}
	if not _uses.has(id) or _uses[id].has("held"):
		_uses[id] = {"basis":proof.duplicate(true),"decision":decision,"at":now,"through":_standing.get(decision.get("standing",""),[]).size()}
	return {"authorization":id,"actor":proof.reader,"term":proof.reader_term,"at":_uses[id].at}

func original(id: String, row: Dictionary, point: Dictionary) -> bool:
	var use: Dictionary = _uses.get(id,{})
	if use.is_empty() or use.at>point.at: return false
	if not use.has("basis"): return false
	var proof: Dictionary = use.basis
	if id!=JSON.stringify([row.message.id,proof.reader,proof.reader_term]): return false
	if use.decision.has("standing"):
		var chain: Array = _standing.get(use.decision.standing,[])
		var rev: int = use.decision.revision
		if rev<=0 or rev>chain.size() or rev!=use.through or not _covered(chain[rev-1],row,proof,use.at): return false
		if chain.size()>rev and chain[rev].at<use.at: return false
	elif use.decision.get("handling")!=proof.handling or proof.stance!="accept": return false
	if proof.get("order")!=row.message.order or proof.version!=row.message.version or proof.actor!=row.sender.actor or proof.term!=row.sender.term: return false
	if not proof.attempts.all(func(attempt):return attempt in row.attempts): return false
	return proof==obtain.call(proof.reader,proof.reader_term,{"handling":proof.handling,"refs":proof.refs},true)

func phase(duty: Dictionary, op: String) -> bool:
	if op=="release": return duty.get("release",false)
	return op=="open" or (op=="covert" and duty.authorized and directory.certified.call(duty.post))

func audit(scope: Dictionary, request: Dictionary, approved: bool, now: int) -> void:
	decisions.append({"from":scope,"id":request.id,"at":now,"approved":approved,"version":request.version})

func capture() -> Dictionary:
	return {"decisions":decisions,"standing":_standing,"uses":_uses}

func restore(saved: Dictionary) -> bool:
	if not saved.get("decisions") is Array: return false
	decisions = saved.decisions
	_standing = saved.get("standing",{})
	_uses = saved.get("uses",{})
	return true
