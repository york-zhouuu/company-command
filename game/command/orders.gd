extends RefCounted
## D5. Published orders, effective duties and receipts have different timelines.
const Vault = preload("../runtime/vault.gd")
const Data = preload("../world/contract.gd")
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
			"allocation":row.get("allocation",{}).duplicate(true),"signed":false,"receiver":{},"post_owned":true}
	return ""

func _valid(input: Dictionary, at: int) -> bool:
	if not Data.plain(input) or not input.get("id") is String or input.id=="" or not input.get("version") is int: return false
	if not input.get("channel") is String or not input.get("target") is Dictionary or not input.target.get("id") is String or input.target.get("kind") not in ["person","post"]: return false
	if not input.get("until") is int or input.until<=at or not input.get("parts") is Array or input.parts.is_empty(): return false
	if not input.parts.all(func(line): return line is String and line.strip_edges()!=""): return false
	if input.has("allocation"):
		if input.kind not in ["order","amend"] or not valid_allocation(input.allocation,at,input.until): return false
	if input.kind in ["report","request"]: return true
	return input.kind in ["order","amend","cancel"] and input.get("order") is String and input.order!="" and input.get("constraints") is Array and input.constraints.all(func(line): return line is String) and not input.has("condition") and input.get("post_owned",true) is bool and input.get("secret",false) is bool and input.get("named","") is String

func publish(scope: Dictionary, input: Dictionary) -> Dictionary:
	var now: int = _time.call().at
	if scope.is_empty() or not input.has("kind") or not _valid(input,now): return {"status":"invalid_request"}
	var key := JSON.stringify([scope.actor,scope.term,input.id])
	if _requests.has(key):
		var cached: Dictionary = _requests[key]
		return cached.reply.duplicate(true) if cached.message==input else {"status":"conflict"}
	var chat: bool = input.kind in ["report","request"]
	var order: String = "" if chat else input.order
	var versions: Array = _history.get(order,[])
	var prior: Dictionary = {} if versions.is_empty() else versions.back()
	var approved: bool = law.approves.call(scope,input,prior,now) and (chat or not (_duties.has(order) and versions.is_empty()))
	law.audit.call(scope,input,approved,now)
	if not approved:
		var denial: Dictionary = law.reject.call(scope,input,now)
		_requests[key] = {"message":input.duplicate(true),"reply":denial}
		_notify.call()
		return denial.duplicate()
	var message := {"id":Vault.identity(),"target":{"kind":input.target.kind,"id":input.target.id},"channel":input.channel,
		"version":input.version,"until":input.until,"kind":input.kind,"parts":input.parts.duplicate()}
	var reply := {}
	if chat:
		reply = _send.call(scope,message)
		if reply.status=="accepted": reply = {"status":"submitted","id":input.id}
		else: reply = law.reject.call(scope,input,now)
	else:
		message.order = order
		message.constraints = input.constraints.duplicate()
		message.named = input.get("named","")
		message.secret = input.get("secret",false)
		var recipient: Dictionary = directory.holder.call(message.target.id,now)
		var record := {"allocation":input.get("allocation",{}).duplicate(true),"message":message,"sender":scope.duplicate(),"at":now,"post_owned":input.get("post_owned",true),
			"named_term":recipient.get("term",0) if recipient.get("actor")==message.named else 0,
			"feedback":[],"prior":prior.get("message",{}).get("version",0),"attempt":""}
		if not prior.is_empty(): message.previous = prior.attempt
		_history.get_or_add(order,[]).append(record)
		_pending[message.id] = [order,message.version]
		reply = {"status":"published","order":order,"version":message.version}
		_dispatch(now)
	_requests[key] = {"message":input.duplicate(true),"reply":reply.duplicate(true)}
	_notify.call()
	return reply

func _dispatch(now: int) -> void:
	for key in _pending.keys():
		var address: Array = _pending[key]
		var record: Dictionary = _history[address[0]][address[1]-1]
		if record.message.until<=now or directory.holder.call(record.sender.post,now)!=record.sender:
			_pending.erase(key)
			continue
		var response: Dictionary = _send.call(record.sender,record.message)
		if response.status=="accepted":
			record.attempt = response.attempt
			_index[response.attempt] = address
			_pending.erase(key)
		elif response.status!="busy":
			law.reject.call(record.sender,record.message,now)
			_pending.erase(key)

func receive(attempt: String, actor: String, term: int, at: int) -> bool:
	if not _index.has(attempt): return false
	var address: Array = _index[attempt]
	var record: Dictionary = _history[address[0]][address[1]-1]
	if not law.applicable.call(record,actor,term,at): return false
	var msg: Dictionary = record.message
	var old: Dictionary = _duties.get(msg.order,{})
	if old.get("version",0)>=msg.version: return old.get("version")==msg.version and old.get("receiver",{}).get("actor")==actor
	var duty := {"version":msg.version,"post":msg.target.id,"phase":Vault.identity(),"secret":false,"authorized":msg.secret,"since":at,
		"until":msg.until,"active":msg.kind!="cancel","receiver":{"actor":actor,"term":term},"condition":{},
		"signed":false,"post_owned":msg.named==""}
	duty.allocation = record.get("allocation",{}).duplicate(true)
	_duties[msg.order] = duty
	refresh_scope({"at":at},0)
	_events.append({"at":at,"order":msg.order,"duty":duty.duplicate(true)})
	return true

func reply(attempt: String, actor: String, term: int, report: Dictionary, now: int) -> void:
	if not _index.has(attempt): return
	var address: Array = _index[attempt]
	var record: Dictionary = _history[address[0]][address[1]-1]
	if record.sender.actor!=actor or record.sender.term!=term: return
	var item := {"arrived":now,"event":report.event,"at":report.get("at",now)}
	for field in ["device","text","version","part","until","guard"]:
		if report.has(field): item[field] = report[field]
	if not record.feedback.has(item): record.feedback.append(item)

func conduct(grant: Dictionary, id: String, version: int, op: String) -> Dictionary:
	var origin: Dictionary = _time.call()
	var now: int = origin.at
	var duty: Dictionary = _duties.get(id,{})
	if grant.is_empty() or duty.get("version")!=version or not duty.active or now<duty.since or now>=duty.until: return {"status":"unavailable"}
	var holder: Dictionary = directory.holder.call(duty.post,now)
	if holder.get("actor")!=grant.actor or holder.term!=grant.term: return {"status":"unavailable"}
	if not duty.receiver.is_empty() and duty.receiver!={"actor":grant.actor,"term":grant.term} and (not duty.post_owned or op!="assume"):
		return {"status":"unavailable"}
	match op:
		"assume": duty.receiver = {"actor":grant.actor,"term":grant.term}
		"sign":
			if duty.signed: return {"status":"accepted"}
			duty.signed = true
			duty.signed_seq = origin.seq
		"open","covert","end":
			if op=="covert" and (not duty.authorized or not directory.certified.call(duty.post)): return {"status":"unavailable"}
			if op!="end" and duty.secret==(op=="covert"): return {"status":"accepted"}
			duty.active = op!="end"
			if not duty.active: duty.ended_seq = origin.seq
			duty.secret = op=="covert"
			duty.phase = Vault.identity()
			duty.changed = now
		_: return {"status":"invalid_request"}
	refresh_scope({"at":now},0)
	_events.append({"order":id,"at":now,"seq":origin.seq,"duty":duty.duplicate(true)})
	_notify.call()
	return {"status":"accepted"}

static func qualifications(duty: Dictionary, seq: int) -> Dictionary:
	if (duty.signed and not duty.get("signed_seq") is int) or (not duty.active and not duty.get("ended_seq") is int):
		return {}
	return {"active":duty.active or duty.ended_seq>=seq,"signed":duty.signed and duty.signed_seq<seq}

func update(now: int) -> Dictionary:
	_dispatch(now)
	var due := -1
	var hidden := {}
	for pending in _pending.values():
		var until: int = _history[pending[0]][pending[1]-1].message.until
		if until>now and (due<0 or until<due): due = until
	for id in _duties:
		var duty: Dictionary = _duties[id]
		for edge in [duty.since,duty.until]:
			if edge>now and (due<0 or edge<due): due = edge
		if not duty.active or duty.since>now or now>=duty.until: continue
		if not duty.receiver.is_empty():
			var holder: Dictionary = directory.holder.call(duty.post,now)
			if holder.get("actor")!=duty.receiver.actor or holder.term!=duty.receiver.term: continue
		if duty.secret and directory.certified.call(duty.post):
			for actor in directory.formation.call(duty.post,now):
				hidden.get_or_add(actor,{})[duty.phase] = duty.get("changed",duty.since)
	_limits = hidden
	return {"due":due,"duties":_duties.duplicate(true)}

func conclusions(values: Dictionary) -> void:
	_results = values.duplicate(true)

func board(scope: Dictionary, now: int, valid: Callable) -> Dictionary:
	var output := {}
	if not scope.is_empty():
		for id in _history:
			for row in _history[id]:
				if row.sender!=scope and not (row.post_owned and _inherit and row.sender.post==scope.post): continue
				var item: Dictionary = row.message.duplicate(true)
				for key in ["previous","id"]: item.erase(key)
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
	return {"orders":_history,"duties":_duties,"attempts":_index,"requests":_requests,"pending":_pending,
		"limits":_limits,"results":_results,"events":_events,"edition":_edition.capture()}

func restore(state: Dictionary) -> bool:
	for key in capture():
		if not state.get(key) is Dictionary and key!="events": return false
	if not state.get("events") is Array or not _edition.restore(state.edition): return false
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
	if not duty.active or now<duty.since or now>=duty.until: return {}
	var who: Dictionary = directory.holder.call(duty.post,now)
	if who.is_empty() or (not duty.receiver.is_empty() and duty.receiver!={"actor":who.actor,"term":who.term}): return {}
	return who

func action_scope(actor: String, term: int, request: Dictionary, now: int) -> Dictionary:
	if request.has("listen"):
		_notify_scope = request.listen
		return {}
	var duty_id: String = request.get("duty","")
	var limit := 9223372036854775807
	var matched := duty_id==""
	var assigned := []
	for id in _duties:
		var duty: Dictionary = _duties[id]
		var who := _holder(duty,now)
		if who.is_empty(): continue
		var mine: bool = who.actor==actor and who.term==term
		if id==duty_id and mine and request.get("version")==duty.version:
			matched = true
			limit = mini(limit,duty.until-1)
		var item: Dictionary = duty.get("allocation",{})
		if item.is_empty() or now>=item.until: continue
		if item.has("actor") and item.actor!=who.actor: continue
		if request.get("resource","")!=item.resource: continue
		if item.get("actor",actor)!=actor or item.get("work",request.id)!=request.id or request.use!=item.use:
			return {"ok":false}
		assigned.append([id,duty.version,item.until])
		limit = mini(limit,item.until-1)
	return {"ok":matched,"until":limit,"allocations":assigned}

func refresh_scope(point: Dictionary, _serial: int) -> String:
	var next := -1
	var current := {}
	for id in _duties:
		var duty: Dictionary = _duties[id]
		for edge in [duty.since,duty.until,duty.get("allocation",{}).get("until",-1)]:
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
