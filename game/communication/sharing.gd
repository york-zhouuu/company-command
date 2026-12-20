extends RefCounted
## T8. Every field travels independently of human reports. A receiver has
## only the last samples delivered to its own view, never the producer clock.
const Vault = preload("../runtime/vault.gd")
var _parent: WeakRef
var host:
	get: return _parent.get_ref()
var subscriptions := {}
var supplied := {}
var latest := {}
var logs := []

func _init(service) -> void:
	_parent = weakref(service)

var _opening := {}

func configure(entries: Array, restoring: bool) -> String:
	for row in entries:
		if not row is Dictionary or not _valid_terms(row) or _opening.has(row.id):
			return "E1/invalid_subscription"
		var term = host.roster.terms.get(row.actor,{}).get("term")
		if term == null or (not restoring and not _subscribe(row)):
			return "E1/invalid_subscription"
		_opening[row.id] = {"terms":_terms(row),"term":term}
	return ""

func has_opening() -> bool:
	return not _opening.is_empty()

static func _terms(row: Dictionary) -> Dictionary:
	var declaration := row.duplicate(true)
	for field in ["next","revision","revoked","term"]:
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
	if field not in row.fields or field in ["position","condition","floor"] or (field == "progress") != (scope.owner == "D5"):
		return {"status":"forbidden"}
	if not args.has("value") or not args.get("version") is int or not args.has("precision") or not args.get("at") is int or args.at > host.now:
		return {"status":"missing_basis"}
	if field == "count" and (not args.value is int or args.value < 0):
		return {"status":"missing_basis"}
	var samples: Dictionary = supplied.get_or_add(row.id,{})
	if samples.has(field) and samples[field].at >= args.at:
		return {"status":"obsolete"}
	samples[field] = args.duplicate(true)
	return {"status":"accepted"}

func active(sample: Dictionary) -> bool:
	var row: Dictionary = subscriptions.get(sample.subscription,{})
	if row.is_empty() or row.revoked or row.until <= host.now or host.term_for(row.actor).get("term") != row.term:
		return false
	return host.authority.share(row.actor,row.fields,row.channel,host.now) and host.authority.permits_target(row.actor,row.target,row.channel,host.now)

func visible(guard: Dictionary) -> bool:
	var row: Dictionary = subscriptions.get(guard.subscription,{})
	return not row.is_empty() and not row.revoked and host.now < row.until and host.authority.receiving(guard.actor,row.target,row.channel,host.now)

func dispatch(task: Dictionary) -> void:
	var s = host
	if not active(task):
		return
	var row: Dictionary = subscriptions[task.subscription]
	var result: String = s.start(task,row.actor,"sample",false)
	if result == "busy":
		s.enqueue(task,s.now+s.catalog.channels[row.channel].retry)
	elif result != "started":
		failed(task,result)

func failed(task: Dictionary, status: String) -> void:
	host.journal.log_event("sampling",host.now,{"subscription":task.subscription,"status":status})

func completed(task: Dictionary, _action: Dictionary, effect: Array) -> void:
	if not active(task):
		return
	var s = host
	var row: Dictionary = subscriptions[task.subscription]
	var rule: Dictionary = s.catalog.channels[row.channel]
	var audience: Array = s.roster.audience(row.target,s.now)
	row.revision += 1
	var payload := {"subscription":row.id,"source":row.actor,"fields":{},"effect":effect}
	for field in row.fields:
		var value = s.view.sample(row.actor,field,rule)
		if value != null:
			payload.fields[field] = {"value":value,"at":s.now,"version":row.revision,
				"precision":rule.get("precision",0) if field == "position" else "reported"}
		elif supplied.get(row.id,{}).has(field):
			var item: Dictionary = supplied[row.id][field]
			if item.get("until",row.until) > s.now:
				payload.fields[field] = {"value":item.value,"at":item.at,"version":item.version,"precision":item.precision}
	if payload.fields.is_empty():
		return
	var data := {"kind":"telemetry","parts":["telemetry"],"channel":row.channel,"target":row.target,
		"version":row.revision,"sample":payload,"until":row.until}
	s.network.launch(s.records.create(row.actor,row.term,"E1",data,rule,s.now,audience))

func arrive(payload: Dictionary, actor: String, term: int) -> void:
	var s = host
	var row: Dictionary = subscriptions[payload.subscription]
	var guard := {"actor":actor,"term":term,"subscription":row.id,"until":row.until}
	if not visible(guard):
		return
	for field in payload.fields:
		var sample: Dictionary = payload.fields[field].duplicate(true)
		var key := JSON.stringify([actor,term,row.id,field])
		sample.merge({"source":row.get("label",row.actor),"field":field,"arrived":s.now,"until":row.until,"stale":s.now >= sample.at+row.stale})
		var old: Dictionary = latest.get(key,{}).get("sample",{})
		logs.append({"key":key,"sample":sample.duplicate(true)})
		if not old.is_empty() and (sample.at < old.at or sample.at == old.at and sample.version <= old.version):
			continue
		latest[key] = {"guard":guard,"sample":sample,"due":sample.at+row.stale}
		s.post(actor,term,"B4","reports",sample,guard)

func mark(letter: Dictionary, actor: String, term: int) -> void:
	if not letter.has("mark"):
		return
	var guard := {"actor":actor,"term":term,"until":letter.retain}
	host.post(actor,term,"B4","reports",{"field":"mark","value":letter.mark,"source":letter.actor,"until":letter.retain,
		"at":letter.observed,"arrived":host.now,"version":letter.version,"precision":letter.get("precision","reported")},guard)

func update() -> void:
	var s = host
	for row in subscriptions.values():
		if not active({"subscription":row.id}) or row.next > s.now:
			continue
		row.next = s.now + row.period
		s.enqueue({"domain":"sharing","subscription":row.id,"channel":row.channel,
			"until":mini(row.next+1,row.until),"guard":{"actor":row.actor,"term":row.term}},s.now)
	for key in latest.keys():
		var item: Dictionary = latest[key]
		var guard: Dictionary = item.guard
		if not s.valid(guard):
			s.post(guard.actor,guard.term,"B4","reports",{"field":item.sample.field,"source":item.sample.source,"status":"withdrawn"})
			latest.erase(key)
		elif not item.sample.stale and s.now >= item.due:
			item.sample.stale = true
			s.post(guard.actor,guard.term,"B4","reports",item.sample,guard)

func deadlines() -> Array:
	var times := []
	for item in latest.values():
		times.append(item.guard.until)
		if not item.sample.stale:
			times.append(item.due)
	for row in subscriptions.values():
		if active({"subscription":row.id}):
			times.append(mini(row.next,row.until))
	return times

func capture() -> Dictionary:
	return {"subscriptions":subscriptions,"supplied":supplied,"latest":latest,"logs":logs}

func restore(saved: Dictionary) -> bool:
	if not saved.get("logs") is Array:
		return false
	for key in ["subscriptions","supplied","latest"]:
		if not saved.get(key) is Dictionary:
			return false
	var known := {}
	for term in host.roster.changes:
		if not term is Dictionary or not term.get("actor") is String or not term.get("term") is int:
			return false
		known.get_or_add(term.actor,{})[term.term] = true
	for id in _opening:
		var item = saved.subscriptions.get(id)
		if not item is Dictionary or item.get("term") != _opening[id].term or _terms(item) != _opening[id].terms:
			return false
	for id in saved.subscriptions:
		var row = saved.subscriptions[id]
		if not row is Dictionary or not _valid_terms(row) or row.id != id:
			return false
		if not row.get("term") is int or not known.get(row.actor,{}).has(row.term):
			return false
		if not row.get("revoked") is bool or not row.get("revision") is int or row.revision < 0:
			return false
		if not row.get("next") is int or row.next < maxi(0,row.get("since",0)):
			return false
	for id in saved.supplied:
		if not saved.subscriptions.has(id) or not saved.supplied[id] is Dictionary:
			return false
	for item in saved.latest.values():
		if not item is Dictionary or not item.get("guard") is Dictionary or not item.get("sample") is Dictionary:
			return false
		if not saved.subscriptions.has(item.guard.get("subscription")) or not item.get("due") is int:
			return false
	subscriptions = saved.subscriptions
	supplied = saved.supplied
	latest = saved.latest
	logs = saved.logs
	return true
