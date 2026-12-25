extends RefCounted
## D5. Published orders, effective duties and receipts have different timelines.
const Vault = preload("../runtime/vault.gd")
const Data = preload("../world/contract.gd")
const TERMS := ["goal","constraints","methods","risk","prohibited","advisory","replaces","allocation","condition","assignees","targets","delegable","release","review","named","secret","priority","report","stop_on_success"]
var subscriptions: Callable
var message_port: Callable
var _progress := {}
var membership: Callable
var terms: Callable
var send_status: Callable
var resend: Callable
var successor: Callable
var _cursor := 0
var _inbox := {}
var _dispatch_results := {}
var _initial_goals := {}
var _withdrawals := {}
var _agreements := {}
var _decisions := {}
var _segments := {}
var _files := {}
var law
var directory: Dictionary
var _send: Callable
var _time: Callable
var _history := {}
var _requests := {}
var _pending := {}
var _duties := {}
var _results := {}
var _index := {}
var _inherit: bool
var _events := []
var _limits := {}
var _notify: Callable
var clock
var _notify_scope: Callable
var _applied := {}

func bind_wake(notify: Callable) -> void:
	_notify = notify

func restrictions() -> Dictionary:
	return _limits.duplicate(true)
var _edition = preload("../runtime/edition.gd").new()

func install(authority, catalog, send: Callable, time: Callable, roles: Dictionary) -> String:
	directory = roles
	law = authority
	_send = send
	_time = time
	_inherit = catalog.rules.inherit_orders
	for row in catalog.missions:
		if not row.get("id") is String or _duties.has(row.id) or not catalog.posts.has(row.get("post")) or not row.get("until") is int or row.until<=row.get("since",0):
			return "D5/initial_duty"
		if row.has("allocation") and not valid_allocation(row.allocation,row.get("since",0),row.until): return "D5/allocation"
		if row.get("secret",false) and not directory.certified.call(row.post): return "D1/unit_scope"
		_duties[row.id] = {"post":row.post,"version":row.get("version",1),"since":row.get("since",0),"until":row.until,
			"phase":Vault.identity(),"authorized":row.get("secret",false),"secret":row.get("secret",false),"condition":row.get("condition",{}),"active":true,
			"allocation":row.get("allocation",{}).duplicate(true),"signed":false,"receiver":directory.opening_holder.call(row.post),"waiting":false,"post_owned":true,
			"segment":Vault.identity(),"goal":row.get("goal",""),"constraints":row.get("constraints",[]),
			"assignees":row.get("assignees",[]),"targets":row.get("targets",[]),"methods":row.get("methods",[]),"risk":row.get("risk",0),
			"delegable":row.get("delegable",false),"release":row.get("release",false),"initial":true,
			"review":row.get("review",[]),"channel":row.get("channel",""),"stop_on_success":row.get("stop_on_success",false)}
		for field in TERMS:
			if row.has(field): _duties[row.id][field] = row[field]
		if row.get("receipt","held")=="pending" or _duties[row.id].receiver.is_empty():
			_duties[row.id].waiting = true
			_duties[row.id].receiver = {}
			_duties[row.id].secret = false
		_initial_goals[row.id] = _duties[row.id].duplicate(true)
	return ""

static func _identity(holder: Dictionary) -> Dictionary:
	return {} if holder.is_empty() else {"actor":holder.actor,"term":holder.term}

func _log(id: String, event: String, cut: Dictionary) -> void:
	var item: Dictionary = _duties[id]
	item.changed = cut.at
	_events.append({"order":id,"at":cut.at,"seq":cut.seq,"event":event,"duty":item.duplicate(true)})
	if _notify.is_valid(): _notify.call()

func _parent(input: Dictionary, scope: Dictionary, now: int) -> Dictionary:
	if not input.has("parent"): return {}
	var ref: Dictionary = input.parent
	var duty: Dictionary = _duties.get(ref.get("id"),{})
	if duty.get("version")!=ref.get("version") or duty.get("segment")!=ref.get("segment"): return {}
	if duty.is_empty() or _holder(duty,now)!=scope: return {}
	return duty

func _valid(input: Dictionary, now: int) -> bool:
	if not Data.plain(input) or not input.get("id") is String or input.id=="" or not input.get("version") is int: return false
	if not input.get("target") is Dictionary or input.target.get("kind") not in ["person","post"] or not input.target.get("id") is String: return false
	if not input.get("until") is int or input.until<=now or not input.get("channel") is String: return false
	if not input.get("parts") is Array or input.parts.is_empty() or not input.parts.all(func(t):return t is String and t.strip_edges()!=""): return false
	if input.get("kind") in ["report","request","retell","reply","correction"]: return true
	if input.get("kind") not in ["order","amend","cancel"] or not input.get("order") is String or input.order.is_empty(): return false
	if input.kind!="cancel" and (not input.get("goal") is String or input.goal==""): return false
	if input.get("resend",false): return input.kind in ["order","amend","cancel"]
	if input.has("allocation") and not valid_allocation(input.allocation,now,input.until): return false
	for field in ["constraints","methods","assignees","targets","prohibited","advisory"]:
		if not input.get(field,[]) is Array or not input.get(field,[]).all(func(v):return v is String): return false
	if not input.get("review",[]) is Array or not input.get("review",[]).all(func(t):return t is int and t>now and t<input.until): return false
	return input.get("condition",{}) is Dictionary and input.get("parent",{}) is Dictionary and input.get("constraints") is Array

func enqueue(actor: Dictionary, operation: String, payload: Dictionary) -> Dictionary:
	if actor.is_empty() or not Data.plain(payload): return {"status":"unavailable"}
	var key := JSON.stringify([actor.actor,actor.term,operation,payload.get("id",payload.get("handling","")),payload.get("target"),payload.get("version",payload.get("revision")),payload.get("segment"),payload.get("op"),payload.get("request")])
	var row := {"operation":operation,"actor":actor.duplicate(true),"input":payload.duplicate(true)}
	if _dispatch_results.has(key):
		var past: Dictionary = _dispatch_results[key]
		return past.result.duplicate(true) if past.input==payload else {"status":"conflict"}
	if _inbox.has(key) and _inbox[key]!=row: return {"status":"conflict"}
	_inbox[key] = row
	successor.call(true)
	return {"status":"submitted","ticket":key}

func result(identity: Dictionary, key: String) -> Dictionary:
	if identity.is_empty(): return {}
	var row: Dictionary = _dispatch_results.get(key,{})
	if row.get("person")!=_identity(identity): return {}
	return row.result.duplicate(true)

func _apply_inputs(cut: Dictionary) -> void:
	var batch := _inbox
	_inbox = {}
	var changes := {}
	var contested := {}
	for row in batch.values():
		var data: Dictionary = row.input
		var address := ""
		if row.operation=="publish" and data.has("order"):
			address = JSON.stringify([row.actor.post,data.order,data.target])
		elif row.operation in ["open","covert"]:
			address = JSON.stringify([data.id,data.segment,"phase"])
		if address=="" or data.get("resend",false): continue
		if changes.has(address) and changes[address]!=row:
			contested[address] = true
		changes[address] = row.duplicate(true)
		row.conflict = address
	for key in batch:
		var row: Dictionary = batch[key]
		var data: Dictionary = row.input
		var identity: Dictionary = row.actor
		var outcome := {"status":"obsolete"}
		if contested.has(row.get("conflict")): outcome.status = "conflict"
		elif law.confirm.call(identity) and mini(identity.until,identity.get("credential_until",identity.until))>cut.at:
			match row.operation:
				"publish":
					var issuer: Dictionary = identity.duplicate()
					issuer.erase("known")
					issuer.erase("credential_until")
					outcome = publish(issuer,data,identity.get("known",[]))
				"process": outcome = process(identity,data.handling)
				"promise": outcome = promise(identity,data)
				_: outcome = conduct(identity,data.id,data.version,data.segment,row.operation)
		if outcome.status=="busy": _inbox[key] = row
		else: _dispatch_results[key] = {"person":_identity(identity),"input":data,"result":outcome}

func publish(scope: Dictionary, request: Dictionary, known := []) -> Dictionary:
	var now: int = _time.call().at
	var denied := {"status":"unavailable"}
	if scope.is_empty() or not _valid(request,now): return {"status":"invalid_request"}
	var key := JSON.stringify([scope.actor,scope.term,request.id,request.target])
	if _requests.has(key):
		var old: Dictionary = _requests[key]
		return old.reply.duplicate(true) if old.message==request else {"status":"conflict"}
	var input := request.duplicate(true)
	var chat: bool = input.kind in ["report","request","retell","reply","correction"]
	var id: String = "" if chat else JSON.stringify([scope.post,input.order,input.target.kind,input.target.id])
	if not chat:
		if input.get("initial",false):
			var mission: Dictionary = _initial_goals.get(input.order,{})
			if mission.is_empty() or input.target!={"kind":"post","id":mission.post} or input.kind not in ["amend","cancel"]: return denied
			input.replaces = input.order
		input.label = input.order
		input.order = id
	var history: Array = _history.get(id,[])
	var prior: Dictionary = {} if history.is_empty() else history.back()
	if input.has("replaces") and not input.get("initial",false): return denied
	if input.has("replaces") and request.get("resend",false) and prior.get("input",{}).has("initial_version"):
		input.initial_version = prior.input.initial_version
		input.version = prior.input.version
	elif input.has("replaces") and prior.is_empty():
		var original: Dictionary = _duties[input.replaces]
		if not original.active or original.until<=now or input.get("previous_version")!=original.version: return denied
		input.initial_version = original.version
		input.version = 1
	var parent := _parent(input,scope,now)
	if input.has("parent") and parent.is_empty(): return denied
	if not prior.is_empty() and prior.get("parent",{})!=input.get("parent",{}): return denied
	if request.get("resend",false):
		if prior.is_empty() or prior.sender!=scope or prior.closed or prior.attempt=="": return denied
		input.erase("resend")
		input.id = prior.input.id
		if input!=prior.input or not _valid(input,prior.at): return {"status":"conflict"}
		var again: Dictionary = resend.call(scope,prior.attempt)
		if again.status!="accepted": return again
		prior.attempts.append(again.attempt)
		_index[again.attempt] = prior.address
		_requests[key] = {"message":request.duplicate(true),"reply":{"status":"submitted"}}
		return {"status":"submitted"}
	if not prior.is_empty() and prior.closed or prior.is_empty() and _duties.has(id): return denied
	var permitted: bool = law.approves.call(scope,input,prior,now,parent)
	law.audit.call(scope,input,permitted,now)
	if not permitted: return law.reject.call(scope,input,now)
	var reply := {}
	if chat:
		var basic := {}
		for field in ["kind","id","target","channel","version","parts","until","reference","previous"]:
			if input.has(field): basic[field] = input[field]
		reply = _send.call(scope,basic)
		if reply.status=="accepted": reply = {"status":"submitted"}
	else:
		var error: String = law.condition.call(scope,input,known,now)
		if error!="": return {"status":error}
		if input.has("parent"):
			var cursor: Dictionary = input.parent
			while not cursor.is_empty():
				if cursor.id==id: return denied
				cursor = _duties.get(cursor.id,{}).get("parent",{})
		_record(scope,input,prior,now)
		reply = {"status":"published","order":input.label,"responsibility":id,"version":input.version}
		_dispatch(now)
	if reply.status!="busy": _requests[key] = {"message":request.duplicate(true),"reply":reply.duplicate(true)}
	successor.call(true)
	_notify.call()
	return reply

func _record(scope: Dictionary, input: Dictionary, prior: Dictionary, now: int, withdrawal := "") -> void:
	var id: String = input.order
	var message := {"id":Vault.identity(),"order":id,"kind":input.kind,"version":input.version,
		"target":input.target.duplicate(),"until":input.until,"parts":input.parts.duplicate(),"channel":input.channel,
		"constraints":input.constraints.duplicate(),"named":input.get("named",""),"secret":input.get("secret",false)}
	var recipient: Dictionary = directory.holder.call(input.target.id,now) if input.target.kind=="post" else {}
	var record := {"address":[id,input.version],"input":input,"message":message,"sender":scope.duplicate(),
		"post_owned":input.get("post_owned",false),"prior":prior.get("message",{}).get("version",0),
		"at":now,"named_term":recipient.get("term",0) if recipient.get("actor")==message.named else 0,
		"condition":input.get("condition",{}),"allocation":input.get("allocation",{}),"goal":input.get("goal",""),
		"delegable":input.get("delegable",false),"feedback":[],"attempt":"","attempts":[],"closed":false}
	for key in ["parent","risk","methods","assignees","targets","review","priority","prohibited","advisory","release","report","stop_on_success"]:
		if input.has(key): record[key] = input[key]
	if withdrawal!="": record.withdrawal = withdrawal
	if not prior.is_empty():
		prior.closed = true
		_pending.erase(prior.message.id)
		if prior.attempt!="": message.previous = prior.attempt
	# The actual medium must contain the restrictions the receiver will be held to.
	var terms := {"order":id,"version":input.version,"kind":input.kind,"target":input.target,"until":input.until}
	for key in TERMS:
		if input.has(key): terms[key] = input[key]
	message.parts.append(JSON.stringify(terms))
	_history.get_or_add(id,[]).append(record)
	_pending[message.id] = record.address

func _at(address: Array) -> Dictionary:
	return _history[address[0]][address[1]-1]

func _dispatch(now: int) -> void:
	for key in _pending.keys():
		var row := _at(_pending[key])
		if row.message.until<=now:
			row.closed = true
			_pending.erase(key)
			continue
		if directory.holder.call(row.sender.post,now)!=row.sender:
			if row.has("withdrawal"):
				var next: Dictionary = directory.holder.call(row.sender.post,now)
				if not law.retraction.call(next,_at([row.message.order,row.prior]),now): continue
				row.sender = next
			else:
				row.closed = true
				_pending.erase(key)
				continue
		var signed: Dictionary = row.sender.duplicate()
		signed.issuance = row.message.id
		var result: Dictionary = _send.call(signed,row.message)
		if result.status=="busy": continue
		if result.status=="accepted":
			row.attempt = result.attempt
			row.attempts.append(result.attempt)
			_index[result.attempt] = row.address
		elif row.has("withdrawal"): continue
		else:
			row.closed = true
			law.reject.call(row.sender,row.message,now)
		_pending.erase(key)

func emit(issuance: String, attempt: String, now: int) -> bool:
	if not _index.has(attempt): return false
	var row := _at(_index[attempt])
	return not row.closed and row.message.id==issuance and now<row.message.until and directory.holder.call(row.sender.post,now)==row.sender

func _locate(attempts: Array, file: String) -> Dictionary:
	if file!="": return _files.get(file,{})
	if attempts.is_empty() or not _index.has(attempts.front()): return {}
	var row := _at(_index[attempts.front()])
	if not attempts.all(func(a):return a in row.attempts): return {}
	var duty: Dictionary = _duties.get(row.address[0],{})
	if duty.get("version")==row.address[1] and duty.get("waiting",false) and duty.active and duty.post_owned:
		var handoff: Dictionary = row.duplicate()
		handoff.transferable = true
		return handoff
	return row

func process(identity: Dictionary, handling: String) -> Dictionary:
	if identity.is_empty() or handling=="": return {"status":"unavailable"}
	var proof: Dictionary = law.process.call(identity.actor,identity.term,{"handling":handling},_locate)
	if proof.is_empty(): return {"status":"unavailable"}
	var result := _accept(proof,_time.call())
	successor.call(true)
	return {"status":result}

func _accept(receipt: Dictionary, cut: Dictionary) -> String:
	var id: String = receipt.address[0]
	var version: int = receipt.address[1]
	var old: Dictionary = _duties.get(id,{})
	var receiver := _identity(receipt)
	if not old.is_empty():
		if old.version>version or old.version==version and not old.active: return "superseded"
		if old.version==version and old.receiver==receiver: return "accepted"
		if old.version==version and not old.get("waiting",false): return "unavailable"
	if receipt.has("file"):
		if old.get("version")!=version or old.until<=cut.at or not old.waiting or _identity(directory.holder.call(old.post,cut.at))!=receiver: return "unavailable"
		_resume(id,receiver,receipt,cut)
		return "accepted"
	var row := _at(receipt.address)
	if row.input.has("replaces"):
		var replaced: String = row.input.replaces
		var original: Dictionary = _duties[replaced]
		if original.active:
			_close_segment(replaced,cut,"replaced")
			_retract_children(replaced,original,cut)
	var msg: Dictionary = row.message
	if old.get("version")==version:
		_resume(id,receiver,receipt,cut)
		return "accepted"
	if not old.is_empty():
		_close_segment(id,cut,"superseded")
		_retract_children(id,old,cut)
	var member: bool = msg.target.kind=="person"
	var duty := {"version":version,"post":row.sender.post if member else msg.target.id,"member":member,
		"segment":Vault.identity(),"since":cut.at,"until":msg.until,"receiver":receiver,"receipt":receipt,
		"post_owned":not member and msg.named=="","phase":Vault.identity(),"secret":false,"authorized":msg.secret,
		"condition":row.condition,"goal":row.goal,"constraints":msg.constraints,"allocation":row.allocation,
		"active":msg.kind!="cancel","signed":false,"channel":msg.channel}
	if not duty.active: duty.ended_seq = cut.seq
	for field in ["parent","methods","assignees","targets","review","priority","prohibited","advisory","release","risk","delegable","report","stop_on_success"]:
		if row.has(field): duty[field] = row[field]
	_duties[id] = duty
	_log(id,"processed",cut)
	return "accepted"

func _resume(id: String, receiver: Dictionary, receipt: Dictionary, cut: Dictionary) -> void:
	var duty: Dictionary = _duties[id]
	duty.segment_since = cut.at
	duty.waiting = false
	duty.receiver = receiver
	duty.segment = Vault.identity()
	duty.signed = false
	duty.erase("signed_seq")
	duty.receipt = receipt
	duty.secret = false
	duty.phase = Vault.identity()
	_log(id,"handover",cut)

func reply(attempt: String, actor: String, term: int, report: Dictionary, now: int) -> void:
	if not _index.has(attempt): return
	var address: Array = _index[attempt]
	var record: Dictionary = _history[address[0]][address[1]-1]
	if record.sender.actor!=actor or record.sender.term!=term: return
	var item := {"arrived":now,"event":report.event,"at":report.get("at",now)}
	if report.event=="assessment":
		var basis: Dictionary = report.assessment
		var duty: Dictionary = _duties.get(address[0],{})
		if not duty.is_empty() and duty.segment!=basis.segment: duty = _segments.get(basis.segment,{}).get("duty",{})
		if duty.get("version")!=address[1] or basis.id!=address[0] or not record.get("report",false): return
		item.assessment = basis.duplicate(true)
	for field in ["device","text","version","part","until","guard"]:
		if report.has(field): item[field] = report[field]
	if not record.feedback.has(item): record.feedback.append(item)

func _close_segment(id: String, cut: Dictionary, reason: String) -> void:
	var duty: Dictionary = _duties[id]
	if not duty.active: return
	duty.active = false
	duty.ended_seq = cut.seq
	duty.end_at = cut.at
	duty.end_reason = reason
	duty.secret = false
	_log(id,reason,cut)
	if not duty.get("waiting",false) and not duty.receiver.is_empty():
		_segments[duty.segment] = {"id":id,"duty":duty.duplicate(true)}

func _retract_children(id: String, previous: Dictionary, cut: Dictionary) -> void:
	for child in _history:
		var row: Dictionary = _history[child].back()
		var parent: Dictionary = row.get("parent",{})
		if parent.get("id")!=id or parent.version!=previous.version : continue
		var extent: int = cut.at
		var version := 0
		for issued in _history[child]:
			if issued.has("withdrawal") or issued.get("parent")!=parent: continue
			issued.closed = true
			_pending.erase(issued.message.id)
			if issued.message.kind=="cancel" or issued.message.until<=extent: continue
			if not issued.attempts.any(func(attempt):return send_status.call(attempt).get("sent",0)>0): continue
			extent = issued.message.until
			version = issued.message.version
		if version==0: continue
		_withdrawals[child] = {"parent":parent,"version":version,"at":cut.at,"until":extent}

func _withdraw(cut: Dictionary) -> void:
	for id in _withdrawals.keys():
		var obligation: Dictionary = _withdrawals[id]
		if obligation.until<=cut.at:
			_withdrawals.erase(id)
			continue
		var prior := _at([id,obligation.version])
		var issuer: Dictionary = directory.holder.call(prior.sender.post,cut.at)
		if not law.retraction.call(issuer,prior,cut.at): continue
		var last: Dictionary = _history[id].back()
		if last.has("withdrawal"):
			if last.attempts.any(func(a):return send_status.call(a).get("complete",false)):
				_withdrawals.erase(id)
				continue
			if _pending.has(last.message.id): continue
			if issuer==last.sender and not last.attempts.is_empty():
				if not send_status.call(last.attempts.back()).get("failed",false): continue
				var retry: Dictionary = resend.call(issuer,last.attempts.back())
				if retry.get("status")=="accepted":
					last.attempts.append(retry.attempt)
					_index[retry.attempt] = last.address
				continue
			last.closed = true
		var msg: Dictionary = prior.message
		var cancel := {"id":Vault.identity(),"kind":"cancel","target":msg.target,"channel":msg.channel,"until":msg.until,
			"constraints":[],"order":id,"version":last.message.version+1,"parts":["撤销原分工 "+id],"parent":prior.parent,
			"named":msg.named,"previous_version":last.message.version}
		_record(issuer,cancel,last,cut.at,id)

func constraints(post: String, current: Dictionary, proposal: Dictionary, now: int) -> bool:
	if current.is_empty(): return true
	for id in _duties:
		var duty: Dictionary = _duties[id]
		if not duty.active or duty.until<=now or duty.post!=post or duty.get("member",false): continue
		if duty.receiver.get("actor")!=current.actor: continue
		if duty.post_owned: continue
		var instruction: Dictionary = proposal.get(id,{})
		if instruction.get("action")!="unassign" or instruction.get("version")!=duty.version: return false
		if instruction.get("segment",duty.segment)!=duty.segment: return false
	return true

func handover(post: String, actor: String, term: int, now: int, issue := true) -> Array:
	if _identity(directory.holder.call(post,now))!={"actor":actor,"term":term}: return []
	var result := []
	for id in _duties:
		var duty: Dictionary = _duties[id]
		if duty.post!=post or not duty.active or not duty.get("waiting",false) or duty.until<=now: continue
		result.append({"pending":true,"reference":duty.segment,"post":post,"until":duty.until})
		# A dynamic order remains with its B1 custodian. Only a mission
		# supplied at deployment has an independent C2 original.
		if not issue or not duty.get("initial",false) or duty.channel=="": continue
		var file := JSON.stringify(["handover",id,duty.segment])
		if _files.has(file): continue
		var body := {"order":id,"version":duty.version,"post":post,"since":duty.since,"until":duty.until}
		for field in TERMS:
			if _initial_goals[id].has(field): body[field] = _initial_goals[id][field]
		body.secret = duty.authorized
		result.append({"id":file,"kind":"handover","post":post,"version":duty.version,"channel":duty.channel,
			"until":duty.until,"parts":[JSON.stringify(body)]})
		_files[file] = {"handover":file,"post":post,"address":[id,duty.version]}
	return result

func _transfer(cut: Dictionary) -> void:
	var edges: Array = terms.call(_cursor)
	_cursor += edges.size()
	var changed := {}
	for edge in edges:
		if edge.before.get("id")!=edge.after.get("id") and not edge.before.is_empty(): changed[edge.post] = true
	for id in _duties:
		var duty: Dictionary = _duties[id]
		if not duty.active: continue
		if duty.until<=cut.at:
			_close_segment(id,cut,"deadline")
			continue
		if duty.get("waiting",false): continue
		var owner: Dictionary = duty.receiver
		if duty.get("member",false):
			var person: Dictionary = membership.call(owner.actor,duty.post,cut.at)
			if person.is_empty(): _close_segment(id,cut,"unassigned")
			elif person.term!=owner.term:
				duty.receiver = _identity(person)
				_log(id,"membership",cut)
			continue
		var held: Dictionary = directory.mandate.call(duty.post,cut.at)
		if not owner.is_empty() and held.get("actor")==owner.actor and held.known and not changed.has(duty.post):
			if owner.term!=held.term:
				duty.receiver = _identity(held)
				_log(id,"retained",cut)
			continue
		if not duty.post_owned:
			_close_segment(id,cut,"unassigned")
			_retract_children(id,duty,cut)
			continue
		_segments[duty.segment] = {"id":id,"duty":duty.duplicate(true),"end_at":cut.at,"ended_seq":cut.seq}
		duty.waiting = true
		duty.receiver = {}
		duty.secret = false
		duty.signed = false
		duty.erase("signed_seq")
		_log(id,"pending",cut)
		successor.call(true)

func sent(scope: Dictionary) -> Array:
	var result := []
	if scope.is_empty(): return result
	for history in _history.values():
		for row in history:
			if row.sender==scope or (_inherit and row.post_owned and row.sender.post==scope.post):
				var published: Dictionary = row.input.duplicate(true)
				published.order = published.get("label",published.order)
				for field in ["label","initial_version","replaces"]: published.erase(field)
				result.append({"input":published,"at":row.at,"version":row.message.version,"responsibility":row.message.order})
	return result

func mine(identity: Dictionary) -> Array:
	if identity.is_empty(): return []
	var at: int = _time.call().at
	var mine_now := []
	for id in _duties:
		var duty: Dictionary = _duties[id]
		if _identity(_holder(duty,at))!=_identity(identity): continue
		var view := {"order":id}
		if _history.has(id): view.parts = _at([id,duty.version]).input.parts.duplicate()
		for field in ["segment","version","goal","since","until","signed","secret","authorized","constraints","methods","assignees","targets","prohibited","advisory","review","priority","delegable","condition","allocation","risk","release","review_due","report","stop_on_success"]:
			if duty.has(field): view[field] = duty[field]
		mine_now.append(view.duplicate(true))
	for chain in _agreements.values():
		var row := _last_personal(chain,identity.actor)
		if row.is_empty(): continue
		var local: Dictionary = row.local.get(identity.actor,{})
		if local.get("term")!=identity.term: continue
		mine_now.append({"promise":row.id,"revision":row.revision,"terms":row.terms.duplicate(true),"until":row.until,"state":local.state})
	return mine_now

func conduct(grant: Dictionary, id: String, version: int, segment: String, op: String) -> Dictionary:
	var cut: Dictionary = _time.call()
	var duty: Dictionary = _duties.get(id,{})
	if grant.is_empty() or duty.get("version")!=version or duty.segment!=segment or _identity(_holder(duty,cut.at))!=_identity(grant): return {"status":"unavailable"}
	if op=="sign":
		if duty.signed: return {"status":"accepted"}
		duty.signed = true
		duty.signed_seq = cut.seq
	else:
		if not law.phase.call(duty,op): return {"status":"unavailable"}
		if op=="release":
			_close_segment(id,cut,"released")
			_retract_children(id,duty,cut)
			successor.call(true)
			return {"status":"accepted"}
		if duty.secret==(op=="covert"): return {"status":"accepted"}
		duty.phase_start = cut.at
		duty.secret = op=="covert"
		duty.phase = Vault.identity()
	_log(id,op,cut)
	successor.call(true)
	return {"status":"accepted"}

func qualifications(duty: Dictionary, seq: int) -> Dictionary:
	var id: String = duty.get("origin_id","")
	if id=="":
		for key in _duties:
			if _duties[key].segment==duty.segment:
				id = key
				break
	var original: Dictionary = _initial_goals.get(id,{})
	for event in _events:
		if event.order==id and event.get("seq",0)<seq: original = event.duty
	var same: bool = original.get("version")==duty.version
	var assigned: bool = same and original.active and not original.get("waiting",false) and not original.receiver.is_empty()
	var responsible: bool = duty.condition.get("signature",false) or duty.condition.get("responsibility",false)
	return {"active":assigned if responsible else same and (original.active or original.get("initial",false)),
		"signed":assigned and original.signed and original.get("signed_seq",seq)<seq,
		"segment":original.get("segment","")}

func update(now: int) -> Dictionary:
	var due := -1
	var hidden := {}
	for pending in _pending.values():
		var until: int = _history[pending[0]][pending[1]-1].message.until
		if until>now and (due<0 or until<due): due = until
	for id in _duties:
		var duty: Dictionary = _duties[id]
		for edge in [duty.since,duty.until]:
			if edge>now and (due<0 or edge<due): due = edge
		if duty.get("waiting",false) or not duty.active or duty.since>now or now>=duty.until: continue
		if not duty.receiver.is_empty():
			var holder: Dictionary = directory.holder.call(duty.post,now)
			if holder.get("actor")!=duty.receiver.actor or holder.term!=duty.receiver.term: continue
		if duty.secret and directory.certified.call(duty.post):
			for actor in directory.formation.call(duty.post,now):
				hidden.get_or_add(actor,{})[duty.phase] = duty.get("phase_start",duty.since)
	_limits = hidden
	var evaluation := _duties.duplicate(true)
	for id in evaluation:
		var task: Dictionary = evaluation[id]
		task.origin_id = id
		if task.get("report",false) and _history.has(id):
			var issued := _at([id,task.version])
			task.report_target = {"kind":"person","id":issued.sender.actor}
			task.attempt = issued.attempt
		var responsible: bool = task.condition.get("signature",false) or task.condition.get("responsibility",false)
		var through_deadline: bool = task.get("end_reason")=="deadline" and task.until==now
		task.assigned = (task.active or through_deadline) and not task.get("waiting",false) and not task.receiver.is_empty()
		task.suspended = responsible and not task.assigned
		task.active = task.active or through_deadline or task.get("initial",false)
	return {"due":due,"duties":evaluation}

func conclusions(values: Dictionary) -> void:
	_results.merge(values.duplicate(true),true)
	_settle_promises(_time.call().at,true)
	for id in values:
		var duty: Dictionary = _duties[id]
		if duty.active and duty.get("stop_on_success",false) and values[id].met and values[id].closed and values[id].segment==duty.segment:
			var cut: Dictionary = _time.call()
			_close_segment(id,cut,"fulfilled")
			_retract_children(id,duty,cut)
			successor.call(true)

	_share(_time.call().at)

func _summary(row: Dictionary, at: int) -> Dictionary:
	var entries := []
	var until: int = row.until
	var ids := _duties.keys()
	ids.sort()
	for id in ids:
		var duty: Dictionary = _duties[id]
		if duty.secret or _identity(_holder(duty,at))!={"actor":row.actor,"term":row.term}: continue
		if not law.contact.call(row,row.target,row.channel,at): continue
		if not row.get("orders",[]).is_empty() and id not in row.orders: continue
		if row.target.kind!="post": continue
		var label: String = id
		if _history.has(id):
			var source: Dictionary = _history[id][duty.version-1]
			if source.sender.post!=row.target.id: continue
			label = source.input.get("label",id)
		elif id not in row.get("orders",[]): continue
		var notice := {"order":label,"version":duty.version,"signed":duty.signed,"changed":duty.get("changed",duty.since)}
		if row.precision=="reported":
			notice.segment = duty.segment
			var conclusion: Dictionary = _results.get(id,{})
			if duty.get("report",false) and conclusion.get("segment")==duty.segment:
				notice.progress = {"revision":conclusion.revision,"met":conclusion.met,"at":conclusion.at}
		entries.append(notice)
		until = mini(until,duty.until)
	return {"value":entries,"until":until}

func progress_valid(sample: Dictionary, now: int) -> bool:
	var current: Dictionary = _progress.get(sample.get("subscription"),{})
	if current.is_empty() or current.scope.revoked or current.sample!=sample or sample.until<=now: return false
	return _summary(current.scope,now).value==sample.value

func _share(now: int) -> void:
	var active := {}
	for row in subscriptions.call():
		if row.revoked or row.until<=now or row.since>now: continue
		var summary := _summary(row,now)
		if summary.value.is_empty(): continue
		active[row.id] = true
		var prior: Dictionary = _progress.get(row.id,{})
		if prior.get("scope")!=row or prior.sample.value!=summary.value or prior.sample.until!=summary.until:
			var version: int = prior.get("sample",{}).get("version",0)+1
			var packet := {"id":Vault.identity(),"actor":row.actor,"term":row.term,"subscription":row.id,"at":now,
				"precision":row.precision,"field":"progress","version":version,"generation":row.generation,
				"until":summary.until,"value":summary.value}
			prior = {"scope":row,"sample":packet,"submitted":false}
			_progress[row.id] = prior
		if not prior.submitted:
			var channel = message_port.call().call(prior.sample,1)
			if channel!=null: prior.submitted = channel.request("sample",prior.sample).status=="accepted"
	for id in _progress:
		if not active.has(id): _progress[id].scope.revoked = true

func board(scope: Dictionary, now: int, valid: Callable) -> Dictionary:
	var output := {}
	if not scope.is_empty():
		for id in _history:
			for row in _history[id]:
				if row.sender!=scope and not (row.post_owned and _inherit and row.sender.post==scope.post): continue
				var item: Dictionary = row.message.duplicate(true)
				for key in ["previous","id"]: item.erase(key)
				item.order = row.input.get("label",id)
				item.at = row.at
				item.prior = row.prior
				item.feedback = []
				for report in row.feedback:
					if report.has("text") and (scope!=row.sender or not valid.call(report,now)): continue
					var shown: Dictionary = report.duplicate()
					shown.erase("guard")
					item.feedback.append(shown)
				output[JSON.stringify([id,item.version])] = item
	_edition.publish(scope,output)
	return _edition.port()

func close() -> void:
	_notify_scope = Callable()
	_notify = Callable()
	_send = Callable()
	_time = Callable()
	law = null

func capture() -> Dictionary:
	return {"initial":_initial_goals,"inbox":_inbox,"dispatch_results":_dispatch_results,"progress":_progress,"cursor":_cursor,"withdrawals":_withdrawals,"agreements":_agreements,"decisions":_decisions,"segments":_segments,"files":_files,"orders":_history,"duties":_duties,"attempts":_index,"requests":_requests,"pending":_pending,
		"limits":_limits,"results":_results,"events":_events,"edition":_edition.capture()}

func restore(state: Dictionary) -> bool:
	for key in capture():
		if typeof(state.get(key))!=typeof(capture()[key]): return false
	if not state.get("events") is Array or not _edition.restore(state.edition): return false
	if not state.get("legacy",false):
		if state.initial.size()!=_initial_goals.size(): return false
		for id in _initial_goals:
			var frozen: Dictionary = _initial_goals[id]
			var seed: Dictionary = state.initial.get(id,{})
			for field in frozen:
				if field not in ["phase","segment","receiver","waiting","secret"] and seed.get(field)!=frozen[field]: return false
			if not seed.has_all(["phase","segment","receiver","secret"]): return false
			if seed.receiver!=frozen.receiver or seed.get("waiting",false)!=frozen.waiting or seed.secret!=frozen.secret: return false
		_initial_goals = state.initial
	_progress = state.progress
	_inbox = state.inbox
	_dispatch_results = state.dispatch_results
	_cursor = state.cursor
	_withdrawals = state.withdrawals
	_segments = state.segments
	_agreements = state.agreements
	_decisions = state.decisions
	_files = state.files
	_history = state.orders
	_duties = state.duties
	_index = state.attempts
	_requests = state.requests
	_pending = state.pending
	_limits = state.limits
	_results = state.results
	_events = state.events
	for id in _duties:
		var duty: Dictionary = _duties[id]
		if state.get("legacy",false) and _initial_goals.has(id):
			var seed: Dictionary = _initial_goals[id]
			seed.segment = duty.segment
			var snapshots := [duty]
			for event in _events:
				if event.order==id: snapshots.append(event.duty)
			for row in snapshots:
				for field in ["channel","methods","goal","constraints","targets","delegable","release","review"]:
					row[field] = seed[field]
				if row.receiver.is_empty(): row.receiver = seed.receiver.duplicate()
		if _history.has(id):
			if duty.version<1 or duty.version>_history[id].size(): return false
			var record: Dictionary = _history[id][duty.version-1]
			if record.attempt=="" or duty.get("allocation",{})!=record.get("allocation",{}): return false
	for id in _history:
		var v := 0
		for record in _history[id]:
			v += 1
			if record.message.version!=v or record.message.order!=id or (record.attempt!="" and _index.get(record.attempt)!=[id,v]): return false
	return true

static func valid_allocation(item, at: int, until: int) -> bool:
	if not item is Dictionary or not item.get("until") is int or item.until<=at or item.until>until: return false
	if item.has("work")==item.has("actor"): return false
	for key in ["resource","use","work" if item.has("work") else "actor"]:
		if not item.get(key) is String or item[key].is_empty(): return false
	return true

func _holder(duty: Dictionary, now: int) -> Dictionary:
	if not duty.active or duty.get("waiting",false) or now<duty.since or now>=duty.until or duty.receiver.is_empty(): return {}
	if duty.get("member",false):
		var member: Dictionary = membership.call(duty.receiver.actor,duty.post,now)
		return member if _identity(member)==duty.receiver else {}
	var who: Dictionary = directory.holder.call(duty.post,now)
	if who.is_empty() or (not duty.receiver.is_empty() and duty.receiver!={"actor":who.actor,"term":who.term}): return {}
	return who

func action_scope(actor: String, term: int, request: Dictionary, now: int) -> Dictionary:
	if request.has("listen"):
		_notify_scope = request.listen
		return {}
	if request.get("use")=="transfer" and constrained(actor,request.resource,now): return {"ok":false}
	var duty_id: String = request.get("duty","")
	var limit := 9223372036854775807
	var binding := {}
	if request.has("promise") and request.promise!={}:
		if not request.promise is Dictionary: return {"ok":false}
		var chain: Array = _agreements.get(request.promise.get("id"),[])
		var commitment := _last_personal(chain,actor)
		if commitment.is_empty() or commitment.revision!=request.promise.get("revision") or not commitment.has("agreed"): return {"ok":false}
		if request.id not in commitment.terms.get("actions",[]): return {"ok":false}
		var participation: Dictionary = commitment.local[actor]
		if participation.term!=term or participation.state not in ["accepted","agreed","requested_release","declared"] or now>=commitment.until: return {"ok":false}
		limit = mini(limit,commitment.until-1)
		binding = {"id":commitment.id,"revision":commitment.revision,"through":commitment.events.size()}
	var matched := duty_id==""
	var assigned := []
	var reference := {}
	var origin := {"sequence":_events.size(),"at":now,"seq":_time.call().seq}
	for id in _duties:
		var duty: Dictionary = _duties[id]
		var who := _holder(duty,now)
		if who.is_empty(): continue
		var mine: bool = who.actor==actor and who.term==term
		var subject = request.get("subject","")
		var targets: Array = duty.get("targets",[])
		if mine and request.get("use") in duty.get("prohibited",[]) and (targets.is_empty() or subject in targets or request.get("resource") in targets or id==duty_id): return {"ok":false}
		if id==duty_id and mine and request.get("version")==duty.version:
			if not targets.is_empty() and not subject in targets: return {"ok":false}
			if not request.get("physical",[]).is_empty() and subject not in request.physical and not targets.is_empty(): return {"ok":false}
			if duty.has("risk") and request.get("risk",0)>duty.risk: return {"ok":false}
			if request.get("use") in duty.get("prohibited",[]) or not duty.get("methods",[]).is_empty() and request.use not in duty.methods: return {"ok":false}
			matched = true
			limit = mini(limit,duty.until-1)
			reference = origin
		var item: Dictionary = duty.get("allocation",{})
		if item.is_empty() or now>=item.until: continue
		if item.has("actor") and item.actor!=who.actor: continue
		if request.get("resource","")!=item.resource: continue
		if item.get("actor",actor)!=actor or item.get("work",request.id)!=request.id or request.use!=item.use:
			return {"ok":false}
		assigned.append({"duty":id,"version":duty.version,"resource":item.resource,"use":item.use,
			"work":request.id,"actor":actor,"holder":who.actor,"term":who.term,"post":duty.post,"until":item.until,
			"reference":origin})
		limit = mini(limit,item.until-1)
	return {"ok":matched,"promise":binding,"until":limit,"allocations":assigned,"reference":reference,"origin":origin}

func refresh_scope(point: Dictionary, _serial: int) -> String:
	_transfer(point)
	_apply_inputs(point)
	var automatic: Array = law.automatic.call(_locate)
	automatic.sort_custom(func(a,b):return a.address[1]>b.address[1])
	for receipt in automatic: _accept(receipt,point)
	_withdraw(point)
	_dispatch(point.at)
	var next := _settle_promises(point.at)
	for obligation in _withdrawals.values():
		if obligation.until>point.at and (next<0 or obligation.until<next): next = obligation.until
	var current := {}
	for id in _duties:
		var duty: Dictionary = _duties[id]
		for reminder in duty.get("review",[]):
			if reminder<=point.at and reminder>duty.get("review_due",-1) and duty.active:
				duty.review_due = reminder
				_log(id,"review",point)
		for edge in [duty.since,duty.until,duty.get("allocation",{}).get("until",-1)]+duty.get("review",[]):
			if edge>point.at and (next<0 or edge<next): next = edge
		var holder := _holder(duty,point.at)
		if not holder.is_empty():
			current[id] = [duty.version,holder.actor,holder.term,duty.get("allocation",{}).get("until",0)>point.at]
	if current!=_applied:
		_applied = current
		if _notify_scope.is_valid(): _notify_scope.call("")
	if next>=0 and clock.earlier("term",next,{}).status!="scheduled": return "D5/deadline"
	return ""

func prepare(_work: Dictionary,_now: int) -> Dictionary:
	return {"result":{"status":"elapsed"}}

func settled(_work: Dictionary,_receipt: Dictionary) -> void:
	pass

func reconcile(point: Dictionary, historical: bool) -> String:
	if not _reconcile_agreements(point): return "unproven_agreement"
	if _cursor>terms.call(0).size(): return "term_frontier"
	var last := {}
	var seq := 0
	for event in _events:
		if event.at>point.at or event.get("seq",seq if historical else -1)<seq or event.get("seq",seq)>point.seq: return "duty_event_cut"
		seq = event.get("seq",seq)
		var item: Dictionary = event.duty
		if event.get("event") in ["processed","handover"]:
			var receipt: Dictionary = item.receipt
			if receipt.address!=[event.order,item.version] or _identity(receipt)!=item.receiver or receipt.at>event.at: return "wrong_recipient"
			if receipt.has("file"):
				if not law.file_match.call(receipt.actor,receipt.term,receipt.handling,receipt.file,item.post,receipt.at) or _files.get(receipt.file,{}).get("address")!=receipt.address: return "missing_handover"
			elif not law.original.call(receipt.authorization,_at(receipt.address),point): return "missing_processing"
		if item.signed and item.get("signed_seq",seq+1)>seq: return "early_signature"
		last[event.order] = item
	for id in last:
		if last[id]!=_duties.get(id): return "changed_responsibility"
	for attempt in _index:
		var record := _at(_index[attempt])
		if not record.has("attempts") and historical: continue
		var issued: Dictionary = send_status.call(attempt)
		if issued.get("issuance")!=record.message.id or issued.order!=record.message.order or issued.version!=record.message.version or issued.actor!=record.sender.actor or issued.term!=record.sender.term or issued.target!=record.message.target: return "missing_issuance"
	for key in _pending:
		var message := _at(_pending[key])
		if historical and not message.has("attempts"): continue
		if message.message.id!=key or message.closed or message.message.until<=point.at: return "invalid_pending"
	for id in _withdrawals:
		if not _history.has(id) or _withdrawals[id].version>_history[id].size(): return "missing_child"
		var source := _at([id,_withdrawals[id].version])
		if source.get("parent")!=_withdrawals[id].parent: return "withdrawal_scope"
	return ""

static func _last_personal(chain: Array, actor: String) -> Dictionary:
	for index in range(chain.size()-1,-1,-1):
		if chain[index].local.has(actor): return chain[index]
	return {}

func promise(identity: Dictionary, request: Dictionary) -> Dictionary:
	var denied := {"status":"unavailable"}
	var actor: String = identity.actor
	var now: int = _time.call().at
	var op: String = request.get("op","")
	if not request.get("id") is String or request.id=="" or not request.get("revision") is int: return denied
	var cache := JSON.stringify([actor,identity.term,request.id,request.revision,op,request.get("request","")])
	if _decisions.has(cache):
		var old: Dictionary = _decisions[cache]
		return old.response.duplicate() if old.request==request else {"status":"conflict"}
	var chain: Array = _agreements.get(request.id,[])
	var row: Dictionary = {} if chain.is_empty() else chain.back()
	if op in ["withdraw","notify","release","fulfil"]: row = _last_personal(chain,actor)
	if op!="offer" and actor not in row.get("persons",[]): return denied
	var incoming := {}
	if op in ["accept","counter","confirm","reject","acknowledge","agree_release","dispute"]:
		incoming = law.agreement_basis.call(actor,identity.term,request.get("handling",""),false)
		if incoming.is_empty() or incoming.target!={"kind":"person","id":actor} or row.until<=now: return denied
		if row.get("last_attempt","") not in incoming.attempts or incoming.actor!=row.last_actor or incoming.version!=row.revision or incoming.pledge!=row.last_notice: return denied
	if op in ["offer","counter"]:
		if request.revision!=chain.size()+1 or not request.get("until") is int or request.until<=now: return denied
		if op=="offer" and not chain.is_empty() or op=="counter" and row.state!="offered": return denied
		if not request.get("terms") is Dictionary or not request.get("person") is String or actor==request.person or request.person=="": return denied
		if not request.terms.get("actions",[]) is Array or not request.terms.get("actions",[]).all(func(id):return id is String and id!=""): return denied
		if not request.terms.get("resources",[]) is Array or not request.terms.get("work",[]) is Array: return denied
		if op=="counter" and request.person not in row.persons: return denied
		row = {"id":request.id,"revision":request.revision,"persons":[actor,request.person],"terms":request.terms.duplicate(true),
			"until":request.until,"state":"offered","local":{},"events":[],"settlement":{}}
	elif request.revision!=row.revision or row.until<=now: return denied
	var other: String = row.persons[1] if row.persons[0]==actor else row.persons[0]
	var local: Dictionary = row.local.get(actor,{})
	var event := {"op":op,"at":now,"actor":actor,"term":identity.term,"proof":incoming,"handling":request.get("handling","")}
	var state := ""
	var notify := true
	match op:
		"offer","counter": state = "offered"
		"accept","reject":
			if row.state!="offered" or row.get("superseded",false) or actor!=row.persons[1]: return denied
			state = "accepted" if op=="accept" else "rejected"
		"confirm":
			if row.state!="accepted" or actor!=row.persons[0]: return denied
			state = "agreed"
			row.agreed = now
			row.bindings = {}
			for key in row.terms.get("work",[]):
				var work: Dictionary = _duties.get(key,{})
				if not work.get("active",false) or work.receiver.get("actor") not in row.persons: continue
				row.bindings[key] = {"actor":work.receiver.actor,"segment":work.segment,"version":work.version}
			notify = false
		"withdraw":
			if local.get("state") not in ["offered","accepted","agreed","declared","requested_release"]: return denied
			state = "withdrawn"
		"release":
			if local.get("state") not in ["accepted","agreed","declared"]: return denied
			state = "released" if row.terms.get("can_release",false) else "requested_release"
		"agree_release":
			if row.state!="requested_release": return denied
			state = "released"
		"fulfil":
			if local.get("state") not in ["accepted","agreed"] or not request.get("statement") is String or request.statement.is_empty(): return denied
			event.statement = request.statement
			state = "declared"
		"dispute":
			if row.state!="declared": return denied
			state = "disputed"
		"acknowledge":
			if row.state not in ["withdrawn","released","rejected","declared","disputed"]: return denied
			event.received = row.state
			state = row.state if row.state in ["released","rejected"] else local.get("state","informed")
			notify = false
		"notify":
			if local.get("state") not in ["withdrawn","released","declared","requested_release","disputed"]: return denied
			state = local.state
		_: return denied
	if notify:
		var target := {"kind":"person","id":other}
		var channel: String = request.get("channel","")
		var tag := Vault.identity()
		var sent := {"status":"unavailable"}
		if law.contact.call(identity,target,channel,now):
			var scope := {"actor":actor,"term":identity.term,"until":identity.until,"pledge":tag}
			sent = _send.call(scope,{"id":tag,"target":target,"version":row.revision,"channel":channel,"until":row.until,
				"kind":"request","parts":[JSON.stringify([row.id,row.revision,state,row.terms,row.until,event.get("statement","")])]})
		if sent.status!="accepted" and op not in ["withdraw","release","agree_release","fulfil","dispute"]: return sent
		event.attempt = sent.get("attempt","")
		event.notice = tag
		row.last_notice = tag
		row.last_attempt = event.attempt
		row.last_actor = actor
	if op in ["offer","counter"]:
		chain.append(row)
		_agreements[request.id] = chain
	if op!="notify":
		if op=="withdraw" and row.revision<chain.size(): chain.back().superseded = true
		if op!="acknowledge": row.state = state
		row.local[actor] = {"state":state,"at":now,"term":identity.term}
		if event.has("received"): row.local[actor].received = event.received
	event.state = state
	row.events.append(event)
	var reply := {"status":"recorded","revision":request.revision}
	if notify: reply.sent = event.attempt!=""
	_decisions[cache] = {"request":request.duplicate(true),"response":reply}
	if _notify_scope.is_valid(): _notify_scope.call(actor)
	successor.call(true)
	return reply

func _reconcile_agreements(point: Dictionary) -> bool:
	for id in _agreements:
		var version := 0
		var messages := {}
		for row in _agreements[id]:
			version += 1
			if row.id!=id or row.revision!=version or row.persons.size()!=2 or row.persons[0]==row.persons[1]: return false
			var persons := {}
			var last_at := -1
			for event in row.events:
				if event.at<last_at or event.at>point.at or event.at>=row.until or event.actor not in row.persons: return false
				last_at = event.at
				if event.op in ["accept","counter","confirm","reject","acknowledge","agree_release","dispute"]:
					var origin: Dictionary = law.agreement_basis.call(event.actor,event.term,event.handling,true)
					if origin.is_empty() or origin!=event.proof or not origin.attempts.any(func(key):return messages.get(key)==origin.pledge): return false
				if event.get("attempt","")!="":
					var source: Dictionary = send_status.call(event.attempt)
					if source.get("pledge")!=event.notice or source.actor!=event.actor or source.term!=event.term or source.version!=version: return false
					messages[event.attempt] = event.notice
				if event.op!="notify":
					persons[event.actor] = {"state":event.state,"at":event.at,"term":event.term}
					if event.has("received"): persons[event.actor].received = event.received
			if persons!=row.local or row.events.is_empty(): return false
	return true

func original_promise(request: Dictionary) -> bool:
	var ref: Dictionary = request.promise
	var chain: Array = _agreements.get(ref.get("id"),[])
	if ref.get("revision",0)<1 or ref.revision>chain.size(): return false
	var row: Dictionary = chain[ref.revision-1]
	if row.get("agreed",request.at+1)>request.at or row.until<=request.at or request.action not in row.terms.get("actions",[]): return false
	if ref.through<1 or ref.through>row.events.size(): return false
	var state := ""
	var confirmed := false
	for i in row.events.size():
		var event: Dictionary = row.events[i]
		if i>=ref.through:
			if event.at<request.at: return false
			continue
		if event.at>request.at: return false
		if event.op=="confirm": confirmed = true
		if event.actor==request.actor and event.term==request.term: state = event.state
	return confirmed and state in ["accepted","agreed","requested_release","declared"]

func _settle_promises(now: int, adopted := false) -> int:
	var edge := -1
	for chain in _agreements.values():
		var row: Dictionary = chain.back()
		if row.until>now:
			if edge<0 or row.until<edge: edge = row.until
		if not adopted or not row.has("agreed") or not row.settlement.is_empty(): continue
		for key in row.bindings:
			var outcome: Dictionary = _results.get(key,{})
			var bound: Dictionary = row.bindings[key]
			if outcome.get("segment")!=bound.segment or outcome.version!=bound.version: continue
			if outcome.closed and outcome.at>=row.agreed and outcome.at<=row.until: bound.evidence = outcome.duplicate(true)
		if row.until>now: continue
		for actor in row.persons:
			var evaluations := []
			for bound in row.bindings.values():
				if bound.actor!=actor: continue
				var fact: Dictionary = bound.get("evidence",{})
				evaluations.append("unconfirmed" if fact.is_empty() else ("fulfilled" if fact.met else "breached"))
			var result := "unconfirmed"
			if "breached" in evaluations: result = "breached"
			elif not evaluations.is_empty() and "unconfirmed" not in evaluations: result = "fulfilled"
			for event in row.events:
				if event.actor==actor and event.state in ["withdrawn","released"]: result = event.state
			row.settlement[actor] = result
	return edge

func constrained(actor: String, resource: String, at: int) -> bool:
	for chain in _agreements.values():
		var row := _last_personal(chain,actor)
		if row.is_empty() or at>=row.until or resource not in row.terms.get("resources",[]): continue
		if row.local.get(actor,{}).get("state") in ["accepted","agreed","requested_release","disputed","declared"]: return true
	return false

func responsibility(cut: Dictionary) -> Dictionary:
	if cut!=_time.call(): return {"error":"wrong_responsibility_cut"}
	var result := []
	var segments := _segments.duplicate()
	for id in _duties:
		var current: Dictionary = _duties[id]
		if current.active and not current.get("waiting",false): segments[current.segment] = {"id":id,"duty":current}
	for key in segments:
		var record: Dictionary = segments[key]
		var duty: Dictionary = record.duty
		if duty.receiver.is_empty() or duty.get("waiting",false) or duty.since>cut.at: continue
		var end := mini(cut.at,mini(duty.until,record.get("end_at",duty.get("end_at",cut.at))))
		var began: int = duty.get("segment_since",duty.since)
		if end<began: continue
		result.append({"id":record.id,"segment":key,"version":duty.version,"person":duty.receiver.actor,
			"since":began,"until":end,"role":"assigned" if duty.get("member",false) else "responsible"})
	return {"rows":result}
