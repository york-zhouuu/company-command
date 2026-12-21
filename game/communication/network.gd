extends RefCounted
## Transmission, relay custody and return traffic share the same channel budget.
const Vault = preload("../runtime/vault.gd")
const Records = preload("records.gd")
var _parent: WeakRef
var host:
	get: return _parent.get_ref()
var slots := {}
var deposits := {}
var en_route := {}
var returns := {}

func _init(service) -> void:
	_parent = weakref(service)

func input(scope: Dictionary, op: String, request: Dictionary) -> Dictionary:
	var s = host
	if op != "submit":
		var old: Dictionary = s.records.attempts.get(request.get("attempt",""),{})
		if old.is_empty():
			return {"status":"unavailable"}
		var original: Dictionary = s.records.originals[old.original]
		if original.actor != scope.actor or original.term != scope.term or original.role != scope.owner:
			return {"status":"unavailable"}
		if op == "withdraw":
			old.stopped = true
			for id in s.working.keys():
				var task: Dictionary = s.working[id].task
				if task.get("attempt") == old.id and task.stage == "send":
					s.interrupt(id,"withdrawn")
			return {"status":"stopped","attempt":old.id}
		if not s.authority.permits_target(scope.actor,original.target,original.channel,s.now) or s.now >= original.until:
			return {"status":"expired"}
		if original.has("advance"):
			return {"status":"new_decision_required"}
		var first: int = request.get("from_part",0)
		if first < 0 or first >= original.units.size():
			return {"status":"invalid_range"}
		return launch(original,first)
	if not request.get("parts",[]) is Array or not request.get("attachments",[]) is Array:
		return {"status":"invalid_payload"}
	if scope.role in ["D3","D5"] and request.get("parts",[]).is_empty():
		return {"status":"invalid_payload"}
	if not request.has("version") or not request.get("target") is Dictionary or not s.authority.authorize(scope.actor,scope,request,s.now):
		return {"status":"forbidden"}
	var rule: Dictionary = s.catalog.channels.get(request.channel,{})
	if rule.is_empty() or not request.get("until",0) is int or request.get("until",s.now+1) <= s.now or (request.get("observed") != null and request.observed > s.now):
		return {"status":"unavailable"}
	var data := request.duplicate(true)
	for field in ["ack","sample","source","original","relation","provenance","processor","grouping"]:
		data.erase(field)
	if scope.role != "D5":
		data.erase("order")
		data.erase("constraints")
	if scope.role != "D3":
		data.erase("assessment")
	if data.kind != "mark":
		data.erase("mark")
	if data.kind in ["forward","excerpt"]:
		var copied: Dictionary = s.reading.copy_for(scope,data)
		if copied.is_empty():
			return {"status":"unavailable"}
		data.merge(copied,true)
	elif data.kind in ["reply","button","correction","amend","cancel","retell"]:
		var prior: Dictionary = s.records.resolve(data.get("reference",""),scope.actor,scope.term)
		var attempt: Dictionary = s.records.attempts.get(data.get("previous",""),{})
		if not prior.is_empty() and s.authority.can_use(scope.actor,prior,"read",s.now):
			data.relation = prior.original
		elif not attempt.is_empty() and s.records.originals[attempt.original].actor == scope.actor and s.records.originals[attempt.original].term == scope.term:
			data.relation = attempt.original
		elif data.kind != "retell":
			return {"status":"unavailable"}
	if data.kind == "bulletin" and not s.authority.allows(scope.actor,"publish",data.channel,s.now):
		return {"status":"forbidden"}
	if data.kind == "button" and not "button" in rule.get("receipts",[]):
		return {"status":"unavailable"}
	if not data.get("attachments",[]).is_empty() and rule.mode in ["voice","shout"]:
		return {"status":"invalid_medium"}
	if data.has("advance") and not data.get("attachments",[]).is_empty():
		return {"status":"invalid_payload"}
	if Records.units(data).is_empty() or not data.get("rights",[]) is Array:
		return {"status":"invalid_payload"}
	var audience: Array = s.roster.audience(data.target,s.now)
	if audience.is_empty() and not data.kind == "bulletin":
		# A hidden or empty group must not disclose the roster.
		if data.target.kind == "person":
			audience = [data.target.id]
	var letter: Dictionary = s.records.create(scope.actor,scope.term,scope.owner,data,rule,s.now,audience)
	if data.kind == "mark" or data.has("advance"):
		letter.basis_until = scope.evidence.until
	return launch(letter)

func launch(letter: Dictionary, first := 0) -> Dictionary:
	var s = host
	var attempt: Dictionary = s.records.attempt(letter,s.now)
	s.journal.log_event("attempt",s.now,attempt)
	_schedule(letter,attempt.id,first)
	return {"status":"accepted","attempt":attempt.id,"version":letter.version}

func _schedule(letter: Dictionary, attempt: String, part: int) -> void:
	var rule: Dictionary = host.catalog.channels[letter.channel]
	host.enqueue({"domain":"network","stage":"send","attempt":attempt,"part":part,"channel":letter.channel,
		"from":letter.actor,"until":mini(letter.until,letter.units[part].get("until",letter.until)),
		"priority":rule.get("priority",0),"tries":0},host.now)

func _letter(task: Dictionary) -> Dictionary:
	return host.records.originals[host.records.attempts[task.attempt].original]

func _event(task: Dictionary, status: String) -> void:
	var s = host
	var letter := _letter(task)
	var state := {"attempt":task.attempt,"part":task.part,"status":status,"at":s.now}
	s.journal.log_event(status,s.now,{"work":task,"record":state})
	if letter.role in ["D1","D5","D3"]:
		s.post(letter.actor,letter.term,letter.role,"delivery",state)

func permitted(task: Dictionary) -> bool:
	var s = host
	var letter := _letter(task)
	if task.stage == "send":
		if s.records.attempts[task.attempt].stopped or s.term_for(letter.actor).get("term") != letter.term:
			return false
		if letter.has("basis_until") and letter.basis_until <= s.now:
			return false
		if letter.has("advance"):
			var grant: Dictionary = s.authority.standing.get(letter.actor,{}).get(letter.advance,{})
			if grant.get("revision") != letter.revision or grant.until <= s.now:
				return false
		if letter.has("original") and not s.reading.redistributable(letter):
			return false
		if letter.has("sample") and not s.sharing.may_send(letter.sample):
			return false
		if letter.has("ack"):
			return s.authority.allows(letter.actor,"receipt",task.channel,s.now)
		return s.authority.permits_target(letter.actor,letter.target,task.channel,s.now)
	if task.stage == "relay":
		return s.term_for(task.from).get("term") == task.custody and s.authority.allows(task.from,"relay",task.channel,s.now)
	if task.stage == "receive":
		if s.catalog.channels[task.channel].mode == "courier" and s.term_for(task.from).get("term") != task.emission.term:
			return false
		if task.hops.size() > 1:
			return s.authority.allows(task.hops.front(),"relay",task.channel,s.now)
		return s.authority.receiving(task.hops.front(),letter.target,task.channel,s.now)
	return true

func _occupy(task: Dictionary, limit: int) -> bool:
	var active: Dictionary = slots.get_or_add(task.channel,{})
	if active.size() >= limit:
		return false
	task.slot = Vault.identity()
	active[task.slot] = true
	return true

func _release(task: Dictionary) -> void:
	if task.has("slot"):
		slots[task.channel].erase(task.slot)
		task.erase("slot")

func _defer(task: Dictionary, reason: String) -> void:
	var rule: Dictionary = host.catalog.channels[task.channel]
	_event(task,reason)
	host.enqueue(task,mini(task.until,host.now + rule.retry))

func dispatch(task: Dictionary) -> void:
	var s = host
	var letter := _letter(task)
	var rule: Dictionary = s.catalog.channels[task.channel]
	if task.stage == "flight":
		_arrive(task)
		return
	if not permitted(task):
		failed(task,"interrupted")
		return
	var op: String = task.stage
	var actor: String = task.from
	var extra := {}
	if op == "receive":
		actor = task.hops.front()
		if rule.mode == "voice" and task.hops.size() == 1 and not letter.has("ack") and not letter.has("sample"):
			extra = {"speech":letter.units[task.part].text,"effect":"speech"}
	else:
		if not _occupy(task,rule.capacity):
			_defer(task,"queued")
			return
		if rule.mode == "shout":
			extra = {"speech":letter.units[task.part].text,"effect":"speech"}
	var manual: bool = (op == "send" and not letter.has("sample") and not letter.has("ack")) or rule.mode == "courier"
	if rule.mode == "courier" and op == "receive":
		extra.handover = task.from
	task.recipient = _letter(task).target.duplicate(true)
	var output: String = s.start(task,actor,op,manual,extra)
	if output == "busy":
		_release(task)
		_defer(task,"occupied")
	elif output != "started":
		failed(task,output)

func completed(task: Dictionary, action: Dictionary, effect: Array) -> void:
	_release(task)
	var s = host
	var letter := _letter(task)
	var rule: Dictionary = s.catalog.channels[task.channel]
	if task.stage == "receive":
		_event(task,"arrived")
		var recipient: String = task.hops.pop_front()
		if task.hops.is_empty():
			_receive(letter,task,recipient,action.term)
		else:
			task.from = recipient
			task.custody = action.term
			task.stage = "relay"
			task.tries = 0
			s.enqueue(task,s.now)
		return
	_event(task,"emitted")
	var emission := {"at":s.now,"term":action.term,"position":s.view.position(action.subject),"effect":effect,"subject":action.subject,"actor":action.actor}
	if task.stage == "relay":
		task.erase("next")
		_travel(task,emission)
		return
	letter.emitted.get_or_add(task.part,[]).append(emission)
	if task.part + 1 < letter.units.size():
		_schedule(letter,task.attempt,task.part+1)
	if rule.mode == "shout":
		return
	var audience: Array = letter.audience if letter.target.kind != "post" else s.roster.audience(letter.target,s.now)
	if letter.persistent and letter.target.kind == "group":
		audience = s.roster.audience(letter.target,s.now)
	for actor in audience:
		var piece: Dictionary = letter.units[task.part]
		if not piece.get("audience",[]).is_empty() and actor not in piece.audience:
			continue
		if actor == "":
			_deposit(task,emission)
			continue
		_route(task,actor,emission)

func _deposit(task: Dictionary, emission: Dictionary) -> void:
	var letter := _letter(task)
	var id := Vault.identity()
	deposits[id] = {"task":task.duplicate(true),"post":letter.target.id,"emission":emission}
	host.roster.deposit(letter.target.id,id,task.until)
	_event(task,"awaiting_holder")

func connected(row: Dictionary) -> bool:
	var s = host
	if s.contact_window(row.actor,row.channel,"send",row.target).is_empty():
		return false
	var rule: Dictionary = s.catalog.channels[row.channel]
	for receiver in s.roster.audience(row.target,s.now):
		if receiver=="" or not s.authority.receiving(receiver,row.target,row.channel,s.now):
			continue
		for path in rule.get("routes",[[]]):
			if receiver in path or row.actor in path:
				continue
			var hops: Array = path.duplicate()
			hops.append(receiver)
			var origin: String = row.actor
			var open := true
			for hop in hops:
				if s.view.link(rule,origin,hop).is_empty() or s.contact_window(hop,row.channel,"receive",row.target).is_empty():
					open = false
					break
				if hop!=receiver and (not s.authority.allows(hop,"relay",row.channel,s.now) or s.contact_window(hop,row.channel,"relay",row.target).is_empty()):
					open = false
					break
				origin = hop
			if open:
				return true
	return false

func _route(task: Dictionary, actor: String, emission: Dictionary) -> void:
	var rule: Dictionary = host.catalog.channels[task.channel]
	var paths: Array = rule.get("routes",[[]])
	for path in paths:
		if path.has(actor) or path.has(task.from):
			continue
		var step := task.duplicate(true)
		step.erase("next")
		step.hops = path.duplicate()
		step.hops.append(actor)
		step.route = Vault.identity()
		step.tries = 0
		host.records.attempts[step.attempt].routes[step.route] = step.hops.duplicate()
		_travel(step,emission)

func _travel(task: Dictionary, emission: Dictionary) -> void:
	var s = host
	task.stage = "flight"
	task.emission = emission
	task.source = emission.position
	task.departed = s.now
	task.rate = 0
	task.last = s.now
	task.remaining = 1.0
	task.trip = Vault.identity()
	en_route[task.trip] = task
	_progress(task)

func _progress(task: Dictionary) -> void:
	var s = host
	if s.now >= task.until:
		en_route.erase(task.trip)
		failed(task,"expired")
		return
	if task.rate > 0:
		task.remaining -= float(s.now-task.last) / task.rate
	task.last = s.now
	if task.remaining <= 0.000000000001:
		_land(task)
		return
	var rule: Dictionary = s.catalog.channels[task.channel]
	var actor: String = task.hops.front()
	var source = task.from if rule.mode == "courier" else task.source
	var condition: Dictionary = s.view.link(rule,source,actor) if source != null else {}
	if rule.mode == "courier" and s.term_for(task.from).get("term") != task.emission.term:
		en_route.erase(task.trip)
		failed(task,"interrupted")
		return
	if condition.is_empty():
		task.rate = 0
		if task.get("next",0) <= s.now:
			if rule.mode != "courier" and task.tries >= rule.get("retries",0):
				en_route.erase(task.trip)
				failed(task,"link_lost")
				return
			task.tries += 1
			task.next = s.now + rule.retry
			_event(task,"awaiting_handover" if rule.mode == "courier" else "interference")
		return
	# Existing transmissions retain their allocation until their next segment.
	# A blocked branch waits for a slot without using a retry or losing progress.
	var occupied := 0
	for other in en_route.values():
		if other.channel == task.channel and other.trip != task.trip and other.rate > 0:
			occupied += 1
	if occupied >= condition.capacity:
		task.rate = 0
		task.next = s.now + rule.retry
		return
	task.rate = condition.delay
	if task.rate == 0:
		_land(task)
	else:
		task.next = s.now + maxi(1,ceili(task.remaining*task.rate))

func _land(task: Dictionary) -> void:
	en_route.erase(task.trip)
	task.stage = "flight"
	host.enqueue(task,host.now)

func _arrive(task: Dictionary) -> void:
	var letter := _letter(task)
	if task.hops.size() == 1 and letter.target.kind == "post":
		var actor: String = host.roster.holder(letter.target.id,host.now)
		if actor == "":
			_deposit(task,task.emission)
			return
		if actor != task.hops.front():
			task.hops = [actor]
			_travel(task,task.emission)
			return
	task.stage = "receive"
	task.tries = 0
	dispatch(task)

func _receive(letter: Dictionary, task: Dictionary, actor: String, term: int) -> void:
	var s = host
	if term != s.term_for(actor).get("term") or not s.authority.receiving(actor,letter.target,task.channel,s.now):
		return
	var key := JSON.stringify([letter.id,actor,task.part])
	if returns.has(key):
		_event(task,"redelivery")
		if not letter.has("ack") and not letter.has("sample"):
			s.reading.remind(returns[key],actor,term)
		return
	returns[key] = ""
	if letter.has("ack"):
		var ack: Dictionary = letter.ack
		var parent: Dictionary = s.records.originals[ack.original]
		if actor == parent.actor and term == parent.term:
			s.post(actor,term,parent.role,"returned",{"attempt":ack.attempt,"event":ack.event,"at":ack.at,"device":ack.device})
		return
	if letter.has("sample"):
		returns[key] = {"term":term,"at":s.now,"attempt":task.attempt,"actor":actor,"original":letter.id}
		s.sharing.arrive(letter,actor,term)
		return
	if letter.kind == "mark" and task.part == 0:
		s.sharing.mark(letter,actor,term)
	s.reading.receive(letter,task,actor,term)

# Telemetry has one transport unit. A source record alone proves no arrival.
func received_sample(id: String, actor: String, term: int, at: int) -> Dictionary:
	var letter: Dictionary = host.records.originals.get(id,{})
	var received = returns.get(JSON.stringify([id,actor,0]))
	if not received is Dictionary or received.get("term") != term or received.get("at") != at or received.get("actor") != actor or received.get("original") != id:
		return {}
	if letter.get("id") != id or not letter.get("sample") is Dictionary or not letter.get("until") is int or at >= letter.until:
		return {}
	var attempt: Dictionary = host.records.attempts.get(received.get("attempt"),{})
	if attempt.get("original") != id or attempt.get("id") != received.get("attempt") or not letter.get("attempts") is Array or received.attempt not in letter.attempts:
		return {}
	var emitted = letter.get("emitted",{})
	if not emitted is Dictionary or not emitted.get(0) is Array:
		return {}
	for event in emitted[0]:
		if event is Dictionary and event.get("at") is int and letter.sent_at <= event.at and event.at <= at and event.get("term") == letter.term and event.get("actor") == letter.actor:
			return letter.sample
	return {}

# Reconcile live fields in both directions. A missing newest sample cannot
# be silently replaced by an older, also delivered observation.
func samples_match(latest: Dictionary, subscriptions: Dictionary) -> bool:
	for key in returns:
		var receipt = returns[key]
		if receipt is String:
			continue
		if not receipt is Dictionary or not receipt.get("original") is String or not receipt.get("actor") is String or not receipt.get("term") is int or not receipt.get("at") is int:
			return false
		if key != JSON.stringify([receipt.original,receipt.actor,0]) or receipt.at > host.now:
			return false
		var sample := received_sample(receipt.original,receipt.actor,receipt.term,receipt.at)
		if sample.is_empty():
			return false
		var row: Dictionary = subscriptions[sample.subscription]
		if row.revoked or row.until <= host.now or host.term_for(receipt.actor).get("term") != receipt.term or not host.authority.receiving(receipt.actor,row.target,row.channel,host.now):
			continue
		for field in sample.fields:
			var held: Dictionary = latest.get(JSON.stringify([receipt.actor,receipt.term,row.id,field]),{}).get("sample",{})
			var value: Dictionary = sample.fields[field]
			if value.get("expires",row.until)<=host.now:
				continue
			if held.is_empty() or held.at < value.at or (held.at == value.at and held.version < value.version):
				return false
	return true

func receipt(letter: Dictionary, actor: String, attempt: String, channel: String, event: String) -> void:
	var s = host
	var rule: Dictionary = s.catalog.channels[channel]
	if letter.has("ack") or not event in rule.get("receipts",[]):
		return
	var reverse: String = rule.get("reverse",channel)
	if not s.authority.allows(actor,"receipt",reverse,s.now):
		return
	var term: Dictionary = s.term_for(actor)
	var request := {"kind":"receipt","parts":[event],"channel":reverse,"version":letter.version,
		"target":{"kind":"person","id":letter.actor},"ack":{"original":letter.id,"attempt":attempt,
		"event":event,"at":s.now,"device":term.get("devices",{}).get(channel,{}).get("label","")}}
	launch(s.records.create(actor,term.term,"B1",request,s.catalog.channels[reverse],s.now,[letter.actor]))

func failed(task: Dictionary, reason: String) -> void:
	_release(task)
	var rule: Dictionary = host.catalog.channels[task.channel]
	if task.stage == "receive" and task.hops.size() == 1 and task.until > host.now:
		var letter := _letter(task)
		if letter.target.kind == "post" and host.roster.holder(letter.target.id,host.now) != task.hops.front():
			task.stage = "flight"
			host.enqueue(task,host.now)
			return
	if reason not in ["withdrawn","expired","interrupted"] and task.tries < rule.get("retries",0) and host.now < task.until:
		var choices: Array = rule.get("alternatives",[])
		if task.stage == "send" and not _letter(task).has("advance") and not _letter(task).has("sample") and not _letter(task).has("ack") and task.tries < choices.size() and host.authority.permits_target(task.from,_letter(task).target,choices[task.tries],host.now):
			task.channel = choices[task.tries]
		task.tries += 1
		_defer(task,"retry")
		return
	_event(task,reason)

func update() -> void:
	for key in deposits.keys():
		var row: Dictionary = deposits[key]
		var actor: String = host.roster.holder(row.post,host.now)
		if row.task.until <= host.now:
			_event(row.task,"expired")
		elif actor == "":
			continue
		else:
			if row.task.has("hops"):
				row.task.hops = [actor]
				_travel(row.task,row.emission)
			else:
				_route(row.task,actor,row.emission)
		deposits.erase(key)
	for task in en_route.values():
		_progress(task)

func deadlines() -> Array:
	var list := []
	for task in en_route.values():
		list.append(mini(task.next,task.until))
	for row in deposits.values():
		list.append(row.task.until)
	return list

func capture() -> Dictionary:
	return {"slots":slots,"deposits":deposits,"en_route":en_route,"returns":returns}

func recognizes(task) -> bool:
	if not task is Dictionary or not host.catalog.channels.has(task.get("channel")):
		return false
	var attempt: Dictionary = host.records.attempts.get(task.get("attempt"),{})
	if attempt.is_empty() or attempt.get("id") != task.attempt:
		return false
	var letter: Dictionary = host.records.originals[attempt.original]
	if not letter.get("attempts") is Array or task.attempt not in letter.attempts or not letter.get("units") is Array:
		return false
	if not task.get("part") is int or task.part < 0 or task.part >= letter.units.size():
		return false
	return not letter.has("sample") or (task.channel == letter.get("channel") and task.get("until") == letter.get("until"))

func restore(data: Dictionary) -> bool:
	for key in capture():
		if not data.get(key) is Dictionary:
			return false
		set(key,data[key])
	for job in en_route.values():
		if not recognizes(job):
			return false
	for row in deposits.values():
		if not row is Dictionary or not recognizes(row.get("task")) or not row.get("emission") is Dictionary:
			return false
		var letter := _letter(row.task)
		if not letter.get("target") is Dictionary or letter.target.get("kind") != "post" or letter.target.get("id") != row.get("post"):
			return false
	return true
