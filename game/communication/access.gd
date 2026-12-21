extends RefCounted
## The inbox is private. T3 requires an observed contact. T4 may be requested
## without one. T5 publishes only E3's actual recognized spans.
const Vault = preload("../runtime/vault.gd")
const Records = preload("records.gd")
var _parent: WeakRef
var host:
	get: return _parent.get_ref()
var pending := {}
var storage := {}
var permits := {}
var devices := {}
var observations := {}

func _init(service) -> void:
	_parent = weakref(service)

func _guard(actor: String, term: int, doc: Dictionary, use := "read") -> Dictionary:
	return {"actor":actor,"term":term,"doc":doc.id,"use":use,"until":doc.retain}

func _task(doc: Dictionary, actor: String, term: int, part: int, operation: String) -> Dictionary:
	var task := {"domain":"reading","stage":operation,"channel":doc.channel,"part":part,"doc":doc.id,
		"guard":_guard(actor,term,doc),"until":doc.retain}
	if part >= 0:
		task.guard.part = part
		task.until = mini(doc.retain,doc.parts[part].value.get("until",doc.retain))
		task.guard.until = task.until
	return task

func _capacity(actor: String, channel: String, amount: int) -> String:
	var s = host
	var rule: Dictionary = s.catalog.channels[channel]
	if rule.mode == "courier":
		return actor
	var device: Dictionary = s.operations.storage(actor,channel,rule,s.now)
	if device.is_empty() or device.storage < storage.get(device.item,0) + amount:
		return ""
	return device.item

func _can_access(doc: Dictionary, part: int, actor: String) -> bool:
	if not host.records.visible(doc,actor,part,host.now):
		return false
	var piece: Dictionary = doc.parts[part]
	if not piece.has("saved"):
		return false
	var rule: Dictionary = host.catalog.channels[doc.channel]
	if rule.mode=="courier":
		return piece.saved==actor
	var op := "play" if rule.mode=="voice" and not doc.has("parent") else "display"
	var endpoint: Dictionary = host.operations.device.available(actor,doc.channel,rule,op,host.now)
	return endpoint.get("item")==piece.saved and endpoint.get("epoch")==piece.get("epoch")

func receive(letter: Dictionary, task: Dictionary, actor: String, term: int) -> void:
	var s = host
	var channel: String = task.channel
	var rule: Dictionary = s.catalog.channels[channel]
	var doc: Dictionary = s.records.accept(letter,actor,term,channel,task.part,s.now,false)
	if doc.is_empty():
		return
	doc.attempt = task.attempt
	var key := JSON.stringify([letter.id,actor,task.part])
	s.network.returns[key] = doc.id
	s.network.receipt(letter,actor,task.attempt,channel,"received")
	if doc.target.kind == "post":
		s.roster.deposit(doc.target.id,doc.id,doc.retain)
	if rule.mode == "voice":
		if s.authority.allows(actor,"record",channel,s.now):
			s.enqueue(_task(doc,actor,term,task.part,"record"),s.now)
		for kind in rule.get("processing",[]):
			if s.authority.allows(actor,kind,channel,s.now):
				s.enqueue(_task(doc,actor,term,task.part,kind),s.now)
	else:
		s.enqueue(_task(doc,actor,term,task.part,"store"),s.now)

func remind(id: String, actor: String, term: int) -> void:
	var doc: Dictionary = host.records.docs.get(id,{})
	if doc.is_empty() or not host.authority.can_use(actor,doc,"read",host.now):
		return
	var rule: Dictionary = host.catalog.channels[doc.channel]
	if rule.get("effects",{}).has("alert") and host.term_for(actor).get("alerts",true):
		host.enqueue(_task(doc,actor,term,-1,"alert"),host.now)

func _saved(doc: Dictionary, task: Dictionary, action: Dictionary) -> void:
	var s = host
	var piece: Dictionary = doc.parts[task.part]
	var actor: String = task.guard.actor
	var size: int = piece.value.text.to_utf8_buffer().size()
	if piece.has("saved"):
		return
	var item: String = action.subject
	piece.saved = item
	piece.epoch = action.get("epoch",0)
	piece.extent = action.id
	piece.bytes = size
	storage[item] = storage.get(item,0) + size
	if s.catalog.channels[doc.channel].mode == "voice" and not doc.has("parent"):
		doc.recorded = true
	devices.get_or_add(doc.id,[]).append(task.part)
	s.journal.log_event("stored",s.now,{"document":doc.id,"part":task.part,"item":item})
	remind(doc.id,actor,task.guard.term)

func permitted(scope: Dictionary, args: Dictionary, reply: Dictionary) -> bool:
	var doc: Dictionary = host.records.resolve(args.get("reference",""),scope.actor,scope.term)
	if doc.is_empty() or args.get("version") != doc.version or not host.authority.can_use(scope.actor,doc,"read",host.now):
		return false
	if args.get("use","bookmark") == "bookmark":
		return true
	var guard: Dictionary = permits.get(reply.get("permit",""),{})
	return not guard.is_empty() and host.valid(guard)

func _reference(scope: Dictionary, args: Dictionary, doc: Dictionary) -> Dictionary:
	var s = host
	var use: String = args.get("use","bookmark")
	if use not in ["bookmark","quote","forward","onsite"]:
		return {"status":"unavailable"}
	var result := {"status":"ok","reference":args.reference,"version":doc.version,"until":doc.retain,"use":use}
	if use == "bookmark":
		return result
	var permission := "read" if use == "onsite" else use
	var guard := _guard(scope.actor,scope.term,doc,permission)
	guard.part = args.get("part",-1)
	if not s.valid(guard) or not _can_access(doc,guard.part,scope.actor) or not s.records.progress(doc,scope.actor,scope.term).has(guard.part):
		return {"status":"unavailable"}
	guard.until = mini(doc.retain,doc.parts[guard.part].value.get("until",doc.retain))
	var permit := Vault.identity()
	permits[permit] = guard
	result.permit = permit
	result.until = guard.until
	if use == "quote":
		result.text = doc.parts[guard.part].value.text
	return result

func redistributable(letter: Dictionary) -> bool:
	for permit in letter.provenance:
		if not permits.has(permit) or not host.valid(permits[permit]):
			return false
	return true

func copy_for(scope: Dictionary, args: Dictionary) -> Dictionary:
	var s = host
	var doc: Dictionary = s.records.resolve(args.get("reference",""),scope.actor,scope.term)
	if doc.is_empty() or args.get("source_version") != doc.version or not args.get("permits") is Array:
		return {}
	var parts := []
	var attachments := []
	var last := -1
	for ref in args.permits:
		var guard: Dictionary = permits.get(ref,{})
		if guard.get("actor") != scope.actor or guard.term != scope.term or guard.doc != doc.id or guard.use != "forward" or not s.valid(guard) or guard.part <= last:
			return {}
		last = guard.part
		var piece: Dictionary = doc.parts[last].value
		if piece.type == "attachment":
			attachments.append(piece.duplicate(true))
		else:
			parts.append(piece.text)
	if last < 0 or args.kind == "forward" and args.permits.size() != doc.count:
		return {}
	var result := {"original":doc.original,"provenance":args.permits,"parts":parts,"attachments":attachments,
		"observed":doc.observed,"rights":["read"],"until":mini(args.get("until",doc.retain),doc.retain)}
	if "attribute" in doc.rights:
		result.source = {"author":doc.author,"version":doc.version,"kind":doc.kind}
	return result

func input(scope: Dictionary, op: String, args: Dictionary) -> Dictionary:
	var s = host
	if op == "notice":
		var key := JSON.stringify([scope.actor,scope.term,args.get("link","")])
		var observed: Dictionary = observations.get(key,{})
		if observed.is_empty() or not s.valid(observed.guard):
			return {"status":"unavailable"}
		s.post(scope.actor,scope.term,"B3","notice",observed.data,observed.guard)
		observations.erase(key)
		return {"status":"accepted"}
	if op in ["result","cancel"]:
		return _answer(scope,op,args)
	if op in ["stop","resume"]:
		var job: Dictionary = s.records.reads.get(args.get("operation",""),{})
		if job.get("actor") != scope.actor or job.term != scope.term:
			return {"status":"unavailable"}
		if op == "stop":
			job.stopped = true
			for id in s.working.keys():
				if s.working[id].task.get("read") == job.id:
					s.interrupt(id,"cancelled")
			return {"status":"stopped"}
		if not job.stopped or not s.valid(job.guard) or args.get("until",job.guard.until) <= s.now or job.index >= job.items.size():
			return {"status":"unavailable"}
		job.stopped = false
		job.epoch += 1
		job.until = mini(job.guard.until,args.get("until",job.guard.until))
		_next(job)
		return {"status":"accepted","operation":job.id}
	if op == "inspect":
		return _inspect(scope,args)
	var doc: Dictionary = s.records.resolve(args.get("reference",""),scope.actor,scope.term)
	if doc.is_empty() or args.get("version") != doc.version or not s.authority.can_use(scope.actor,doc,"read",s.now):
		return {"status":"unavailable"}
	if op == "reference":
		return _reference(scope,args,doc)
	if op == "process":
		var kind: String = args.get("kind","")
		if kind not in s.catalog.channels[doc.channel].get("processing",[]) or not s.authority.allows(scope.actor,kind,doc.channel,s.now):
			return {"status":"unavailable"}
		if not _can_access(doc,args.get("part",-1),scope.actor):
			return {"status":"unavailable"}
		s.enqueue(_task(doc,scope.actor,scope.term,args.part,kind),s.now)
		return {"status":"accepted"}
	var pieces := []
	var progress: Dictionary = s.records.progress(doc,scope.actor,scope.term)
	for index in doc.parts:
		if args.has("parts") and index not in args.parts:
			continue
		if _can_access(doc,index,scope.actor) and (args.get("reread",false) or not progress.has(index)):
			pieces.append(index)
	pieces.sort()
	return _begin(scope,args,doc.channel,pieces,doc)

func _inspect(scope: Dictionary, args: Dictionary) -> Dictionary:
	var channel: String = args.get("channel","")
	if not host.catalog.channels.has(channel) or not host.authority.allows(scope.actor,"read",channel,host.now):
		return {"status":"unavailable"}
	var items := []
	for doc in host.records.docs.values():
		if doc.channel != channel or not host.authority.can_use(scope.actor,doc,"read",host.now):
			continue
		for part in doc.parts:
			if _can_access(doc,part,scope.actor):
				items.append(doc.id)
				break
	return _begin(scope,args,channel,items,{})

func _begin(scope: Dictionary, args: Dictionary, channel: String, items: Array, doc: Dictionary) -> Dictionary:
	var s = host
	var deadline: int = mini(scope.until,args.get("until",scope.until))
	if deadline <= s.now:
		return {"status":"expired"}
	var guard := {"actor":scope.actor,"term":scope.term,"until":scope.until,"channel":channel}
	if items.is_empty():
		if not doc.is_empty():
			return {"status":"no_readable_part"}
		items.append("")
	if not doc.is_empty():
		guard = _guard(scope.actor,scope.term,doc)
	var job := {"actor":scope.actor,"term":scope.term,"id":Vault.identity(),"guard":guard,"items":items,
		"channel":channel,"doc":doc.get("id",""),"index":0,"stopped":false,"epoch":1,"until":deadline}
	s.records.reads[job.id] = job
	_next(job)
	return {"status":"accepted","operation":job.id}

func _next(job: Dictionary) -> void:
	if job.stopped or job.index >= job.items.size():
		return
	var directory: bool = job.doc == ""
	var key: String = job.items[job.index] if directory else job.doc
	var task: Dictionary
	if key.is_empty():
		task = {"domain":"reading","stage":"display","doc":"","channel":job.channel,
			"part":-1,"guard":job.guard,"until":job.until}
	else:
		var doc: Dictionary = host.records.docs[key]
		var op := "play" if not directory and doc.recorded else "display"
		task = _task(doc,job.actor,job.term,-1 if directory else job.items[job.index],op)
	task.read = job.id
	task.epoch = job.epoch
	task.until = mini(job.until,task.until)
	if not directory:
		task.guard.part = task.part
	host.enqueue(task,host.now)

func dispatch(task: Dictionary) -> void:
	var s = host
	var op: String = task.stage
	var actor: String = task.guard.actor
	if task.has("read"):
		var job: Dictionary = s.records.reads[task.read]
		if job.stopped or job.epoch != task.epoch:
			return
	if not s.valid(task.guard):
		failed(task,"withdrawn")
		return
	var rule: Dictionary = s.catalog.channels[task.channel]
	var doc: Dictionary = s.records.docs.get(task.doc,{})
	if task.has("read") and task.part >= 0 and not _can_access(doc,task.part,actor):
		failed(task,"unavailable")
		return
	var extra := {}
	if op in ["display","alert"]:
		if not rule.get("effects",{}).has(op):
			failed(task,"unavailable")
			return
		extra = {"effect":op,"contact":Vault.identity()}
	elif op == "play":
		extra = {"effect":"speech","speech":doc.parts[task.part].value.text}
	if op in ["record","transcribe","summarize"] and not s.authority.allows(actor,op,task.channel,s.now):
		return
	if op == "store" and _capacity(actor,task.channel,doc.parts[task.part].value.text.to_utf8_buffer().size()) == "":
		failed(task,"storage_full")
		return
	if op=="store" and rule.mode!="courier":
		extra.record_bytes = doc.parts[task.part].value.text.to_utf8_buffer().size()
	var status: String = s.start(task,actor,op,op in ["play","display"],extra)
	if status == "busy":
		s.enqueue(task,s.now+rule.retry)
	elif status != "started":
		failed(task,status)

func completed(task: Dictionary, action: Dictionary, effect: Array) -> void:
	var s = host
	var doc: Dictionary = s.records.docs.get(task.doc,{})
	match task.stage:
		"store": _saved(doc,task,action)
		"record": s.enqueue(_task(doc,action.actor,action.term,task.part,"store"),s.now)
		"display","alert":
			var span := {"doc":task.doc,"version":doc.get("version"),"part":task.part,"use":task.stage}
			s.operations.display(action.contact,action,span,effect)
			s.records.notices[action.contact] = task
		"transcribe","summarize": _request_processing(task,action)
	if task.has("read"):
		var job: Dictionary = s.records.reads[task.read]
		if job.index == 0 and task.part >= 0:
			s.network.receipt(s.records.originals[doc.original],action.actor,doc.attempt,doc.channel,
				"played" if task.stage == "play" else "opened")
		job.index += 1
		if job.index == job.items.size():
			s.post(job.actor,job.term,"B3","portions",{"operation":job.id,"status":"finished","at":s.now},job.guard)
		_next(job)

func failed(task: Dictionary, status: String) -> void:
	host.journal.log_event(status,host.now,task)
	if not task.has("read"):
		return
	var job: Dictionary = host.records.reads[task.read]
	if job.epoch == task.epoch:
		job.stopped = true
		host.post(job.actor,job.term,"B3","portions",{"operation":job.id,"status":"interrupted"},job.guard)

func _adopt(page: Dictionary) -> void:
	var s = host
	var task: Dictionary = s.records.notices[page.id]
	s.records.notices.erase(page.id)
	if page.span.is_empty() or not s.valid(task.guard):
		return
	var actor: String = task.guard.actor
	var term: int = task.guard.term
	var doc: Dictionary = s.records.docs.get(task.doc,{})
	if task.stage == "alert":
		var notice := {"link":page.link,"at":page.at}
		var effect: Dictionary = s.catalog.channels[task.channel].effects.alert
		if effect.kind == "light" and effect.get("header",false):
			notice.merge(s.records.describe(doc,actor,term))
		observations[JSON.stringify([actor,term,page.link])] = {"data":notice,"guard":task.guard}
	elif doc.is_empty():
		s.post(actor,term,"B3","portions",{"operation":task.read,"link":page.link,"status":"empty","at":page.at},task.guard)
	elif task.part < 0:
		var header: Dictionary = s.records.describe(doc,actor,term)
		header.link = page.link
		header.operation = task.read
		s.post(actor,term,"B3","portions",header,task.guard)
	else:
		var piece: Dictionary = s.records.portion(doc,actor,term,task.part,page.link,page.at)
		piece.operation = task.get("read","")
		if doc.has("processing"):
			piece.processing = doc.processing
			piece.source_gaps = doc.gaps
		if task.get("live",false):
			piece.temporary = true
		s.post(actor,term,"B3","portions",piece,task.guard)
		var letter: Dictionary = s.records.originals[doc.original]
		if letter.kind in ["reply","button"] and letter.has("relation"):
			var parent: Dictionary = s.records.originals[letter.relation]
			if actor == parent.actor and term == parent.term:
				s.post(actor,term,parent.role,"returned",{"reference":piece.reference,"text":piece.text,
					"version":piece.version,"part":piece.part,"event":letter.kind},task.guard)

func _request_processing(task: Dictionary, action: Dictionary) -> void:
	var s = host
	var id := Vault.identity()
	var guard: Dictionary = task.guard.duplicate(true)
	guard.process = id
	guard.generation = action.id
	guard.part = task.part
	guard.use = "read"
	guard.processing = task.stage
	guard.until = mini(task.until,s.now+s.catalog.channels[task.channel].get("processing_time",s.catalog.channels[task.channel].ttl))
	pending[id] = guard
	var piece: Dictionary = s.records.docs[task.doc].parts[task.part]
	s.post(action.actor,action.term,"X3","process",{"request":id,"kind":task.stage,"part":task.part,
		"generation_key":guard.generation,"source":piece.value.text,"version":s.records.docs[task.doc].version,"until":guard.until,"local_only":true},guard)

func _answer(scope: Dictionary, op: String, args: Dictionary) -> Dictionary:
	var s = host
	var guard: Dictionary = pending.get(args.get("request",""),{})
	if guard.get("actor") != scope.actor or guard.term != scope.term or not s.valid(guard):
		return {"status":"obsolete"}
	var doc: Dictionary = s.records.docs[guard.doc]
	if args.get("generation_key") != guard.generation:
		return {"status":"obsolete"}
	if op == "cancel" or args.get("status") == "unavailable":
		pending.erase(args.request)
		return {"status":"cancelled"}
	if not args.get("receipt") is String or args.receipt == "" or args.get("version") != doc.version or args.get("part") != guard.part or not args.get("text") is String or args.text.is_empty() or not args.get("gaps",[]) is Array:
		return {"status":"missing_basis"}
	pending.erase(args.request)
	var rule: Dictionary = s.catalog.channels[doc.channel]
	if not s.authority.allows(scope.actor,guard.processing,doc.channel,s.now):
		return {"status":"obsolete"}
	var keep: bool = rule.get("functions",{}).has("store") and s.authority.allows(scope.actor,"store",doc.channel,s.now)
	var child: Dictionary = s.records.derived(doc,guard.part,guard.processing,args.text,s.now,doc.retain if keep else guard.until)
	child.receipt = args.receipt
	child.processing = guard.generation
	child.gaps = args.get("gaps",[]).duplicate()
	if keep:
		s.enqueue(_task(child,scope.actor,scope.term,guard.part,"store"),s.now)
	elif rule.get("effects",{}).has("display"):
		var live := _task(child,scope.actor,scope.term,guard.part,"display")
		live.live = true
		s.enqueue(live,s.now)
	return {"status":"accepted"}

func update() -> void:
	var s = host
	for page in s.operations.collect():
		_adopt(page)
	for key in observations.keys():
		if not s.valid(observations[key].guard):
			observations.erase(key)
	for id in pending.keys():
		if not s.valid(pending[id]):
			pending.erase(id)
	for id in permits.keys():
		var guard: Dictionary = permits[id]
		if not s.valid(guard) or not _can_access(s.records.docs[guard.doc],guard.part,guard.actor):
			permits.erase(id)
			s.post(guard.actor,guard.term,"B3","withdrawals",{"permit":id,"status":"withdrawn"})
	for key in s.records.seen:
		for item in s.records.seen[key].values():
			if item.get("revoked",false):
				continue
			var ref: Dictionary = s.records.refs[item.handle]
			var doc: Dictionary = s.records.docs[ref.doc]
			if s.term_for(ref.actor).get("term") != ref.term or not s.authority.can_use(ref.actor,doc,"read",s.now):
				item.revoked = true
				s.records.refs.erase(item.handle)
				s.post(ref.actor,ref.term,"B3","withdrawals",{"reference":item.handle,"status":"withdrawn"})
	for id in devices.keys():
		var doc: Dictionary = s.records.docs[id]
		for part in devices[id].duplicate():
			var row: Dictionary = doc.parts[part]
			if s.now >= mini(doc.retain,row.value.get("until",doc.retain)):
				storage[row.saved] -= row.bytes
				devices[id].erase(part)
		if devices[id].is_empty():
			devices.erase(id)

func deadlines() -> Array:
	var list := []
	for entry in pending.values() + permits.values():
		list.append(entry.until)
	for id in devices:
		var doc: Dictionary = host.records.docs[id]
		for index in devices[id]:
			list.append(mini(doc.retain,doc.parts[index].value.get("until",doc.retain)))
	return list

func capture() -> Dictionary:
	return {"observations":observations,"storage":storage,"pending":pending,"permits":permits,"devices":devices}

func restore(data: Dictionary) -> bool:
	for key in capture():
		if not data.get(key) is Dictionary:
			return false
		set(key,data[key])
	for item in pending.values() + permits.values():
		if not host.records.docs.has(item.doc):
			return false
	return true
