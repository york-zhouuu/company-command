extends RefCounted
## D1. Approval is against the preceding C2 snapshot. C2 decides whether
## the entire batch can still be committed. No caller can provide a grant.
const Vault = preload("../runtime/vault.gd")
var directory: Dictionary
var staff: Dictionary
var positions: Dictionary
var ports: Dictionary
var _rules := {}
var _cases := {}
var _requests := {}
var _authorized := {}
var _reply := {}
var _waiting := []
var _contact := {}
var _changed: Callable
var _obtain: Callable

func _init(access: Dictionary, catalogue: Dictionary, obtain: Callable, changed: Callable) -> void:
	ports = access
	positions = catalogue
	directory = ports["C2.directory"].call()
	staff = ports["C2.eligibility"].call()
	_changed = changed
	_obtain = obtain
	for post in positions:
		var rule: Dictionary = ports["G6.succession"].call(post)
		if not rule.is_empty(): _rules[post] = rule

func manages(scope: Dictionary, post: String, now: int) -> bool:
	if scope.is_empty() or directory.holder.call(scope.post,now)!=scope: return false
	var grant: Dictionary = ports["C2.term"].call(scope.actor)
	if "appoint" not in grant.get("rights",[]): return false
	var policy: Dictionary = ports["G6.organization"].call(scope.post)
	if post not in policy.get("manage",[]): return false
	var held: Dictionary = directory.mandate.call(scope.post,now)
	return "appoint" in (policy.get("acting_rights",[]) if held.get("acting",false) else policy.get("rights",[]))

func _valid(row: Dictionary, scope: Dictionary, now: int) -> bool:
	if row.get("recognize",false):
		var original: Dictionary = staff.current.call(row.post,now)
		return original==row.previous and not original.known and original.actor==row.actor and original.term==row.term and row.receipt.until>now
	if not manages(scope,row.post,now) or row.actor==scope.actor: return false
	var current: Dictionary = staff.current.call(row.post,now)
	if current!=row.previous or current.get("actor")==scope.actor: return false
	if row.revision!=staff.frontier.call(row.post).get("revision",0): return false
	if row.actor=="" and current.is_empty(): return false
	if row.get("notice",false):
		return current.get("actor")==row.actor and not current.known and row.until==current.until
	if row.acting and (not _rules.has(row.post) or row.until-now>_rules[row.post].term_us): return false
	if row.get("return",false) and (not current.get("acting",false) or current.get("original")!=row.actor): return false
	if current.get("acting",false) and current.get("original")==row.actor and not row.get("return",false): return false
	if row.actor!="":
		var qualified: Dictionary = staff.eligible.call(row.actor,row.post,row.until)
		if qualified.get("term")!=row.term or qualified.until!=row.until: return false
	return ports["D5.constraints"].call(row.post,current,row.get("handover",{}),now)

func submit(identity: Dictionary, request: Dictionary) -> Dictionary:
	var now: int = ports["E2.point"].call().at
	var actor: String = identity.actor
	var key := JSON.stringify([actor,identity.term,request.get("op",""),request.get("post",""),request.get("id")])
	var decline := {"status":"unavailable"}
	if not request.get("id") is String or request.id=="" or not preload("../world/contract.gd").plain(request): return decline
	if request.get("op")=="status":
		var item: Dictionary = _authorized.get(request.id,{})
		if item.get("scope",{}).get("actor")!=actor or item.scope.term!=identity.term:
			for attempt in _requests.values():
				if attempt.result.get("document")==request.id and attempt.get("issuer")==[actor,identity.term]: return {"status":"pending"}
			return decline
		if item.get("required",{}).values().any(func(person):return not person.has("confirmed")): return {"status":"pending"}
		return {"status":item.status}
	if _requests.has(key):
		var old: Dictionary = _requests[key]
		return old.result.duplicate(true) if request==old.input else {"status":"conflict"}
	var outcome := _input(identity,request,now)
	if outcome.status!="busy":
		_requests[key] = {"issuer":[actor,identity.term],"input":request.duplicate(true),"result":outcome.duplicate(true)}
		_changed.call(true)
	return outcome

func _input(identity: Dictionary, req: Dictionary, now: int) -> Dictionary:
	var actor: String = identity.actor
	var denied := {"status":"unavailable"}
	var post: String = req.get("post","")
	if req.get("op")=="recognize":
		var record: Dictionary = _obtain.call(actor,identity.term,{"refs":req.get("refs",[])},false)
		var prior: Dictionary = staff.current.call(post,now)
		if record.get("register")!=post or prior.get("actor")!=actor or prior.known: return denied
		if record.appointments.get(0,{}).get("authority")!=prior.id: return denied
		var change := {"post":post,"actor":actor,"term":identity.term,"until":prior.until,"acting":prior.acting,
			"previous":prior,"revision":staff.frontier.call(post).revision,"known":true,"notice":true,"recognize":true,"receipt":record}
		var key := Vault.identity()
		_authorized[key] = {"id":key,"scope":{},"rows":[change],"required":{},"at":now,"status":"pending","expires":prior.until}
		_waiting.append(key)
		return {"status":"submitted"}
	if req.get("op")=="designation":
		var rule: Dictionary = _rules.get(post,{})
		if actor not in rule.get("designated",[]) or not req.get("accept") is bool: return denied
		var proof: Dictionary = _obtain.call(actor,identity.term,{"handling":req.get("handling",""),"refs":req.get("refs",[]) if identity.get("emergency",false) else []},false)
		if post not in proof.get("posts",[]) or proof.get("file")!=rule.documents[actor] or proof.stance!="accept" and not identity.get("emergency",false): return denied
		# No vacancy signal is issued by the evaluator. A response may be
		# lodged against a real observation or a separately received notice.
		var observed: Dictionary = ports["B3.vacancy"].call(actor,identity.term,post,req.get("observation",""))
		if observed.is_empty():
			var message: Dictionary = _obtain.call(actor,identity.term,{"handling":req.get("notice_handling",""),"refs":req.get("notice_refs",[]) if identity.get("emergency",false) else []},false)
			var letter: Dictionary = _authorized.get(message.get("document"),{})
			if letter.get("status")!="brief" or not permitted(letter.id,actor,identity.term,post) or letter.expires<=now: return denied
			if letter.required[actor].attempt not in message.attempts or (not identity.get("emergency",false) and message.stance!="accept"): return denied
			observed = letter.finding.duplicate(true)
			observed.notice = message
		_reply.get_or_add(post,{})[actor] = {"term":identity.term,"at":now,"basis":proof,"observation":observed,"accept":req.accept}
		return {"status":"submitted"}
	if req.get("op")=="confirm":
		var response: Dictionary = _obtain.call(actor,identity.term,{"handling":req.get("handling","")},false)
		var pending: Dictionary = _authorized.get(response.get("document"),{})
		if pending.get("status")!="pending" or pending.expires<=now or response.get("stance")!="accept": return denied
		if pending.scope.get("actor")!=actor or pending.scope.term!=identity.term: return denied
		var person: Dictionary = pending.required.get(response.actor,{})
		if person.get("return_attempt") not in response.attempts or person.term!=response.term: return denied
		person.confirmed = response
		return {"status":"submitted"}
	if req.get("op")=="acknowledge":
		var proof: Dictionary = _obtain.call(actor,identity.term,{"handling":req.get("handling",""),"refs":req.get("refs",[]) if identity.get("emergency",false) else []},false)
		if identity.get("emergency",false) and not permitted(proof.get("document",""),actor,identity.term,post): return denied
		var item: Dictionary = _authorized.get(proof.get("document"),{})
		if item.get("status")!="pending" or item.expires<=now or (proof.stance!="accept" and not identity.get("emergency",false)) or not item.required.has(actor): return denied
		if item.required[actor].term!=identity.term or item.required[actor].get("attempt") not in proof.attempts: return denied
		var person: Dictionary = item.required[actor]
		if person.has("return_attempt"):
			if not ports["B1.transmission"].call(person.return_attempt).get("failed",false): return {"status":"submitted"}
		var sender := {"actor":actor,"term":identity.term,"until":mini(item.expires,identity.until),"document":item.id}
		var response: Dictionary = ports["B1.send"].call().call(sender,{"id":JSON.stringify([item.id,actor,req.id,"confirmed"]),
			"kind":"appointment","channel":req.get("channel",item.channel),"version":1,"until":sender.until,
			"target":{"kind":"person","id":item.scope.actor},"parts":[JSON.stringify({"document":item.id,"accepted":true,"actor":actor})]})
		if response.get("status")!="accepted": return response
		person.proof = proof
		person.return_attempt = response.attempt
		return {"status":"submitted"}
	var scope: Dictionary = directory.holder.call(post,now)
	if scope.get("actor")!=actor or scope.term!=identity.term: return denied
	if req.get("op")=="inform":
		var vacant: String = req.get("office","")
		var recipient: String = req.get("candidate","")
		if not manages(scope,vacant,now) or recipient not in _rules.get(vacant,{}).get("designated",[]): return denied
		var finding: Dictionary = ports["B3.vacancy"].call(actor,identity.term,vacant,req.get("observation",""))
		if finding.is_empty():
			var issuance: Dictionary = _authorized.get(req.get("issuance"),{})
			if issuance.get("scope")!=scope or issuance.get("status")!="committed": return denied
			for entry in issuance.rows:
				if entry.post!=vacant: continue
				if entry.kind=="release":
					finding = {"subject":entry.previous.actor,"post":vacant,"at":issuance.grant.cut[0],"issuance":issuance.id}
				elif entry.actor!="" and entry.until<=now:
					finding = {"subject":entry.actor,"post":vacant,"at":entry.until,"issuance":issuance.id}
		var member: Dictionary = ports["C2.term"].call(recipient)
		if finding.is_empty() or member.is_empty() or not req.get("until") is int or req.until<=now: return denied
		var message := Vault.identity()
		var sender := scope.duplicate()
		sender.document = message
		var expiry := mini(identity.until,mini(scope.until,req.until))
		var report: Dictionary = ports["B1.send"].call().call(sender,{"id":message,"kind":"appointment","channel":req.get("channel",""),"version":1,"until":expiry,
			"target":{"kind":"person","id":recipient},"parts":[JSON.stringify({"post":vacant,"unavailable":finding.subject,"at":finding.at})]})
		if report.get("status")!="accepted": return report
		_authorized[message] = {"id":message,"scope":scope,"at":now,"expires":expiry,"status":"brief","finding":finding,
			"rows":[{"post":vacant,"actor":recipient}],"required":{recipient:{"term":member.term,"attempt":report.attempt}}}
		return {"status":"submitted","document":message}
	if not req.get("changes") is Array or req.changes.is_empty() or not req.get("until") is int or req.until<=now: return denied
	var id := Vault.identity()
	var item := {"id":id,"scope":scope,"rows":[],"required":{},"status":"pending","at":now,"expires":mini(req.until,scope.until)}
	var seen := {}
	for change in req.changes:
		if not change is Dictionary or not positions.has(change.get("post")) or seen.has(change.post): return denied
		seen[change.post] = true
		var kind = change.get("kind")
		if kind not in ["appoint","acting","release","return","notice","transfer","joint","loan"]: return denied
		var previous: Dictionary = staff.current.call(change.post,now)
		if kind=="notice":
			if not req.get("channel") is String or not req.get("parts") is Array or req.parts.is_empty() or not req.parts.all(func(p): return p is String and p!=""): return denied
			if req.changes.size()!=1 or not manages(scope,change.post,now) or not change.get("actor") is String or change.actor==actor: return denied
			# A manager can address a conditional notice without a right to
			# query the remote roster. Only a returned receipt proves service.
			if previous.is_empty() or previous.known or previous.actor!=change.actor:
				return {"status":"submitted","document":id}
		elif change.get("previous","")!=previous.get("id",""): return denied
		var candidate = change.get("actor","")
		if not candidate is String or ((candidate=="")!=(kind=="release")): return denied
		var until = previous.until if kind=="notice" else change.get("until",0)
		if not until is int or candidate!="" and until<=now: return denied
		var term: int = ports["C2.term"].call(candidate).get("term",0) if candidate!="" else 0
		var row := {"post":change.post,"revision":staff.frontier.call(change.post).get("revision",0),"previous":previous,
			"actor":candidate,"term":term,"acting":kind=="acting","until":until,"known":true,"kind":kind,
			"return":kind=="return","notice":kind=="notice","handover":change.get("handover",{})}
		if kind=="acting":
			row.former = previous.get("original","") if previous.get("acting",false) else previous.get("actor",_cases.get(change.post,{}).get("original",staff.frontier.call(change.post).get("before",{}).get("actor","")))
		if not _valid(row,scope,now): return denied
		item.rows.append(row)
		if candidate!="": item.required[candidate] = {"term":term}
		if kind=="return": item.required[previous.actor] = {"term":previous.term}
	if not item.required.is_empty():
		if not req.get("channel") is String or not req.get("parts") is Array or req.parts.is_empty(): return denied
		if not req.parts.all(func(p): return p is String and p!=""): return denied
		item.parts = req.parts.duplicate()
		for row in item.rows:
			item.parts.append(JSON.stringify({"action":row.kind,"post":row.post,"actor":row.actor,"until":row.until,"replaces":row.previous.get("actor","")}))
		item.channel = req.channel
	_authorized[id] = item
	_waiting.append(id)
	return {"status":"submitted","document":id}

func permitted(document: String, actor: String, term: int, post: String) -> bool:
	var item: Dictionary = _authorized.get(document,{})
	return item.get("status") in ["brief","pending"] and item.required.get(actor,{}).get("term")==term and item.rows.size()==1 and item.rows[0].post==post and item.rows[0].actor==actor

func _dispatch(item: Dictionary, now: int) -> bool:
	var complete := true
	for actor in item.required:
		var person: Dictionary = item.required[actor]
		if ports["C2.term"].call(actor).get("term")!=person.term:
			item.status = "obsolete"
			return false
		if person.has("confirmed"): continue
		complete = false
		if person.has("attempt") and (person.has("proof") or not ports["B1.transmission"].call(person.attempt).get("failed",false)): continue
		var scope: Dictionary = item.scope.duplicate()
		scope.document = item.id
		var result: Dictionary = ports["B1.send"].call().call(scope,{"id":JSON.stringify([item.id,actor,person.get("attempt","")]),"kind":"appointment",
			"version":1,"channel":item.channel,"target":{"kind":"person","id":actor},"parts":item.parts,"until":item.expires})
		if result.status=="accepted": person.attempt = result.attempt
		elif result.status!="busy": item.status = "rejected"
	return complete

func explicit(cut: Dictionary) -> Array:
	var ready := []
	var touched := {}
	var upper := _waiting.duplicate()
	for id in upper:
		var item: Dictionary = _authorized[id]
		if cut.at>=item.expires or not item.rows.all(func(row): return _valid(row,item.scope,cut.at)):
			item.status = "obsolete"
		elif _dispatch(item,cut.at):
			ready.append(item)
			for row in item.rows:
				for address in [["post",row.post],["actor",row.actor],["actor",row.previous.get("actor","")]]:
					if address[1]!="": touched.get_or_add(address,{} )[id] = true
		if item.status!="pending":
			_waiting.erase(id)
		else: staff.due.call(item.expires,cut.at)
	var output := []
	for item in ready:
		_waiting.erase(item.id)
		if touched.values().any(func(group): return group.has(item.id) and group.size()>1):
			item.status = "conflict"
			continue
		output.append(_seal(item,cut))
	return output

func _seal(item: Dictionary, cut: Dictionary) -> Dictionary:
	item.grant = {"id":item.id,"cut":[cut.at,cut.seq],"rows":item.rows.duplicate(true)}
	item.status = "approved"
	return item.grant.duplicate(true)

func _can_reach(post: String, rule: Dictionary, now: int) -> Dictionary:
	var result := {"state":"unavailable","sources":[]}
	for supervisor in rule.supervisors:
		var issuer: Dictionary = staff.current.call(supervisor,now)
		if issuer.is_empty(): continue
		if not issuer.known or not issuer.fit:
			result.state = "unknown"
			continue
		if not manages(directory.holder.call(supervisor,now),post,now): continue
		var tried := false
		for actor in rule.documents:
			if ports["C2.term"].call(actor).is_empty(): continue
			tried = true
			var path: Dictionary = ports["B1.appointment_path"].call(actor,supervisor,rule.channels)
			result.sources.append({"via":actor,"supervisor":supervisor,"path":path})
			staff.due.call(path.next,now)
			if path.state=="available":
				result.state = "available"
				return result
			if path.state=="unknown": result.state = "unknown"
		if not tried: result.state = "unknown"
	return result

func _select(post: String, rule: Dictionary, cut: Dictionary) -> Dictionary:
	var now: int = cut.at
	var original: Dictionary = staff.current.call(post,now)
	var trigger: Dictionary = staff.frontier.call(post)
	var prior: Dictionary = trigger.get("before",{})
	if not original.is_empty() and (original.fit or not rule.get("allow_incapacity",false)):
		if not original.acting: _cases.erase(post)
		return {}
	var event: Dictionary = _cases.get(post,{})
	if event.is_empty() or event.revision!=trigger.get("revision",0):
		var continuing: bool = not event.is_empty() and (prior.get("source","") in event.get("grants",[]) or prior.get("acting",false))
		var former: String = original.get("actor",prior.get("actor",""))
		var at: int = trigger.get("at",0)
		var used: Array = event.used.duplicate() if continuing else []
		if former!="" and former not in used: used.append(former)
		event = {"revision":trigger.get("revision",0),"opened":at,"cursor":0,"used":used,"start":at,
			"subject":former,"tenure":original.get("id",prior.get("id","")),"original":event.original if continuing else former,"grants":event.grants.duplicate() if continuing else []}
		_cases[post] = event
	var deadline: int = event.opened+rule.get("wait_us",0)
	if now<deadline:
		staff.due.call(deadline,now)
		return {}
	var link := _can_reach(post,rule,now)
	_contact[post] = link
	if link.state!="unavailable": return {}
	var designated: Array = rule.get("designated",[])
	var candidate := ""
	var qualification := ""
	var intent := {}
	var options := []
	while event.cursor<designated.size():
		var actor: String = designated[event.cursor]
		var end: int = event.start+rule.response_us
		var response: Dictionary = _reply.get(post,{}).get(actor,{})
		var valid: Dictionary = staff.eligible.call(actor,post,now+rule.term_us) if staff.compatible.call(staff.held.call(actor,now)+[post]) else {}
		if actor not in event.used and not valid.is_empty():
			if response.get("term")!=valid.term or response.at<event.start or response.at>=end or response.observation.subject!=event.subject or response.observation.at<event.opened or response.basis.until<=now:
				if now<end:
					staff.due.call(end,now)
					return {}
			elif response.accept:
				candidate = actor
				intent = response.duplicate(true)
				break
			event.used.append(actor)
		event.cursor += 1
		event.start = mini(end,now)
	if candidate=="":
		for actor in rule.get("fallback",{}):
			if actor in event.used or not staff.compatible.call(staff.held.call(actor,now)+[post]): continue
			var row: Dictionary = rule.fallback[actor]
			var eligible: Dictionary = staff.eligible.call(actor,post,now+rule.term_us,row.qualification)
			if eligible.is_empty(): continue
			options.append({"actor":actor,"person":eligible.person,"order":row.order,"code":row.qualification})
		if options.is_empty(): return {}
		options.sort_custom(func(a,b): return a.order<b.order or a.order==b.order and a.person<b.person)
		candidate = options[0].actor
		qualification = options[0].code
	var subject: Dictionary = staff.eligible.call(candidate,post,now+rule.term_us,qualification)
	if subject.is_empty(): return {}
	var row := {"post":post,"previous":original,"actor":candidate,"term":subject.term,"revision":event.revision,
		"until":subject.until,"code":qualification,"known":false,"acting":true,"former":event.original}
	return {"priority":rule.get("priority",0),"row":row,"contact":link,"reply":intent}

func succession(cut: Dictionary) -> Array:
	var groups := {}
	for post in _rules:
		var proposed := _select(post,_rules[post],cut)
		if not proposed.is_empty(): groups.get_or_add(proposed.row.actor,[]).append(proposed)
	var grants := []
	for actor in groups:
		var options: Array = groups[actor]
		options.sort_custom(func(a,b): return a.priority>b.priority)
		var posts: Array = staff.held.call(actor,cut.at)
		var rows := []
		var origins := []
		for item in options:
			var post: String = item.row.post
			if not staff.compatible.call(posts+[post]): continue
			if options.any(func(other): return other.priority==item.priority and other.row.post!=post and not staff.compatible.call([post,other.row.post])): continue
			if not ports["D5.constraints"].call(post,item.row.previous,{},cut.at): continue
			posts.append(post)
			rows.append(item.row)
			origins.append({"link":item.contact,"reply":item.reply})
		if rows.is_empty(): continue
		var item := {"id":Vault.identity(),"rows":rows,"origins":origins,"at":cut.at}
		_authorized[item.id] = item
		grants.append(_seal(item,cut))
	return grants

func authorize(cut: Dictionary, phase: String, data: Dictionary) -> Array:
	match phase:
		"explicit": return explicit(cut)
		"succession": return succession(cut)
		"record":
			var item: Dictionary = _authorized[data.id]
			item.status = "committed" if data.outcome=="" else "conflict"
			if item.status=="committed":
				for row in item.rows:
					if row.get("notice",false): continue
					if not row.acting:
						if row.actor!="": _cases.erase(row.post)
						continue
					var original: String = row.get("former",row.previous.get("original","") if row.previous.get("acting",false) else row.previous.get("actor",""))
					var event: Dictionary = _cases.get_or_add(row.post,{"used":[],"grants":[],"original":original,"revision":-1,"cursor":0,"opened":cut.at,"start":cut.at})
					for actor in [original,row.actor]:
						if actor!="" and actor not in event.used: event.used.append(actor)
					event.grants.append(item.id)
	return []

func recorded(id: String, grant: Dictionary) -> bool:
	var item: Dictionary = _authorized.get(id,{})
	return item.get("status")=="committed" and item.grant==grant and item.rows==grant.rows

func capture() -> Dictionary:
	return {"cases":_cases,"requests":_requests,"authorized":_authorized,"reply":_reply,"waiting":_waiting}

func restore(data: Dictionary) -> bool:
	if not data.get("cases") is Dictionary or not data.get("requests") is Dictionary or not data.get("authorized") is Dictionary or not data.get("reply") is Dictionary or not data.get("waiting") is Array: return false
	_cases = data.cases
	_requests = data.requests
	_authorized = data.authorized
	_reply = data.reply
	_waiting = data.waiting
	for id in _waiting:
		if _authorized.get(id,{}).get("status")!="pending": return false
	for id in _authorized:
		var item: Dictionary = _authorized[id]
		if item.get("id")!=id or not item.get("rows") is Array or item.rows.is_empty(): return false
		if item.get("status")=="approved": return false
		if item.has("origins"):
			if item.origins.size()!=item.rows.size(): return false
			for n in item.rows.size():
				if item.origins[n].link.state!="unavailable" or not _rules.has(item.rows[n].post): return false
	return true

func _read_origin(receipt: Dictionary) -> bool:
	if receipt.is_empty(): return false
	return receipt==_obtain.call(receipt.reader,receipt.reader_term,{"handling":receipt.handling,"refs":receipt.refs},true)

func reconcile(point: Dictionary) -> String:
	for post in _cases:
		var event: Dictionary = _cases[post]
		if not _rules.has(post) or event.cursor<0 or event.cursor>_rules[post].get("designated",[]).size() or event.opened>event.start or event.start>point.at: return "designation_window"
		if event.original!="" and event.original not in event.used: return "lost_predecessor"
		for key in event.grants:
			var grant: Dictionary = _authorized.get(key,{})
			if grant.get("status")!="committed" or not grant.rows.any(func(row):return row.post==post and row.acting and row.actor in event.used): return "unproven_succession"
	for post in _reply:
		for actor in _reply[post]:
			var response: Dictionary = _reply[post][actor]
			if response.basis.reader_term!=response.term or not _observed(response.observation,actor,response.term,post): return "designation_observation"
			if response.at>point.at or response.basis.reader!=actor or not _read_origin(response.basis): return "designation_basis"
	for id in _authorized:
		var item: Dictionary = _authorized[id]
		if item.at>point.at: return "appointment_date"
		for n in item.get("origins",[]).size():
			var origin: Dictionary = item.origins[n]
			var nominee: Dictionary = item.rows[n]
			if not origin.reply.is_empty() and (not origin.reply.accept or origin.reply.basis.reader!=nominee.actor or origin.reply.term!=nominee.term or not _read_origin(origin.reply.basis) or not _observed(origin.reply.observation,nominee.actor,nominee.term,nominee.post)): return "missing_designation"
		for row in item.rows:
			if row.get("recognize",false) and (not _read_origin(row.receipt) or row.receipt.appointments.get(0,{}).get("authority")!=row.previous.id): return "missing_register"
		for actor in item.get("required",{}):
			var person: Dictionary = item.required[actor]
			if person.has("confirmed") and not person.has_all(["attempt","return_attempt","proof"]): return "missing_confirmation_path"
			if person.has("proof") and not person.has_all(["attempt","return_attempt"]): return "missing_appointment_path"
			if item.status=="brief" and (not person.has("attempt") or not _observed(item.finding)): return "missing_brief"
			if item.status=="committed" and not person.has("confirmed"): return "pending_appointment"
			for label in ["attempt","return_attempt"]:
				if not person.has(label): continue
				var sent: Dictionary = ports["B1.transmission"].call(person[label])
				var target: String = actor if label=="attempt" else item.scope.actor
				if sent.get("document")!=id or sent.target!={"kind":"person","id":target}: return "appointment_delivery"
				var proof: Dictionary = person.get("proof" if label=="attempt" else "confirmed",{})
				if person.has("proof" if label=="attempt" else "confirmed") and (proof.is_empty() or proof.document!=id or person[label] not in proof.attempts or proof.reader!=target or not _read_origin(proof)): return "appointment_receipt"
	return ""

func _observed(observation: Dictionary, actor := "", term_id := 0, post := "") -> bool:
	if post!="" and observation.get("post")!=post: return false
	if observation.has("notice"):
		var basis: Dictionary = observation.notice
		var letter: Dictionary = _authorized.get(basis.get("document"),{})
		var original := observation.duplicate(true)
		original.erase("notice")
		if letter.get("status")!="brief" or letter.finding!=original or basis.reader!=actor or basis.reader_term!=term_id: return false
		var intended: Dictionary = letter.required.get(actor,{})
		return intended.get("term")==term_id and intended.attempt in basis.attempts and _read_origin(basis)
	if observation.has("issuance"):
		# An issuer can cite its own register. The nominee needs a receipt.
		if actor!="": return false
		var issue: Dictionary = _authorized.get(observation.issuance,{})
		if issue.get("status")!="committed": return false
		for row in issue.rows:
			if row.post!=observation.post: continue
			if row.kind=="release": return observation.subject==row.previous.actor and observation.at==issue.grant.cut[0]
			return observation.subject==row.actor and observation.at==row.until
		return false
	if actor!="" and (observation.get("observer")!=actor or observation.get("term")!=term_id): return false
	return observation.has("observer") and ports["B3.vacancy"].call(observation.observer,observation.term,observation.post,observation.observation,true)==observation

func can_emit(document: String, attempt: String, now: int) -> bool:
	var item: Dictionary = _authorized.get(document,{})
	if item.get("status")=="brief":
		return item.expires>now and manages(item.scope,item.rows[0].post,now) and item.required[item.rows[0].actor].attempt==attempt
	return item.get("status")=="pending" and item.expires>now and item.required.values().any(func(row):return row.get("attempt")==attempt or row.get("return_attempt")==attempt) and item.rows.all(func(row):return _valid(row,item.scope,now))
