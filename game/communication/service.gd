extends "../runtime/work.gd"
## B1 owns communication time and records. Physical work commits in E2.
const Vault = preload("../runtime/vault.gd")
const Journal = preload("journal.gd")
const Records = preload("records.gd")
const FORMAT := "battle-message-delivery/1"
var catalog
var roster
var authority = preload("../action/communication_authority.gd").new()
var view = preload("../world/communication_view.gd").new()
var operations
var records = Records.new()
var journal = Journal.new()
var network
var reading
var sharing
var _coverage = preload("coverage.gd").new()
var _display
var _roles
var _spoken := {}
var can_emit: Callable
var letter_scope: Callable
var appointment_valid: Callable
var progress_valid: Callable
var _reply: Callable
var _heard := {}
var _command_arrivals := {}
var _arrivals := {}

func connect_command(settings, directory, feedback: Callable) -> Dictionary:
	_display = settings
	_roles = directory
	_reply = feedback
	return {"links":coverage,"ack":_coverage.confirm,"shared":reports,"delivery":command_arrivals,
		"send":send_authorized,"valid":available_reply,"heard":heard}

func coverage() -> Dictionary:
	return _coverage.resolve(self,_roles,_display,now)

func reports(scope: Dictionary) -> Dictionary:
	return sharing.reports(scope,_display.rules.stale,_arrivals)

func send_authorized(grant: Dictionary, message: Dictionary, caller: String) -> Dictionary:
	var scope := grant.duplicate()
	if not grant_current(scope): return {"status":"obsolete"}
	if message.get("kind")=="appointment" and not preload("../resources/personnel_catalog.gd").appointment_medium(catalog.channels.get(message.get("channel"),{})): return {"status":"unavailable"}
	if caller!="D1" and scope.has("document"): return {"status":"forbidden"}
	if caller!="D5" and scope.has("issuance"): return {"status":"forbidden"}
	scope.role = caller
	scope.owner = scope.role
	scope.get_or_add("post","")
	scope.run = facts.cursor().run
	return request(scope,"submit",message.duplicate(true),"")

func arrival(actor: String, term: int, letter: Dictionary, part: int, channel: String) -> void:
	for endpoint in _display.stations:
		if endpoint.channel!=channel or _roles.holder.call(endpoint.post,now).get("actor")!=actor: continue
		if letter.target.kind=="post" and letter.target.id!=endpoint.post: continue
		var key := JSON.stringify([letter.id,actor,term,part])
		if _arrivals.has(key): continue
		var id := Vault.identity()
		_arrivals[key] = id
		_command_arrivals[id] = {"actor":actor,"term":term,"at":now,"post":endpoint.post,
			"original":letter.id,"part":part,"channel":channel}

func command_arrivals(scope: Dictionary) -> Dictionary:
	var result := {}
	for id in _command_arrivals:
		var row: Dictionary = _command_arrivals[id]
		var letter: Dictionary = records.originals[row.original]
		if scope.get("actor")!=row.actor or scope.term!=row.term or now>=letter.retain: continue
		if not authority.receiving(row.actor,letter.target,row.channel,now): continue
		result[id] = {"post":row.post,"at":row.at,"sent":letter.sent_at,"observed":letter.observed,"until":letter.retain}
	return result

func _restore_arrivals() -> bool:
	_arrivals.clear()
	for id in _command_arrivals:
		var row = _command_arrivals[id]
		if not row is Dictionary or not catalog.channels.has(row.get("channel")) or not records.originals.has(row.get("original")):
			return false
		var key := JSON.stringify([row.original,row.actor,row.term,row.part])
		if _arrivals.has(key):
			return false
		if catalog.channels[row.channel].mode=="shout":
			var heard_key := JSON.stringify([row.original,row.actor,row.term])
			if _heard.get(heard_key,{}).get(row.part)!={"at":row.at,"channel":row.channel}:
				return false
		elif not network.matches_arrival(row):
			return false
		_arrivals[key] = id
	return true

func available_reply(report: Dictionary, at: int) -> bool:
	return now==at and valid(report.guard)

func heard(actor: String, receipt: Array, at: int, fragment: String) -> void:
	if receipt.size()!=4 or not catalog.channels.has(receipt[3]): return
	var channel: String = receipt[3]
	var letter: Dictionary = records.originals.get(receipt[0],{})
	var grant := term_for(actor)
	if letter.is_empty() or grant.is_empty() or at>=letter.retain: return
	if not authority.receiving(actor,letter.target,channel,at): return
	var key := JSON.stringify([letter.id,actor,grant.term])
	var complete: Dictionary = _heard.get_or_add(key,{})
	if not complete.has(receipt[1]) or not _arrivals.has(JSON.stringify([letter.id,actor,grant.term,receipt[1]])):
		complete[receipt[1]] = {"at":at,"channel":channel}
	# B2 alone publishes heard words. A hearing receipt cannot establish identity.
	if catalog.channels[channel].mode=="voice" and catalog.channels[channel].get("authenticated",false):
		var doc: Dictionary = records.docs.get(records.delivered.get(Records._address(letter,actor)),{})
		var received: Dictionary = doc.get("parts",{}).get(receipt[1],{})
		if received.is_empty(): return
		var accepted: Dictionary = received.get("deliveries",{}).get(JSON.stringify([actor,grant.term,receipt[2]]),{})
		if accepted.get("actor")==actor and accepted.term==grant.term and accepted.channel==channel and accepted.at<=at:
			_spoken[fragment] = {"actor":actor,"term":grant.term,"doc":doc.id,"part":receipt[1],"at":at,"attempt":receipt[2]}
	if catalog.channels[channel].mode=="shout":
		arrival(actor,grant.term,letter,receipt[1],channel)
	if letter.role=="D3" and letter.has("assessment") and complete.size()==letter.units.size() and catalog.channels[channel].get("authenticated",false):
		_adopt_assessment(letter,actor,grant.term,{"actor":actor,"term":grant.term,"until":letter.retain})
	if letter.kind in ["reply","button","correction"] and letter.has("relation"):
		var parent: Dictionary = records.originals[letter.relation]
		if parent.role=="D5" and actor==parent.actor and grant.term==parent.term:
			_reply.call(parent.attempts.front(),actor,grant.term,{"event":letter.kind,"text":letter.units[receipt[1]].text,
				"at":at,"part":receipt[1],"guard":{"actor":actor,"term":grant.term,"until":letter.retain}},at)

func _adopt_assessment(letter: Dictionary, actor: String, term: int, guard: Dictionary) -> void:
	var data: Dictionary = letter.assessment
	_reply.call(data.attempt,actor,term,{"event":"assessment","at":data.at,"text":letter.units.front().text,
		"assessment":data,"version":data.revision,"guard":guard.duplicate(true)},now)

func adopt_piece(letter: Dictionary, actor: String, term: int, doc: Dictionary, piece: Dictionary, guard: Dictionary) -> void:
	if letter.role=="D3" and letter.has("assessment") and not doc.has("parent") and letter.units.size()==1:
		_adopt_assessment(letter,actor,term,guard)
	if letter.kind in ["reply","button","correction"] and letter.has("relation") and not doc.has("parent"):
		var parent: Dictionary = records.originals[letter.relation]
		if parent.role=="D5":
			_reply.call(parent.attempts.front(),actor,term,{"event":letter.kind,"text":piece.text,"part":piece.part,
				"version":piece.version,"at":now,"guard":guard.duplicate(true)},now)

func returned(actor: String, term: int, ack: Dictionary) -> void:
	_reply.call(ack.attempt,actor,term,{"event":ack.event,"at":ack.at,"device":ack.device},now)

var phase := "preparing"
var waiting := []
var working := {}
var claims := {}
var serial := 0
var next_round: Callable
var alarm := ""
var fault := ""
var started := false
var ports
var now: int:
	get: return facts.cursor().at

func _init(appointments, channels) -> void:
	roster = appointments
	catalog = channels

func input_for(role: String) -> Callable:
	return ports.for_owner(role) if ports != null and ports.authorized(role) else Callable()

func configure(content: Dictionary, slots, equipment, samples: Callable, recognize: Callable, issuers: Dictionary, restoring: bool) -> String:
	if facts == null or clock == null or not recognize.is_valid():
		return "B1/missing_input"
	view.reader = facts
	operations = preload("../action/media_operation.gd").new("B1",facts,slots,equipment,recognize)
	var modules: Dictionary = content.get("modules",{})
	if modules.get("B1",{}).get("version",1) != 1:
		return "B1/version"
	authority.appointments = roster
	for grant in roster.terms.call().values():
		for channel in grant.get("channels",[]):
			if not catalog.channels.has(channel):
				return "G6/unknown_channel"
	ports = preload("permissions.gd").new(self,issuers)
	network = preload("network.gd").new(self)
	reading = preload("access.gd").new(self)
	sharing = preload("sharing.gd").new(self)
	var error: String = sharing.configure(modules.get("E1",{}).get("subscriptions",[]),restoring)
	if error != "": return error
	if not samples.is_valid() or not samples.call(sharing.connect_instruments):
		return "B1/sample_access"
	return ""

# Internal B1 facts for U10. Read-only and directional, with the same
# physical checks as real work. No transmission, occupancy or feedback.
func contact_window(actor: String, channel: String, op: String, target: Dictionary) -> Dictionary:
	var rule: Dictionary = catalog.channels.get(channel,{})
	if rule.is_empty() or op not in ["send","relay","receive","sample"] or phase!="running":
		return {}
	var actual: Dictionary = operations.device.available(actor,channel,rule,op,now,target)
	if ((op=="send" or rule.mode=="courier") and not operations.view.operating(actor,op)) or actual.is_empty() or actual.has("status"):
		return {}
	return {"at":now,"seq":facts.cursor().seq,"until":actual.get("until",-1),"term":term_for(actor).term,
		"epoch":actual.get("epoch",0),"mode":actual.get("mode",rule.mode),"precision":actual.get("precision",0)}

func term_for(actor: String) -> Dictionary:
	return roster.active.call(actor,now)

func grant_current(scope: Dictionary) -> bool:
	var term := term_for(scope.actor)
	return scope.term == term.get("term") and scope.get("until",now+1) > now and (scope.get("post","") == "" or scope.post in term.get("posts",[]))

func request(scope: Dictionary, op: String, args: Dictionary, token: String) -> Dictionary:
	if phase != "running" or not grant_current(scope) or scope.run != facts.cursor().run:
		return {"status":"obsolete"}
	if op == "delivery" and scope.owner in ["C1","C3"]:
		return {"status":"forbidden"}
	if args.has("page"):
		if op not in ["notice","delivery","returned","portions","withdrawals","process"] or op == "process" and scope.role != "X3":
			return {"status":"forbidden"}
		journal.prune(valid)
		var address := Journal.address(scope.actor,scope.term,scope.owner,op)
		if op=="process": return reading.processing_page(scope,address,args,token)
		var page: Dictionary = journal.page(address,args,token,now)
		if op=="portions": reading.resolve_live(page)
		return page
	if scope.owner=="X3":
		if op not in ["result","cancel"] or args.get("request")!=scope.evidence.process: return {"status":"forbidden"}
		var outcome: Dictionary = reading.input(scope,op,args)
		if outcome.status=="accepted": _wake(now)
		return outcome
	if op == "rebind":
		var allowed := []
		for ref in roster.rebind.call(scope.actor,scope.post,now):
			var doc: Dictionary = records.docs.get(ref,{})
			if not doc.is_empty() and reading.can_use(scope.actor,doc):
				allowed.append(ref)
		return {"status":"ok","references":allowed}
	if not args.get("id") is String or args.id.is_empty() or not args.get("generation",1) is int:
		return {"status":"invalid_request"}
	var key := Journal.request_key(scope,op,args)
	var prior: Dictionary = journal.requests.get(key,{})
	if not prior.is_empty():
		if prior.args != args:
			return {"status":"conflict"}
		if op == "reference" and not reading.permitted(scope,args,prior.reply):
			return {"status":"unavailable"}
		return prior.reply
	var reply := _act(scope,op,args)
	if reply.status=="busy": return reply
	journal.record_request(key,scope,op,args,reply,now)
	journal.log_event("request",now,{"key":key,"status":reply.status})
	_wake(now)
	return reply

func _act(scope: Dictionary, op: String, args: Dictionary) -> Dictionary:
	match op:
		"submit","retry","withdraw": return network.input(scope,op,args)
		"notice","inspect","open","resume","stop","reference","process","result","cancel":
			return reading.input(scope,op,args)
		"subscribe","revoke","sample": return sharing.input(scope,op,args)
		"deposit":
			if roster.deposited.call(scope.post,args.id,now):
				return {"status":"stored"}
	return {"status":"forbidden"}

func valid(guard: Dictionary) -> bool:
	if not grant_current(guard):
		return false
	if guard.has("doc"):
		var doc: Dictionary = records.docs.get(guard.doc,{})
		if doc.is_empty() or not reading.can_use(guard.actor,doc,guard.get("use","read"),guard.get("part",-1),guard.get("channel","")):
			return false
		if guard.has("processing") and not authority.allows(guard.actor,guard.processing,doc.parts[guard.part].channel,now):
			return false
	elif guard.has("channel") and not authority.allows(guard.actor,"read",guard.channel,now):
		return false
	if guard.has("process") and not reading.pending.has(guard.process):
		return false
	if guard.has("subscription") and not sharing.visible(guard):
		return false
	return true

func post(actor: String, term: int, role: String, use: String, data: Dictionary, guard: Dictionary = {}) -> void:
	journal.append(Journal.address(actor,term,role,use),now,data,guard)

func enqueue(task: Dictionary, due: int) -> void:
	serial += 1
	task.due = due
	task.sequence = serial
	waiting.append(task)

func _wake(due: int) -> void:
	if phase != "running":
		return
	if due<=now:
		next_round.call(true)
		return
	if alarm == "": alarm = "deadline"
	var ticket: Dictionary = clock.earlier(alarm,maxi(now,due),{"alarm":true})
	if ticket.status != "scheduled":
		fault = "B1/" + ticket.status

var _resume_pages := false

func collect() -> void:
	if phase=="running" and _resume_pages:
		_resume_pages = false
		_wake(now)
	if not started:
		started = true
		_wake(now)
	_claim()

func _claim() -> void:
	for envelope in facts.inbox():
		if claims.has(envelope.id):
			continue
		var id: String = envelope.data.work
		if not working.has(id):
			fault = "B1/unowned_emission"
			return
		var result: Dictionary = clock.plan("take/" + id,0,now,{"claim":envelope.id,"work":id,"subject":envelope.subject})
		if result.status != "scheduled":
			fault = "B1/claim"
			return
		claims[envelope.id] = id

var pending_media := {}

func start(task: Dictionary) -> void:
	var request: Dictionary = _owner(task).operation(task)
	var rule: Dictionary = catalog.channels[task.channel]
	var id := Vault.identity()
	pending_media[id] = task
	var guard := func(action): return pending_media.has(id) and action.due<task.until and _permitted(task,action)
	var launch: Dictionary = operations.begin(_receive.bind(id),guard,id,request.actor,task.channel,rule,request.op,facts.cursor(),request.manual,task.get("recipient",{}),request.extra)
	if launch.status!="pending":
		pending_media.erase(id)
		_owner(task).started(task,launch.status)

func _receive(status: String, action: Dictionary, id: String) -> bool:
	if not pending_media.has(id): return false
	var task: Dictionary = pending_media[id]
	pending_media.erase(id)
	if action.due>=task.until: status = "expired"
	if status=="started":
		if action.op in ["display","alert"]: action.contact = Vault.identity()
		var result: Dictionary = clock.plan(id,0,action.due,{"work":id})
		if result.status=="scheduled":
			working[id] = {"task":task,"action":action}
			journal.log_event("started",now,{"operation":action,"work":task})
		else: status = result.status
	_owner(task).started(task,status)
	var next := _next_wake()
	if next>=0: _wake(next)
	return status=="started"

func stop_read(key: String) -> String:
	for id in pending_media.keys():
		if pending_media[id].get("read")==key:
			operations.finish(id)
			pending_media.erase(id)
	for id in working.keys():
		if working[id].task.get("read")!=key: continue
		interrupt(id,"cancelled")
		if working.has(id): return "stopping"
	waiting = waiting.filter(func(task): return task.get("read")!=key)
	return "stopped"

func prepare(job: Dictionary, at: int) -> Dictionary:
	if job.data.has("alarm"):
		return reject("due")
	if job.data.has("interrupted"):
		var interrupted: Dictionary = job.data.interrupted
		var sound = operations.interrupted_sound(interrupted,at,catalog.channels[interrupted.channel])
		return {"group":sound} if sound!=null else reject("silent")
	if job.data.has("claim"):
		var ack = facts.begin(job.id,job.data.subject,"adopt",facts.cursor())
		ack.acknowledge(job.data.claim)
		return {"group":ack}
	var pending: Dictionary = working[job.id]
	var action: Dictionary = pending.action
	var task: Dictionary = pending.task
	if not _permitted(task,action):
		return reject("interrupted")
	var cut := {"run":facts.cursor().run,"seq":action.seq,"at":action.start}
	var group = facts.begin(job.id,action.subject,"communication/" + action.op,cut)
	group.valid_until = task.until - 1
	if not operations.contribute(group,action,catalog.channels[task.channel],at):
		return reject("interrupted")
	group.deliver("B1",{"work":job.id,"attempt":task.get("attempt",""),"unit":task.get("part",-1)})
	return {"group":group}

func _permitted(task: Dictionary, action: Dictionary) -> bool:
	if now >= task.until:
		return false
	if task.has("guard") and not valid(task.guard):
		return false
	if task.domain=="reading" and (task.guard.has("endpoint") or task.stage in ["transcribe","summarize"]) and not reading.source_device(task,action): return false
	if task.domain=="reading" and records.docs.get(task.doc,{}).has("parent"):
		if not reading.same_device(task,action): return false
		if task.stage=="store" and not authority.allows(action.actor,"store",task.channel,now): return false
	if task.domain == "reading" and task.stage in ["record","transcribe","summarize"] and not authority.allows(action.actor,task.stage,task.channel,now):
		return false
	if task.domain == "sharing":
		return sharing.active(task)
	if task.domain == "network":
		return network.permitted(task)
	return true

func _owner(task: Dictionary):
	match task.domain:
		"network": return network
		"sharing": return sharing
	return reading

func settled(job: Dictionary, reply: Dictionary) -> void:
	if job.data.has("interrupted"):
		if reply.status not in ["applied","already_applied","silent"]: fault = "required/B1/partial_sound"
		return
	if job.data.has("alarm"):
		alarm = ""
		return
	var id: String = job.data.work
	var entry: Dictionary = working[id]
	var accepted: bool = reply.status in ["applied","already_applied"]
	if job.data.has("claim"):
		if not accepted:
			fault = "B1/claim/" + reply.status
			return
		claims.erase(job.data.claim)
		working.erase(id)
		_owner(entry.task).completed(entry.task,entry.action,entry.effect)
		return
	operations.finish(id)
	if not accepted:
		_end_utterance(entry.action)
		working.erase(id)
		_owner(entry.task).failed(entry.task,reply.status)
		return
	entry.effect = reply.effect
	journal.log_event("committed",now,{"id":id,"effect":reply.effect,"operation":entry.action.op})
	_claim()

func withdrawal(key: String, ids: Array, cut: Dictionary) -> bool:
	var parts := []
	for entry in working.values():
		var action: Dictionary = entry.action
		if entry.has("effect") or not action.has("speech") or action.start>=cut.at: continue
		if action.actor not in ids and action.subject not in ids: continue
		var fragment = operations.interrupted_sound(action,cut.at,catalog.channels[action.channel])
		fragment.record.withdrawal = {"group":key,"speaker":action.actor}
		parts.append(fragment)
	return facts.deposit_exit(key,parts)

func _end_utterance(action: Dictionary) -> void:
	# The departure bundle already contains the audible part of the utterance.
	if facts.read(action.actor,[]).status=="retired" or facts.read(action.subject,[]).status=="retired": return
	if not action.has("speech") or now<=action.start: return
	var emission := {"id":action.id,"actor":action.actor,"subject":action.subject,"seq":action.seq,
		"channel":action.channel,"start":action.start,"op":action.op,"speech":""}
	var job: Dictionary = clock.plan("sound/"+action.id,0,now,{"interrupted":emission})
	if job.status!="scheduled": fault = "required/B1/partial_sound"

func interrupt(id: String, reason: String) -> void:
	if not working.has(id) or working[id].has("effect"):
		return
	var ticket: Dictionary = clock.result(id)
	if ticket.status == "pending" and clock.cancel(ticket) == "cancelled":
		var entry: Dictionary = working[id]
		_end_utterance(entry.action)
		operations.finish(id)
		working.erase(id)
		_owner(entry.task).failed(entry.task,reason)

static func earlier(a: Dictionary,b: Dictionary) -> bool:
	if a.get("priority",0) != b.get("priority",0):
		return a.get("priority",0) > b.get("priority",0)
	return a.sequence < b.sequence

func advance(cut: Dictionary, _round: int) -> String:
	if phase != "running" or not fault.is_empty():
		return fault
	for id in working.keys():
		var job: Dictionary = working[id]
		if not job.has("effect") and (not _permitted(job.task,job.action) or not operations.eligible(job.action,catalog.channels[job.task.channel],now)):
			interrupt(id,"interrupted")
	reading.update()
	network.update()
	sharing.update()
	journal.prune(valid)
	return fault

var action_grant: Callable
var action_attempts := {}
var action_declined := {}
var _last_batch := -1

func _decisions(keys: Array) -> Dictionary:
	var receipts := {}
	for key in keys:
		if action_attempts.has(key): receipts[key] = {"attempt":action_attempts[key]}
		elif action_declined.has(key): receipts[key] = action_declined[key].duplicate()
	return {"error":fault,"receipts":receipts}

func action_send(cut: Dictionary, serial_id: int, keys: Array, withdrawals: Dictionary) -> Dictionary:
	if phase!="running" or _last_batch==serial_id: return _decisions(keys)
	for key in withdrawals:
		if action_attempts.get(key)!=withdrawals[key]: return {"error":"unknown_send_attempt","receipts":{}}
		var id: String = action_attempts[key]
		if not records.attempts[id].get("stopped",false):
			records.attempts[id].stopped = true
			for active in working.keys():
				var task: Dictionary = working[active].task
				if task.get("attempt")==id and task.stage=="send": interrupt(active,"withdrawn")
	for key in keys:
		if action_attempts.has(key) or action_declined.has(key): continue
		var grant: Dictionary = action_grant.call(key,"")
		if grant.is_empty():
			action_declined[key] = {"reason":"withdrawn","at":cut.at}
			continue
		var scope := {"role":"D1","owner":"D1","action_ref":key,"evidence":grant.evidence,"actor":grant.actor,"term":grant.term}
		if not grant_current(scope):
			action_declined[key] = {"reason":"obsolete","at":cut.at}
			continue
		var response: Dictionary = network.input(scope,"submit",grant.message)
		if response.status!="accepted":
			action_declined[key] = {"reason":response.status,"at":cut.at}
			continue
		action_attempts[key] = response.attempt
		if action_grant.call(key,response.attempt).is_empty(): records.attempts[response.attempt].stopped = true
	_last_batch = serial_id
	var due := waiting
	waiting = []
	due.sort_custom(earlier)
	for task in due:
		if task.until <= cut.at:
			_owner(task).failed(task,"expired")
		elif task.due > cut.at:
			waiting.append(task)
		else:
			_owner(task).dispatch(task)
	var wake := _next_wake()
	if wake >= 0:
		_wake(wake)
	return _decisions(keys)

func _next_wake() -> int:
	var wake := -1
	for task in waiting:
		var edge := mini(task.due,task.until)
		if wake < 0 or edge < wake:
			wake = edge
	for edge in reading.deadlines() + sharing.deadlines() + network.deadlines():
		if edge > now and (wake < 0 or edge < wake):
			wake = edge
	for term in roster.terms.call().values():
		if term.has("until") and term.until > now and (wake < 0 or term.until < wake):
			wake = term.until
	return wake

func _alarm_consistent() -> bool:
	if not started:
		return alarm.is_empty() and now == 0 and working.is_empty() and waiting.is_empty()
	var due := _next_wake()
	for edge in sharing.deadlines():
		if edge < now:
			return false
		if edge == now:
			due = now
	if alarm.is_empty():
		return due < 0
	var ticket: Dictionary = clock.result(alarm)
	# A new request can already have requested an earlier wake.
	return ticket.status == "pending" and ticket.due >= now and (due < 0 or ticket.due <= due)

func close() -> void:
	phase = "closed"
	if sharing != null: sharing.disconnect_instruments()
	if ports != null:
		ports.close()
	can_emit = Callable()
	appointment_valid = Callable()
	progress_valid = Callable()
	_reply = Callable()
	_roles = null
	if operations != null:
		operations.close()
	operations = null
	view = null
	facts = null
	clock = null

func capture() -> Dictionary:
	var cut: Dictionary = facts.cursor()
	return {"format":FORMAT,"revision":catalog.revision,"point":[cut.seq,cut.at],"started":started,
		"alarm":alarm,"serial":serial,"waiting":waiting,"working":working,"claims":claims,
		"disclosure":{"format":2,"sentences":catalog.sentence_marks,"coverage":_coverage.capture(),"heard":_heard,"spoken":_spoken,"arrivals":_command_arrivals},
		"records":records.capture(),"network":network.capture(),"reading":reading.capture(),
		"sharing":sharing.capture(),"journal":journal.capture(),
		"actions":action_attempts,"declined":action_declined,"execution":operations.capture()}.duplicate(true)

# E3 restores active equipment. Committed work awaiting handoff has
# already released it, but still needs the same original operation.
func _recognizes(task: Dictionary, action := {}, committed := false) -> bool:
	if task.get("domain") not in ["network","reading","sharing"] or not catalog.channels.has(task.get("channel")) or not task.get("until") is int:
		return false
	if not action.is_empty():
		if action.get("channel") != task.channel or not action.get("due") is int or action.due >= task.until:
			return false
		if committed and not operations.device.recognizes(action,catalog.channels[task.channel]):
			return false
		if action.get("recipient",{}) != (task.get("recipient",{}) if action.device else {}):
			return false
	var owner = _owner(task)
	if not owner.recognizes(task,action):
		return false
	if action.is_empty():
		return true
	var request: Dictionary = owner.operation(task)
	if action.actor != request.actor or action.op != request.op or action.manual != request.manual:
		return false
	if request.extra.has("effect") and not catalog.channels[task.channel].get("effects",{}).has(request.extra.effect):
		return false
	if request.op in ["display","alert"]:
		if not action.get("contact") is String or action.contact.is_empty():
			return false
		request.extra.contact = action.contact
	for key in ["speech","utterance","sentence_version","effect","recording","handover","record_bytes","record_until","contact"]:
		if action.has(key) != request.extra.has(key) or action.get(key) != request.extra.get(key):
			return false
	return true

func restore(saved: Dictionary) -> bool:
	if saved == {"empty_history":true}:
		return facts.inbox().is_empty() and not sharing.has_opening()
	var cut: Dictionary = facts.cursor()
	if saved.get("format") != FORMAT or saved.get("point") != [cut.seq,cut.at] or saved.get("revision") != catalog.revision:
		return false
	for key in ["working","claims","records","network","reading","sharing","journal","execution"]:
		if not saved.get(key) is Dictionary:
			return false
	if not saved.get("waiting") is Array or not saved.get("serial") is int or not saved.get("started") is bool or not saved.get("alarm") is String:
		return false
	var state := saved.duplicate(true)
	if state.has("disclosure"):
		var saved_view: Dictionary = state.disclosure
		if saved_view.format!=2 or saved_view.sentences!=catalog.sentence_marks or not _coverage.restore(saved_view.coverage): return false
		_heard = saved_view.heard
		_spoken = saved_view.get("spoken",{})
		_command_arrivals = saved_view.arrivals
	if not records.restore(state.records) or not journal.restore(state.journal,cut.at):
		return false
	if not operations.restore(state.execution,catalog.channels) or not network.restore(state.network) or not reading.restore(state.reading) or not sharing.restore(state.sharing):
		return false
	if not state.get("standing",{}).is_empty(): return false
	for letter in records.originals.values():
		if letter.has("advance"): return false
	action_declined = state.get("declined",{}).duplicate(true)
	action_attempts = state.get("actions",{}).duplicate()
	for key in action_attempts:
		var accepted: Dictionary = records.attempts.get(action_attempts[key],{})
		if records.originals.get(accepted.get("original"),{}).get("action_ref")!=key: return false
	started = state.started
	alarm = state.alarm
	serial = state.serial
	waiting = state.waiting
	working = state.working
	claims = state.claims
	for id in state.execution.actions:
		if not working.get(id) is Dictionary or working[id].get("action") != state.execution.actions[id]:
			return false
	for id in working:
		var entry = working[id]
		if not entry is Dictionary or not entry.get("task") is Dictionary or not entry.get("action") is Dictionary:
			return false
		if entry.action.get("id") != id or entry.has("effect") == state.execution.actions.has(id):
			return false
		if not _recognizes(entry.task,entry.action,entry.has("effect")):
			return false
	for task in waiting:
		if not task is Dictionary or not task.get("due") is int or task.due < now or not _recognizes(task):
			return false
	if not network.within_capacity() or not _restore_arrivals() or not reading.matches_displays(state.execution.reading):
		return false
	_resume_pages = state.reading.pending.keys().any(func(id): return not state.reading.confirmed.has(id))
	return _alarm_consistent()

func history() -> Dictionary:
	if not phase in ["finished","history"]:
		return {"status":"forbidden"}
	var public_events := []
	for event in journal.history:
		if event.event in ["processing","processing_page","prior_processing"]: continue
		if event.event=="released":
			var parts = JSON.parse_string(event.data.address)
			if parts is Array and parts.size()==4 and parts[2]=="X3": continue
		public_events.append(event)
	var copies: Dictionary = records.docs.duplicate(true)
	for doc in copies.values():
		if doc.has("parent"): doc.erase("receipt")
	return {"status":"ok","format":FORMAT,"events":public_events,"transmissions":records.originals,
		"copies":copies,"reads":records.seen,"views":sharing.logs,"roles":roster.changes.call()}.duplicate(true)
