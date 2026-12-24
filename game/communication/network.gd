extends RefCounted
## Transmission, relay custody and return traffic share the same channel budget.
const Vault = preload("../runtime/vault.gd")
const Records = preload("records.gd")
var _parent: WeakRef
var host:
	get: return _parent.get_ref()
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
		if original.has("action_ref"):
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
		if not prior.is_empty() and s.reading.can_use(scope.actor,prior):
			data.relation = prior.original
		elif scope.role=="D5" and data.kind in ["amend","cancel"]:
			if not attempt.is_empty() and s.records.originals[attempt.original].get("order")==data.order:
				data.relation = attempt.original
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
	if rule.mode in ["voice","shout"]:
		data.parts = s.catalog.sentences.call(data.get("parts",[]))
		data.sentence_version = 1
	if Records.units(data).is_empty() or not data.get("rights",[]) is Array:
		return {"status":"invalid_payload"}
	var audience: Array = s.roster.audience.call(data.target,s.now)
	if audience.is_empty() and not data.kind == "bulletin":
		# A hidden or empty group must not disclose the roster.
		if data.target.kind == "person":
			audience = [data.target.id]
	var letter: Dictionary = s.records.create(scope.actor,scope.term,scope.owner,data,rule,s.now,audience)
	if scope.has("action_ref"): letter.action_ref = scope.action_ref
	if scope.has("document"): letter.document = scope.document
	if scope.role=="D5" and scope.has("pledge"): letter.pledge = scope.pledge
	if scope.has("issuance"): letter.issuance = scope.issuance
	if data.kind == "mark":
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
		if letter.has("document") and not s.appointment_valid.call(letter.document,task.attempt,s.now): return false
		if letter.has("issuance") and not s.can_emit.call(letter.issuance,task.attempt,s.now): return false
		if letter.has("basis_until") and letter.basis_until <= s.now:
			return false
		if letter.has("action_ref") and not s.action_grant.call(letter.action_ref,task.attempt).get("valid",false): return false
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

# Working includes committed transmissions until their receipt is adopted.
func _occupied(channel: String) -> int:
	var count := 0
	for task in host.pending_media.values():
		if task.domain=="network" and task.channel==channel and task.stage in ["send","relay"]: count += 1
	for id in host.working:
		var task: Dictionary = host.working[id].task
		if task.domain=="network" and task.channel==channel and task.stage in ["send","relay"]:
			count += 1
	return count

func within_capacity() -> bool:
	for channel in host.catalog.channels:
		if _occupied(channel)>host.catalog.channels[channel].capacity:
			return false
	return true

func _defer(task: Dictionary, reason: String) -> void:
	var rule: Dictionary = host.catalog.channels[task.channel]
	_event(task,reason)
	host.enqueue(task,mini(task.until,host.now + rule.retry))

func operation(task: Dictionary) -> Dictionary:
	var letter := _letter(task)
	var rule: Dictionary = host.catalog.channels[task.channel]
	var receive: bool = task.stage == "receive"
	var actor: String = task.hops.front() if receive else task.from
	var manual: bool = rule.mode == "courier" or (task.stage == "send" and not letter.has("sample") and not letter.has("ack"))
	var extra := {}
	var voice: bool = receive and rule.mode == "voice" and task.hops.size() == 1 and not letter.has("ack") and not letter.has("sample")
	if voice or (not receive and rule.mode == "shout"):
		extra = {"speech":letter.units[task.part].text,"effect":"speech","utterance":[letter.id,task.part,task.attempt,task.channel],"sentence_version":letter.get("sentence_version",0)}
	if receive and rule.mode == "courier":
		extra.handover = task.from
	return {"actor":actor,"op":task.stage,"manual":manual,"extra":extra}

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
	if task.stage != "receive" and _occupied(task.channel)>=rule.capacity:
		_defer(task,"queued")
		return
	task.recipient = letter.target.duplicate(true)
	s.start(task)

func started(task: Dictionary, output: String) -> void:
	if output == "busy":
		_defer(task,"occupied")
	elif output != "started":
		failed(task,output)

func completed(task: Dictionary, action: Dictionary, effect: Array) -> void:
	var s = host
	var letter := _letter(task)
	var rule: Dictionary = s.catalog.channels[task.channel]
	if task.stage == "receive":
		_event(task,"arrived")
		var recipient: String = task.hops.pop_front()
		if task.hops.is_empty():
			_receive(letter,task,recipient,action)
		else:
			task.from = recipient
			task.custody = action.term
			task.stage = "relay"
			task.tries = 0
			s.enqueue(task,s.now)
		return
	_event(task,"emitted")
	var emission := {"through":s.roster.frontier.call(),"at":s.now,"attempt":task.attempt,"channel":task.channel,"term":action.term,"position":s.view.position(action.subject),"effect":effect,"subject":action.subject,"actor":action.actor}
	if task.stage == "relay":
		task.erase("next")
		_travel(task,emission)
		return
	emission.tries = task.tries
	if letter.has("sample"):
		emission.fields = s.sharing.emittable(letter.sample)
	letter.emitted.get_or_add(task.part,[]).append(emission)
	if task.part + 1 < letter.units.size():
		_schedule(letter,task.attempt,task.part+1)
	if rule.mode == "shout":
		return
	var audience: Array = letter.audience if letter.target.kind != "post" else s.roster.audience.call(letter.target,s.now)
	if letter.persistent and letter.target.kind == "group":
		audience = s.roster.audience.call(letter.target,s.now)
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
	host.roster.deposit.call(letter.target.id,id,task.until)
	_event(task,"awaiting_holder")

func connected(row: Dictionary) -> bool:
	return not path_window(row).is_empty()

func path_window(row: Dictionary) -> Dictionary:
	var s = host
	var initial: Dictionary = s.contact_window(row.actor,row.channel,"send",row.target)
	if initial.is_empty(): return {}
	var rule: Dictionary = s.catalog.channels[row.channel]
	var best := {}
	for receiver in s.roster.audience.call(row.target,s.now):
		if receiver=="" or not s.authority.receiving(receiver,row.target,row.channel,s.now):
			continue
		for path in rule.get("routes",[[]]):
			if receiver in path or row.actor in path: continue
			var origin: String = row.actor
			var delay := 0
			var expiry: int = initial.until
			var open := true
			for hop in path+[receiver]:
				var link: Dictionary = s.view.link(rule,origin,hop)
				if link.is_empty():
					open = false
					break
				delay += link.delay
				for op in (["receive"] if hop==receiver else ["receive","relay"]):
					var window: Dictionary = s.contact_window(hop,row.channel,op,row.target)
					if window.is_empty() or (op=="relay" and not s.authority.allows(hop,op,row.channel,s.now)):
						open = false
						break
					if window.until>s.now and (expiry<0 or expiry>window.until): expiry = window.until
				if not open: break
				origin = hop
			if open and (best.is_empty() or delay<best.delay):
				best = {"delay":delay,"until":expiry}
	return best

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
		var actor: String = host.roster.holder.call(letter.target.id,host.now)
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

func _receive(letter: Dictionary, task: Dictionary, actor: String, action: Dictionary) -> void:
	var term: int = action.term
	var s = host
	if term != s.term_for(actor).get("term") or not s.authority.receiving(actor,letter.target,task.channel,s.now):
		return
	var key := JSON.stringify([letter.id,actor,task.part])
	var occurrence := {"actor":actor,"term":term,"at":s.now,"channel":task.channel,"through":s.roster.frontier.call()}
	if returns.has(key) and (letter.has("ack") or letter.has("sample")):
		_event(task,"redelivery")
		return
	if letter.has("ack"):
		returns[key] = ""
		var ack: Dictionary = letter.ack
		var parent: Dictionary = s.records.originals[ack.original]
		if actor == parent.actor and term == parent.term:
			if parent.role=="D5": s.returned(actor,term,ack)
			s.post(actor,term,parent.role,"returned",{"attempt":ack.attempt,"event":ack.event,"at":ack.at,"device":ack.device})
		return
	if letter.has("sample"):
		s.arrival(actor,term,letter,task.part,task.channel)
		returns[key] = {"term":term,"at":s.now,"attempt":task.attempt,"actor":actor,"original":letter.id}
		s.sharing.arrive(letter,actor,term,task.attempt)
		return
	var doc: Dictionary = s.records.accept(letter,actor,term,task,s.now)
	if doc.is_empty(): return
	var piece: Dictionary = doc.parts[task.part]
	var address := JSON.stringify([actor,term,task.attempt])
	var received: Dictionary = piece.get_or_add("deliveries",{})
	if received.has(address): return
	occurrence.attempt = task.attempt
	received[address] = occurrence
	# The original recipient owns the one copy index. A new hearing
	# belongs to its listener, even if the post has retained this text.
	if returns.has(JSON.stringify([letter.id,piece.recipient,task.part])):
		_event(task,"redelivery")
		s.arrival(actor,term,letter,task.part,task.channel)
		s.reading.remind(doc.id,actor,term,task.part)
		return
	returns[key] = doc.id
	piece.through = occurrence.through
	if action.get("device")==true:
		piece.endpoint = {"item":action.item,"host":action.host,"epoch":action.epoch,"subject":action.subject}
	s.reading.receive(letter,task,doc)

# Telemetry has one transport unit. A source record alone proves no arrival.
func received_sample(id: String, actor: String, term: int, at: int) -> Dictionary:
	var letter: Dictionary = host.records.originals.get(id,{})
	var received = returns.get(JSON.stringify([id,actor,0]))
	if not received is Dictionary or not received.get("attempt") is String or received.get("term") != term or received.get("at") != at or received.get("actor") != actor or received.get("original") != id:
		return {}
	if letter.get("id") != id or not letter.get("sample") is Dictionary or not letter.get("until") is int or at >= letter.until:
		return {}
	return sent_sample(letter,received.attempt) if emitted_unit(letter,received.attempt,letter.channel,at) else {}

func sent_sample(letter: Dictionary, attempt: String) -> Dictionary:
	var result: Dictionary = letter.sample.duplicate(true)
	for emission in letter.emitted.get(0,[]):
		if emission.attempt==attempt:
			for field in result.fields.keys():
				if field not in emission.get("fields",result.fields.keys()): result.fields.erase(field)
			return result
	return {}

func emitted_unit(letter: Dictionary, attempt_id: String, channel: String, at: int, part := 0) -> bool:
	var attempt: Dictionary = host.records.attempts.get(attempt_id,{})
	if attempt.get("original") != letter.id or attempt.get("id") != attempt_id or not letter.get("attempts") is Array or attempt_id not in letter.attempts:
		return false
	if not attempt.get("at") is int or not letter.get("sent_at") is int or attempt.at < letter.sent_at or at > host.now:
		return false
	var emitted = letter.get("emitted",{})
	if not emitted is Dictionary or not emitted.get(part) is Array:
		return false
	for event in emitted[part]:
		if not event is Dictionary or not event.get("at") is int or event.at < attempt.at or event.at > at or event.at >= letter.until:
			continue
		if event.get("actor") != letter.actor or event.get("term") != letter.term or event.get("channel",letter.channel) != channel:
			continue
		if event.get("attempt") == attempt_id or (not event.has("attempt") and letter.attempts.size() == 1):
			return _sent_on(letter,channel,event.get("tries",0))
	return false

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
	if task.stage == "receive" and task.hops.size() == 1 and task.until > host.now:
		var letter := _letter(task)
		if letter.target.kind == "post" and host.roster.holder.call(letter.target.id,host.now) != task.hops.front():
			task.stage = "flight"
			host.enqueue(task,host.now)
			return
	if reason not in ["withdrawn","expired","interrupted"] and host.now < task.until:
		var grant: Dictionary = host.term_for(task.from) if task.stage == "send" else {}
		var channel := _retry(_letter(task),task.channel,task.tries,grant)
		if channel != "":
			task.channel = channel
			task.tries += 1
			_defer(task,"retry")
			return
	if task.stage=="send":
		host.records.attempts[task.attempt].failed = true
	_event(task,reason)

func update() -> void:
	for key in deposits.keys():
		var row: Dictionary = deposits[key]
		var actor: String = host.roster.holder.call(row.post,host.now)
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
	return {"deposits":deposits,"en_route":en_route,"returns":returns}

# Only the original sender can switch media. Retries share one counter
# across switches, even when an alternative is not allowed.
func _retry(letter: Dictionary, channel: String, tries: int, grant: Dictionary) -> String:
	var rule: Dictionary = host.catalog.channels[channel]
	if tries >= rule.get("retries",0):
		return ""
	var choices: Array = rule.get("alternatives",[])
	if tries < choices.size() and not grant.is_empty() and not letter.has("action_ref") and not letter.has("sample") and not letter.has("ack"):
		if letter.get("kind")=="appointment" and not preload("../resources/personnel_catalog.gd").appointment_medium(host.catalog.channels[choices[tries]]): return channel
		if host.authority.sender(grant,letter.target,choices[tries]):
			return choices[tries]
	return channel

func _sent_on(letter: Dictionary, channel: String, tries) -> bool:
	if not tries is int or tries<0 or not host.catalog.channels.has(letter.get("channel")):
		return false
	var current: String = letter.channel
	if tries>0:
		var terms: Dictionary = host.roster.history_at.call(host.now).get("terms",{})
		var grant: Dictionary = terms.get(letter.actor,{}).get(letter.term,{}).get("grant",{})
		for index in tries:
			current = _retry(letter,current,index,grant)
			if current == "":
				return false
	return current == channel

func recognizes(task, action := {}) -> bool:
	if not task is Dictionary or not host.catalog.channels.has(task.get("channel")):
		return false
	var attempt: Dictionary = host.records.attempts.get(task.get("attempt"),{})
	if attempt.is_empty() or attempt.get("id") != task.attempt:
		return false
	var letter: Dictionary = host.records.originals[attempt.original]
	if not task.get("tries") is int or task.tries<0 or not letter.get("target") is Dictionary or not letter.get("until") is int:
		return false
	if not letter.get("attempts") is Array or task.attempt not in letter.attempts or not letter.get("units") is Array:
		return false
	if not task.get("part") is int or task.part < 0 or task.part >= letter.units.size():
		return false
	var unit = letter.units[task.part]
	if not unit is Dictionary or not unit.get("text") is String or task.get("until") != mini(letter.until,unit.get("until",letter.until)):
		return false
	if not task.get("from") is String or task.get("stage") not in ["send","flight","relay","receive"]:
		return false
	if task.stage == "send":
		if not _sent_on(letter,task.channel,task.tries) or task.from != letter.actor or (not action.is_empty() and action.get("term") != letter.term):
			return false
	else:
		if not emitted_unit(letter,task.attempt,task.channel,host.now,task.part):
			return false
		if not task.get("hops") is Array or task.hops.is_empty() or not task.hops.front() is String or not attempt.get("routes") is Dictionary:
			return false
		var route = attempt.routes.get(task.get("route"))
		if not route is Array or route.size() < task.hops.size():
			return false
		var index: int = route.size() - task.hops.size()
		if task.from != (letter.actor if index == 0 else route[index-1]):
			return false
		# A post may redirect its final leg to the replacement holder.
		if (task.hops.size() > 1 or letter.target.kind != "post") and route.slice(index) != task.hops:
			return false
		if task.stage == "relay" and (index == 0 or not task.get("custody") is int or (not action.is_empty() and task.custody != action.get("term"))):
			return false
	if task.has("recipient") and task.recipient != letter.target:
		return false
	return action.is_empty() or (task.stage != "flight" and task.get("recipient") == letter.target)

func matches_arrival(row: Dictionary) -> bool:
	var ref = returns.get(JSON.stringify([row.original,row.actor,row.part]))
	if ref is Dictionary:
		return ref.term == row.term and ref.at == row.at and host.records.originals[row.original].channel == row.channel
	var letter: Dictionary = host.records.originals.get(row.original,{})
	if letter.is_empty(): return false
	var doc: Dictionary = host.records.docs.get(host.records.delivered.get(Records._address(letter,row.actor)),{})
	var part: Dictionary = doc.get("parts",{}).get(row.part,{})
	if part.is_empty(): return false
	if part.recipient==row.actor and part.term==row.term and part.arrived==row.at and part.channel==row.channel: return true
	return part.get("deliveries",{}).values().any(func(d):return d.actor==row.actor and d.term==row.term and d.at==row.at and d.channel==row.channel)

# Originals, unlike transcriptions, require a real transport receipt.
func _copies_match() -> bool:
	var terms: Dictionary = host.roster.history_at.call(host.now).get("terms",{})
	var copies := 0
	for doc in host.records.docs.values():
		if doc.has("parent"):
			continue
		var letter: Dictionary = host.records.originals[doc.original]
		for index in doc.parts:
			var piece: Dictionary = doc.parts[index]
			if not piece.get("recipient") is String or not piece.get("term") is int or not piece.get("arrived") is int:
				return false
			if not host.catalog.channels.has(piece.channel) or piece.arrived >= letter.until or not Records.visible(doc,piece.recipient,index,piece.arrived):
				return false
			if letter.target.kind != "post" and not letter.persistent and (piece.recipient != doc.recipient or piece.recipient not in letter.audience):
				return false
			var receiver: Dictionary = terms.get(piece.recipient,{}).get(piece.term,{})
			if not host.roster.held_at.call(receiver,piece.arrived,piece.get("through",-1)) or not host.authority.recipient(receiver.grant,letter.target,piece.channel):
				return false
			if not emitted_unit(letter,piece.attempt,piece.channel,piece.arrived,index):
				return false
			if returns.get(JSON.stringify([letter.id,piece.recipient,index])) != doc.id:
				return false
			for address in piece.get("deliveries",{}):
				var delivery: Dictionary = piece.deliveries[address]
				if not delivery.has_all(["actor","term","attempt","at","channel","through"]): return false
				if address!=JSON.stringify([delivery.actor,delivery.term,delivery.attempt]): return false
				var hearer: Dictionary = terms.get(delivery.actor,{}).get(delivery.term,{})
				if not host.roster.held_at.call(hearer,delivery.at,delivery.through): return false
				if not host.authority.recipient(hearer.grant,letter.target,delivery.channel): return false
				if delivery.at<piece.arrived or delivery.at>=letter.until or not Records.visible(doc,delivery.actor,index,delivery.at): return false
				if not emitted_unit(letter,delivery.attempt,delivery.channel,delivery.at,index): return false
			copies += 1
	for ref in returns.values():
		if ref is String and not ref.is_empty():
			copies -= 1
	return copies == 0

func restore(data: Dictionary) -> bool:
	for key in capture():
		if not data.get(key) is Dictionary:
			return false
		set(key,data[key])
	if not _copies_match():
		return false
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
