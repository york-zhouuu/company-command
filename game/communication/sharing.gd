extends RefCounted
## T8. Every field travels independently of human reports. A receiver has
## only the last samples delivered to its own view, never the producer clock.
var _parent: WeakRef
var host:
	get: return _parent.get_ref()
var subscriptions := {}
var supplied := {}
var latest := {}
var marks := {}
var edition = preload("../runtime/edition.gd").new()
var logs := []

func _init(service) -> void:
	_parent = weakref(service)

var _opening := {}
var _acquire: Callable
var _recognizes: Callable
var _offered := {}

func connect_instruments(take: Callable, recognizes: Callable) -> Dictionary:
	if not take.is_valid() or not recognizes.is_valid(): return {}
	_recognizes = recognizes
	_acquire = take
	return {"offer":offer,"binding":binding}

func disconnect_instruments() -> void:
	_acquire = Callable()
	_recognizes = Callable()
	_offered.clear()

func binding(entry: Dictionary, completed := {}) -> String:
	if _acquire.is_null(): return "offline"
	var row: Dictionary = subscriptions.get(entry.subscription,{})
	if row.is_empty() or not active(entry) or entry.at<row.get("since",0) or row.actor!=entry.actor or row.term!=entry.term or entry.field not in row.fields:
		return "revoked"
	var key: Dictionary = row.get("instruments",{}).get(entry.field,{})
	var rule: Dictionary = host.catalog.channels[row.channel].get("measurements",{}).get(entry.field,{})
	if rule.get("unit",entry.unit)!=entry.unit or rule.get("min_step",0)>entry.precision or entry.get("range",0)>rule.get("max_range",entry.get("range",0)):
		return "revoked"
	if entry.field=="count" and (not entry.value is int or entry.value<0):
		return "revoked"
	if not key.is_empty() and (key.get("item")!=entry.item or key.get("epoch")!=entry.epoch):
		return "revoked"
	var device = host.operations.device
	var channel: Dictionary = host.catalog.channels[row.channel]
	# A completed acquisition has already paid its sampling cost. Check the
	# original endpoint and current transmission path, not a new sample action.
	var operation := "sample" if completed.is_empty() else "send"
	var endpoint: Dictionary = device.available(row.actor,row.channel,channel,operation,host.now,row.target)
	if endpoint.is_empty():
		return "offline"
	if not completed.is_empty() and (endpoint.get("item")!=completed.item or endpoint.get("epoch")!=completed.epoch):
		return "offline"
	if key.is_empty():
		if endpoint.get("item")!=entry.item or endpoint.get("epoch")!=entry.epoch:
			return "revoked"
	elif not device.linked(entry.item,entry.epoch,endpoint):
		return "offline"
	return "ready" if host.network.connected(row) else "offline"

func offer(entry: Dictionary) -> String:
	if _acquire.is_null(): return "invalid"
	if not _valid_sample(entry,host.now) or entry.field in ["position","condition","floor","progress"]:
		return "invalid"
	var fields: Dictionary = _offered.get_or_add(entry.subscription,{})
	fields[entry.field] = {"item":entry.item,"key":entry.key,"version":entry.version,"retained":entry.retained,"effect":entry.effect,"cut":host.now}
	return "accepted"

func _collect(ticket: Dictionary, completed := {}) -> Dictionary:
	var entry: Dictionary = _acquire.call(ticket.key,ticket.version,ticket.item,host.now,completed)
	if entry.is_empty():
		return {}
	return {"value":entry.value,"version":entry.version,"at":entry.at,"precision":entry.precision,
		"unit":entry.unit,"error":entry.error,"gap":entry.gap,"expires":entry.until}

func _reserve(task: Dictionary) -> void:
	for field in _offered.get(task.subscription,{}):
		var ticket: Dictionary = _offered[task.subscription][field]
		if ticket.cut!=host.now:
			continue
		var source := ticket.duplicate()
		if not ticket.retained:
			source.instant = _collect(ticket)
			if source.instant.is_empty():
				continue
		task.get_or_add("captures",{})[field] = source

func configure(entries: Array, restoring: bool) -> String:
	for row in entries:
		if not row is Dictionary or not _valid_terms(row) or _opening.has(row.id):
			return "E1/invalid_subscription"
		var term = host.roster.terms.call().get(row.actor,{}).get("term")
		if term == null or (not restoring and not _subscribe(row)):
			return "E1/invalid_subscription"
		_opening[row.id] = {"terms":_terms(row),"term":term}
	return ""

func has_opening() -> bool:
	return not _opening.is_empty()

static func _terms(row: Dictionary) -> Dictionary:
	var declaration := row.duplicate(true)
	for field in ["next","revision","revoked","term","through"]:
		declaration.erase(field)
	return declaration

func _valid_terms(row: Dictionary) -> bool:
	for key in ["id","actor","channel"]:
		if not row.get(key) is String or row[key].is_empty():
			return false
	if not row.get("fields") is Array or row.fields.is_empty() or not row.get("target") is Dictionary:
		return false
	if row.target.get("kind") not in ["person","post","group"] or not row.target.get("id") is String:
		return false
	if row.get("progress_precision","reported") not in ["reported","status"] or not row.get("orders",[]) is Array: return false
	var rule: Dictionary = host.catalog.channels.get(row.channel,{})
	if rule.get("mode") != "text" or not rule.functions.has("sample"):
		return false
	for name in ["period","stale","until"]:
		if not row.get(name) is int or row[name] <= 0:
			return false
	for field in row.fields:
		if field not in rule.get("fields",[]) or field == "position" and rule.get("precision",0) <= 0:
			return false
	return row.get("since",0) is int and row.get("since",0) < row.until

func _subscribe(row: Dictionary) -> bool:
	var s = host
	if not _valid_terms(row) or subscriptions.has(row.id) or row.until <= s.now:
		return false
	var actor: String = row.actor
	if not s.authority.share(actor,row.fields,row.channel,s.now) or not s.authority.permits_target(actor,row.target,row.channel,s.now):
		return false
	var item := row.duplicate(true)
	item.term = s.term_for(actor).term
	item.through = s.roster.frontier.call()
	item.next = maxi(s.now,item.get("since",s.now))
	item.revoked = false
	item.revision = 0
	subscriptions[row.id] = item
	return true

func input(scope: Dictionary, op: String, args: Dictionary) -> Dictionary:
	if op == "subscribe":
		var sub: Dictionary = args.get("subscription",{})
		if sub.get("actor") == scope.actor and _subscribe(sub):
			return {"status":"accepted"}
		return {"status":"forbidden"}
	var row: Dictionary = subscriptions.get(args.get("subscription",""),{})
	if row.get("actor") != scope.actor or row.term != scope.term:
		return {"status":"unavailable"}
	if op == "revoke":
		row.revoked = true
		return {"status":"revoked"}
	var field: String = args.get("field","")
	if field not in row.fields or field!="progress" or scope.owner!="D5":
		return {"status":"forbidden"}
	if not _valid_sample(args,host.now) or not args.get("until",row.until) is int:
		return {"status":"missing_basis"}
	var samples: Dictionary = supplied.get_or_add(row.id,{})
	if field=="progress" and not host.progress_valid.call(args,host.now): return {"status":"obsolete"}
	if samples.has(field):
		var last: Dictionary = samples[field]
		if last.at>args.at or last.at==args.at and last.version>args.version: return {"status":"obsolete"}
		if last.at==args.at and last.version==args.version: return {"status":"accepted" if last==args else "conflict"}
	samples[field] = args.duplicate(true)
	return {"status":"accepted"}

func active(sample: Dictionary) -> bool:
	var row: Dictionary = subscriptions.get(sample.subscription,{})
	if row.is_empty() or row.revoked or row.until <= host.now or host.term_for(row.actor).get("term") != row.term:
		return false
	return row.fields.any(func(field):return host.authority.share(row.actor,[field],row.channel,host.now)) and host.authority.permits_target(row.actor,row.target,row.channel,host.now)

func may_send(payload: Dictionary) -> bool:
	if not active(payload):
		return false
	var row: Dictionary = subscriptions[payload.subscription]
	var channel: Dictionary = host.catalog.channels[row.channel]
	var current: Dictionary = host.operations.device.available(row.actor,row.channel,channel,"send",host.now,row.target)
	var source: Dictionary = payload.get("endpoint",{})
	if source.is_empty() or current.get("item")!=source.item or current.get("epoch")!=source.epoch:
		return false
	return not emittable(payload).is_empty()

func emittable(payload: Dictionary) -> Array:
	var fields := []
	var row: Dictionary = subscriptions[payload.subscription]
	for name in payload.fields:
		if not host.authority.share(row.actor,[name],row.channel,host.now): continue
		var value: Dictionary = payload.fields[name]
		if value.get("expires",subscriptions[payload.subscription].until)<=host.now: continue
		if name=="progress" and not host.progress_valid.call(value.get("basis",{}),host.now): continue
		fields.append(name)
	return fields

func visible(guard: Dictionary) -> bool:
	var row: Dictionary = subscriptions.get(guard.subscription,{})
	return not row.is_empty() and not row.revoked and host.now < row.until and host.authority.receiving(guard.actor,row.target,row.channel,host.now)

func operation(task: Dictionary) -> Dictionary:
	return {"actor":subscriptions[task.subscription].actor,"op":"sample","manual":false,"extra":{}}

func dispatch(task: Dictionary) -> void:
	var s = host
	if not active(task):
		return
	var row: Dictionary = subscriptions[task.subscription]
	task.recipient = row.target.duplicate(true)
	s.start(task)

func started(task: Dictionary, result: String) -> void:
	var s = host
	if not active(task): return
	var row: Dictionary = subscriptions[task.subscription]
	if result=="started":
		_reserve(task)
	elif result == "busy":
		s.enqueue(task,s.now+s.catalog.channels[row.channel].retry)
	elif result != "started":
		failed(task,result)

func failed(task: Dictionary, status: String) -> void:
	host.journal.log_event("sampling",host.now,{"subscription":task.subscription,"status":status})

func completed(task: Dictionary, action: Dictionary, effect: Array) -> void:
	if not active(task):
		return
	var s = host
	var row: Dictionary = subscriptions[task.subscription]
	var rule: Dictionary = s.catalog.channels[row.channel]
	var audience: Array = s.roster.audience.call(row.target,s.now)
	row.revision += 1
	var payload := {"through":s.roster.frontier.call(),"subscription":row.id,"source":row.actor,"fields":{},"effect":effect,
		"endpoint":{"item":action.item,"epoch":action.epoch}}
	for field in row.fields:
		if not s.authority.share(row.actor,[field],row.channel,s.now): continue
		var value = s.view.sample(row.actor,field,rule)
		if value != null:
			payload.fields[field] = {"value":value,"at":s.now,"version":row.revision,
				"precision":rule.get("precision",0) if field == "position" else "reported"}
		elif task.get("captures",{}).has(field):
			var ticket: Dictionary = task.captures[field]
			var reading: Dictionary = _collect(ticket,payload.endpoint) if ticket.retained else ticket.instant
			if reading.get("expires",0)>s.now:
				payload.fields[field] = reading
		elif supplied.get(row.id,{}).has(field):
			var item: Dictionary = supplied[row.id][field]
			if item.get("until",row.until)>s.now and (field!="progress" or s.progress_valid.call(item,s.now)):
				payload.fields[field] = {"value":item.value,"at":item.at,"version":item.version,"precision":item.precision,"expires":item.until}
				if field=="progress": payload.fields[field].basis = item.duplicate(true)
	if payload.fields.is_empty():
		return
	var data := {"kind":"telemetry","parts":["telemetry"],"channel":row.channel,"target":row.target,
		"version":row.revision,"sample":payload,"until":row.until}
	s.network.launch(s.records.create(row.actor,row.term,"E1",data,rule,s.now,audience))

func arrive(letter: Dictionary, actor: String, term: int, attempt: String) -> void:
	var payload: Dictionary = host.network.sent_sample(letter,attempt)
	var s = host
	var row: Dictionary = subscriptions.get(payload.subscription,{})
	if row.is_empty():
		return
	var guard := {"actor":actor,"term":term,"through":s.roster.frontier.call(),"subscription":row.id,"until":row.until,"original":letter.id}
	if not visible(guard):
		return
	for field in payload.fields:
		var sample: Dictionary = payload.fields[field].duplicate(true)
		if sample.get("expires",row.until)<=s.now:
			continue
		var key := JSON.stringify([actor,term,row.id,field])
		sample.erase("basis")
		sample.merge({"source":row.get("label",row.actor),"field":field,"arrived":s.now,"until":row.until,"stale":s.now >= sample.at+row.stale})
		var old: Dictionary = latest.get(key,{}).get("sample",{})
		logs.append({"key":key,"sample":sample.duplicate(true)})
		if not old.is_empty() and (sample.at < old.at or sample.at == old.at and sample.version <= old.version):
			continue
		latest[key] = {"guard":guard,"sample":sample,"due":sample.at+row.stale}

static func _mark(letter: Dictionary, receipt: Dictionary) -> Dictionary:
	var until: int = mini(letter.retain,letter.units[0].get("until",letter.retain))
	var guard := {"actor":receipt.recipient,"term":receipt.term,"until":until,"channel":receipt.channel}
	return {"guard":guard,"original":letter.id,"sample":{"field":"mark","value":letter.mark,
		"source":letter.actor,"until":until,"at":letter.observed,"arrived":receipt.arrived,
		"version":letter.version,"precision":letter.get("precision","reported")}}

func mark(letter: Dictionary, receipt: Dictionary) -> void:
	if letter.has("mark"):
		marks[JSON.stringify([receipt.recipient,receipt.term,letter.id])] = _mark(letter,receipt)

# A post may change hands between two parts. Use the actual recipient
# of unit zero and its delivery, never today's holder or the last part.
func _restore_marks(saved: Dictionary) -> bool:
	var expected := {}
	for doc in host.records.docs.values():
		if doc.has("parent") or not doc.parts.has(0):
			continue
		var letter: Dictionary = host.records.originals[doc.original]
		if letter.get("kind") != "mark":
			continue
		if letter.get("id") != doc.original or not letter.has("mark") or not letter.get("retain") is int or not letter.get("until") is int:
			return false
		if letter.retain <= host.now:
			continue
		var part: Dictionary = doc.parts[0]
		var item := _mark(letter,part)
		if host.valid(item.guard):
			expected[JSON.stringify([part.recipient,part.term,letter.id])] = item
	if expected != saved:
		return false
	marks = expected
	return true

func reports(scope: Dictionary, stale: int, arrivals: Dictionary) -> Dictionary:
	var fields := {}
	if not scope.is_empty():
		for collection in [latest,marks]:
			for key in collection:
				var item: Dictionary = collection[key]
				if item.guard.actor!=scope.actor or item.guard.term!=scope.term or not host.valid(item.guard): continue
				var sample: Dictionary = item.sample.duplicate(true)
				if sample.field=="mark":
					sample.stale = host.now>=sample.at+stale
					sample.stale_at = sample.at+stale
					sample.identified = true
				else:
					sample.stale_at = item.due
					sample.identified = not subscriptions[item.guard.subscription].has("label")
				sample.until = mini(sample.until,sample.get("expires",sample.until))
				if sample.until<=host.now: continue
				var evidence: String = arrivals.get(JSON.stringify([item.guard.get("original",item.get("original","")),scope.actor,scope.term,0]),"")
				if evidence!="" and host.now<host.records.originals[item.guard.get("original",item.get("original",""))].retain: sample.delivery = evidence
				fields[key] = sample
	edition.publish(scope,fields)
	return edition.port()

func update() -> void:
	var s = host
	for row in subscriptions.values():
		if not active({"subscription":row.id}) or row.next > s.now:
			continue
		# Skip missed periods without changing the subscription phase.
		row.next = s.now + (row.period - (s.now - row.next) % row.period)
		s.enqueue({"domain":"sharing","subscription":row.id,"channel":row.channel,
			"until":mini(row.next+1,row.until),"guard":{"actor":row.actor,"term":row.term}},s.now)
	for key in latest.keys():
		var item: Dictionary = latest[key]
		var guard: Dictionary = item.guard
		if not s.valid(guard) or item.sample.get("expires",guard.until)<=s.now:
			latest.erase(key)
		elif not item.sample.stale and s.now >= item.due:
			item.sample.stale = true

	for key in marks.keys():
		if not s.valid(marks[key].guard): marks.erase(key)

func deadlines() -> Array:
	var times := []
	for mark in marks.values(): times.append(mark.guard.until)
	for item in latest.values():
		times.append(mini(item.guard.until,item.sample.get("expires",item.guard.until)))
		if not item.sample.stale:
			times.append(item.due)
	for row in subscriptions.values():
		if active({"subscription":row.id}):
			times.append(mini(row.next,row.until))
	return times

func capture() -> Dictionary:
	return {"subscriptions":subscriptions,"supplied":supplied,"latest":latest,"logs":logs,"marks":marks,"edition":edition.capture()}

static func _valid_sample(sample, through: int) -> bool:
	return sample is Dictionary and sample.has("value") and sample.has("precision") and sample.get("version") is int and sample.get("at") is int and sample.at <= through

func _originals(rows: Dictionary, known: Dictionary, declarations: Dictionary) -> bool:
	for id in host.records.originals:
		var letter = host.records.originals[id]
		if not letter is Dictionary:
			return false
		if not letter.has("sample") and letter.get("kind") != "telemetry":
			continue
		if letter.get("id") != id or not letter.get("units") is Array or letter.units.size() != 1 or letter.get("kind") != "telemetry" or letter.get("role") != "E1" or not letter.get("sample") is Dictionary:
			return false
		var payload: Dictionary = letter.sample
		var row: Dictionary = rows.get(payload.get("subscription"),{})
		if row.is_empty() or payload.get("source") != row.actor or letter.get("actor") != row.actor or letter.get("term") != row.term:
			return false
		if letter.get("channel") != row.channel or letter.get("target") != row.target or not letter.get("version") is int or letter.version < 1 or letter.version > row.revision:
			return false
		if not letter.get("sent_at") is int or not host.roster.held_at.call(known[row.actor][row.term],letter.sent_at,payload.get("through",-1)) or letter.sent_at < maxi(row.get("since",0),declarations[row.id].get("at",0)) or letter.sent_at >= row.until:
			return false
		if not payload.get("fields") is Dictionary or payload.fields.is_empty():
			return false
		for field in payload.fields:
			var value = payload.fields[field]
			if field not in row.fields or not _valid_sample(value,letter.sent_at):
				return false
	return true

func _delivered(guard: Dictionary, value: Dictionary, at: int, rows: Dictionary, known: Dictionary) -> bool:
	if not _valid_sample(value,at) or not value.get("field") is String or not guard.get("subscription") is String:
		return false
	var row: Dictionary = rows.get(guard.get("subscription"),{})
	if row.is_empty() or guard.get("until") != row.until or value.get("until") != row.until or value.get("field") not in row.fields:
		return false
	if not guard.get("actor") is String or not guard.get("term") is int:
		return false
	if value.get("source") != row.get("label",row.actor) or not value.get("arrived") is int or value.arrived > at or value.arrived >= row.until or not _valid_sample(value,value.arrived):
		return false
	var receiver: Dictionary = known.get(guard.actor,{}).get(guard.term,{})
	if not host.roster.held_at.call(receiver,value.arrived,guard.get("through",-1)) or not host.authority.recipient(receiver.grant,row.target,row.channel):
		return false
	if not guard.get("original") is String:
		return false
	var payload: Dictionary = host.network.received_sample(guard.original,guard.actor,guard.term,value.arrived)
	if payload.get("subscription") != row.id:
		return false
	var source: Dictionary = payload.fields.get(value.field,{})
	for attribute in ["unit","error","gap","expires"]:
		if value.get(attribute)!=source.get(attribute):
			return false
	if source.is_empty() or source.at != value.at or source.version != value.version or source.value != value.value or source.precision != value.precision:
		return false
	return value.get("stale") is bool and value.stale == (at >= value.at + row.stale)

func recognizes(task: Dictionary, action := {}) -> bool:
	var row: Dictionary = subscriptions.get(task.get("subscription"),{})
	if row.is_empty() or task.get("channel") != row.channel or task.get("guard") != {"actor":row.actor,"term":row.term} or not task.get("until") is int or task.until > row.until:
		return false
	if task.has("instant") or not task.get("captures",{}) is Dictionary:
		return false
	if action.is_empty():
		return not task.has("captures")
	if action.get("term") != row.term or task.get("recipient") != row.target:
		return false
	for field in task.get("captures",{}):
		var ticket = task.captures[field]
		if field not in row.fields or not ticket is Dictionary or ticket.get("cut") != action.start or not _recognizes.call(ticket,row,field,action):
			return false
	return true

# A newly accepted subscription can have no samples or pending work yet.
# Reconcile the original request receipts, never the review log.
func _declarations(rows: Dictionary) -> Dictionary:
	var declared := _opening.duplicate()
	var revoked := {}
	var changes = host.journal.subscription_receipts(host.now)
	if changes == null:
		return {}
	for change in changes:
		var id = change.id
		var row = rows.get(id)
		if not row is Dictionary or row.get("actor") != change.actor or row.get("term") != change.term:
			return {}
		if change.request == null:
			revoked[id] = true
		elif declared.has(id):
			return {}
		else:
			declared[id] = {"terms":_terms(change.request),"term":rows[id].term,"at":change.at}
	if rows.size() != declared.size():
		return {}
	for id in declared:
		var item = rows.get(id)
		if not item is Dictionary or item.get("term") != declared[id].term or _terms(item) != declared[id].terms or item.get("revoked") != revoked.has(id):
			return {}
	return {"rows":declared}

func restore(saved: Dictionary) -> bool:
	if not saved.get("logs") is Array:
		return false
	for key in ["subscriptions","supplied","latest"]:
		if not saved.get(key) is Dictionary:
			return false
	var history: Dictionary = host.roster.history_at.call(host.now)
	if history.is_empty():
		return false
	var known: Dictionary = history.terms
	var declared := _declarations(saved.subscriptions)
	if declared.is_empty():
		return false
	for id in saved.subscriptions:
		var row = saved.subscriptions[id]
		if not row is Dictionary or not _valid_terms(row) or row.id != id:
			return false
		if not row.get("term") is int or not known.get(row.actor,{}).has(row.term):
			return false
		if not row.get("revoked") is bool or not row.get("revision") is int or row.revision < 0:
			return false
		var grant: Dictionary = known[row.actor][row.term].grant
		if not host.authority.sender(grant,row.target,row.channel) or not host.authority.publisher(grant,row.fields,row.channel):
			return false
		var accepted: int = declared.rows[id].get("at",0)
		if not host.roster.held_at.call(known[row.actor][row.term],accepted,row.get("through",-1)):
			return false
		var earliest := maxi(accepted,row.get("since",0))
		if not row.get("next") is int or row.next < earliest or row.until <= accepted:
			return false
		if earliest > host.now and row.next != earliest:
			return false
		if (row.next-earliest) % row.period != 0 or (row.next > host.now and row.next != earliest and row.next - host.now > row.period):
			return false
	for id in saved.supplied:
		if not saved.subscriptions.has(id) or not saved.supplied[id] is Dictionary:
			return false
		for field in saved.supplied[id]:
			var sample = saved.supplied[id][field]
			if field not in saved.subscriptions[id].fields or field!="progress" or not _valid_sample(sample,host.now):
				return false
			if sample.get("subscription") != id or sample.get("field") != field or not sample.get("until",0) is int:
				return false
	if not _originals(saved.subscriptions,known,declared.rows):
		return false
	for key in saved.latest:
		var item = saved.latest[key]
		if not item is Dictionary or not item.get("guard") is Dictionary or not item.get("sample") is Dictionary:
			return false
		var guard: Dictionary = item.guard
		if not _delivered(guard,item.sample,host.now,saved.subscriptions,known):
			return false
		if key != JSON.stringify([guard.actor,guard.term,guard.subscription,item.sample.field]) or not item.get("due") is int or item.due != item.sample.at + saved.subscriptions[guard.subscription].stale:
			return false
	if saved.has("edition") and not edition.restore(saved.edition): return false
	if not saved.get("marks",{}) is Dictionary or not _restore_marks(saved.get("marks",{})):
		return false
	if not host.network.samples_match(saved.latest,saved.subscriptions):
		return false
	subscriptions = saved.subscriptions
	supplied = saved.supplied
	latest = saved.latest
	logs = saved.logs
	return true
