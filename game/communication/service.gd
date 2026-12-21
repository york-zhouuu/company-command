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
var phase := "preparing"
var waiting := []
var working := {}
var claims := {}
var serial := 0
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

func configure(content: Dictionary, slots, equipment, recognize: Callable, issuers: Dictionary, restoring: bool) -> String:
	if facts == null or clock == null or not recognize.is_valid():
		return "B1/missing_input"
	view.reader = facts
	operations = preload("../action/media_operation.gd").new("B1",facts,slots,equipment,roster,recognize)
	var modules: Dictionary = content.get("modules",{})
	if modules.get("B1",{}).get("version",1) != 1:
		return "B1/version"
	var error: String = catalog.freeze(modules.get("G6",{}).get("communication",{}))
	if not error.is_empty():
		return "G6/" + error
	authority.appointments = roster
	error = roster.configure(modules.get("C2",{}).get("appointments",{}), view.alive)
	if not error.is_empty():
		return "C2/" + error
	for grant in roster.terms.values():
		for channel in grant.get("channels",[]):
			if not catalog.channels.has(channel):
				return "G6/unknown_channel"
	ports = preload("../runtime/communication_access.gd").new(self,issuers)
	network = preload("network.gd").new(self)
	reading = preload("access.gd").new(self)
	sharing = preload("sharing.gd").new(self)
	return sharing.configure(modules.get("E1",{}).get("subscriptions",[]),restoring)

# Internal B1 facts for U10. Read-only and directional, with the same
# physical checks as real work. No transmission, occupancy or feedback.
func contact_window(actor: String, channel: String, op: String, target: Dictionary) -> Dictionary:
	var rule: Dictionary = catalog.channels.get(channel,{})
	if rule.is_empty() or op not in ["send","relay","receive","sample"] or phase!="running":
		return {}
	var actual: Dictionary = operations.device.available(actor,channel,rule,op,now,target)
	if actual.is_empty():
		return {}
	return {"at":now,"seq":facts.cursor().seq,"until":actual.get("until",-1),"term":term_for(actor).term,
		"epoch":actual.get("epoch",0),"mode":actual.get("mode",rule.mode),"precision":actual.get("precision",0)}

func bind_instruments(take: Callable) -> Dictionary:
	return sharing.connect_instruments(take)

func term_for(actor: String) -> Dictionary:
	return roster.active(actor,now)

func grant_current(scope: Dictionary) -> bool:
	var term := term_for(scope.actor)
	return scope.term == term.get("term") and scope.get("until",now+1) > now and (scope.get("post","") == "" or scope.post in term.get("posts",[]))

func request(scope: Dictionary, op: String, args: Dictionary, token: String) -> Dictionary:
	if phase != "running" or not grant_current(scope) or scope.run != facts.cursor().run:
		return {"status":"obsolete"}
	if op == "delivery" and scope.owner in ["C1","C3"]:
		return {"status":"forbidden"}
	if args.has("page"):
		if op not in ["notice","delivery","returned","portions","withdrawals","reports","process"] or op == "process" and scope.role != "X3":
			return {"status":"forbidden"}
		journal.prune(valid)
		return journal.page(Journal.address(scope.actor,scope.term,scope.owner,op),args,token,now)
	if op == "rebind":
		var allowed := []
		for ref in roster.rebind(scope.actor,scope.post,now):
			var doc: Dictionary = records.docs.get(ref,{})
			if not doc.is_empty() and authority.can_use(scope.actor,doc,"read",now):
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
	journal.record_request(key,scope,op,args,reply,now)
	journal.log_event("request",now,{"key":key,"status":reply.status})
	_wake(now)
	return reply

func _act(scope: Dictionary, op: String, args: Dictionary) -> Dictionary:
	match op:
		"submit","retry","withdraw": return network.input(scope,op,args)
		"delegate": return {"status":authority.delegate(args,scope,now)}
		"notice","inspect","open","resume","stop","reference","process","result","cancel":
			return reading.input(scope,op,args)
		"subscribe","revoke","sample": return sharing.input(scope,op,args)
		"appoint":
			if scope.owner == "C2" and args.has("actor") and args.has("appointment") and roster.appoint(args.actor,args.appointment,now):
				return {"status":"accepted"}
		"deposit":
			if roster.directory.get(scope.post,{}).get(args.id,0) > now:
				return {"status":"stored"}
	return {"status":"forbidden"}

func valid(guard: Dictionary) -> bool:
	if guard.get("until",now+1) <= now or not grant_current(guard):
		return false
	if guard.has("channel") and not authority.allows(guard.actor,"read",guard.channel,now):
		return false
	if guard.has("doc"):
		var doc: Dictionary = records.docs.get(guard.doc,{})
		if doc.is_empty() or not authority.can_use(guard.actor,doc,guard.get("use","read"),now):
			return false
		if guard.has("part") and not records.visible(doc,guard.actor,guard.part,now):
			return false
	if guard.has("processing") and not authority.allows(guard.actor,guard.processing,records.docs[guard.doc].channel,now):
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
	if alarm != "":
		var prior: Dictionary = clock.result(alarm)
		if prior.status == "pending":
			if prior.due <= due:
				return
			clock.cancel(prior)
	serial += 1
	alarm = "due/" + str(serial)
	var ticket: Dictionary = clock.plan(alarm,0,maxi(now,due),{"alarm":true})
	if ticket.status != "scheduled":
		fault = "B1/" + ticket.status

func collect() -> void:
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

func start(task: Dictionary, actor: String, op: String, manual: bool, extra: Dictionary = {}) -> String:
	var rule: Dictionary = catalog.channels[task.channel]
	var id := Vault.identity()
	var launch: Dictionary = operations.begin(id,actor,task.channel,rule,op,facts.cursor(),manual,task.get("recipient",{}))
	if launch.status != "started":
		return launch.status
	var action: Dictionary = launch.action
	action.merge(extra)
	if action.due >= task.until:
		operations.finish(id)
		return "expired"
	var result: Dictionary = clock.plan(id,0,action.due,{"work":id})
	if result.status != "scheduled":
		operations.finish(id)
		return result.status
	working[id] = {"task":task,"action":action}
	journal.log_event("started",now,{"operation":action,"work":task})
	return "started"

func prepare(job: Dictionary, at: int) -> Dictionary:
	if job.data.has("alarm"):
		return reject("due")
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
	if now >= task.until or not operations.eligible(action,catalog.channels[task.channel],now):
		return false
	if task.has("guard") and not valid(task.guard):
		return false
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
		working.erase(id)
		_owner(entry.task).failed(entry.task,reply.status)
		return
	entry.effect = reply.effect
	journal.log_event("committed",now,{"id":id,"effect":reply.effect,"operation":entry.action.op})
	_claim()

func interrupt(id: String, reason: String) -> void:
	if not working.has(id) or working[id].has("effect"):
		return
	var ticket: Dictionary = clock.result(id)
	if ticket.status == "pending" and clock.cancel(ticket) == "cancelled":
		var entry: Dictionary = working[id]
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
		if not job.has("effect") and not _permitted(job.task,job.action):
			interrupt(id,"interrupted")
	reading.update()
	network.update()
	sharing.update()
	journal.prune(valid)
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
	return fault

func _next_wake() -> int:
	var wake := -1
	for task in waiting:
		var edge := mini(task.due,task.until)
		if wake < 0 or edge < wake:
			wake = edge
	for edge in reading.deadlines() + sharing.deadlines() + network.deadlines():
		if edge > now and (wake < 0 or edge < wake):
			wake = edge
	for term in roster.terms.values():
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
	if ports != null:
		ports.close()
	roster.alive = Callable()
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
		"records":records.capture(),"network":network.capture(),"reading":reading.capture(),
		"sharing":sharing.capture(),"journal":journal.capture(),"appointments":roster.capture(),
		"standing":authority.standing,"execution":operations.capture()}.duplicate(true)

func restore(saved: Dictionary) -> bool:
	if saved == {"empty_history":true}:
		return facts.inbox().is_empty() and not sharing.has_opening()
	var cut: Dictionary = facts.cursor()
	if saved.get("format") != FORMAT or saved.get("point") != [cut.seq,cut.at] or saved.get("revision") != catalog.revision:
		return false
	for key in ["working","claims","records","network","reading","sharing","journal","appointments","standing","execution"]:
		if not saved.get(key) is Dictionary:
			return false
	if not saved.get("waiting") is Array or not saved.get("serial") is int or not saved.get("started") is bool or not saved.get("alarm") is String:
		return false
	var state := saved.duplicate(true)
	if not roster.restore(state.appointments) or not records.restore(state.records) or not journal.restore(state.journal,cut.at):
		return false
	if not operations.restore(state.execution,catalog.channels) or not network.restore(state.network) or not reading.restore(state.reading) or not sharing.restore(state.sharing):
		return false
	authority.standing = state.standing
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
		if entry.task.get("domain") == "sharing" and (entry.action.get("op") != "sample" or entry.task.get("guard") != {"actor":entry.action.get("actor"),"term":entry.action.get("term")}):
			return false
	for row in waiting:
		if not row is Dictionary or not row.get("due") is int or row.due < now:
			return false
	for row in waiting + working.values().map(func(entry): return entry.task):
		if not catalog.channels.has(row.get("channel")) or row.get("domain") not in ["reading","network","sharing"]:
			return false
		if row.domain == "reading" and (row.doc != "" and not records.docs.has(row.doc) or row.has("read") and not records.reads.has(row.read)):
			return false
		if row.domain == "network" and not network.recognizes(row):
			return false
		if row.domain == "sharing" and not sharing.recognizes(row):
			return false
	for id in state.execution.reading:
		if not records.notices.has(id):
			return false
	return _alarm_consistent()

func history() -> Dictionary:
	if not phase in ["finished","history"]:
		return {"status":"forbidden"}
	return {"status":"ok","format":FORMAT,"events":journal.history,"transmissions":records.originals,
		"copies":records.docs,"reads":records.seen,"views":sharing.logs,"roles":roster.changes}.duplicate(true)
