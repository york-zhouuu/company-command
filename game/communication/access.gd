extends RefCounted
## The inbox is private. T3 requires an observed contact. T4 may be requested
## without one. T5 publishes only E3's actual recognized spans.
const Records = preload("records.gd")
const Vault = preload("../runtime/vault.gd")
var _parent: WeakRef
var host:
	get: return _parent.get_ref()
var pending := {}
var permits := {}
var observations := {}

func _init(service) -> void:
	_parent = weakref(service)

func _guard(actor: String, term: int, doc: Dictionary, use := "read") -> Dictionary:
	return {"actor":actor,"term":term,"doc":doc.id,"use":use,"until":doc.retain}

func _task(doc: Dictionary, actor: String, term: int, part: int, operation: String, channel := "") -> Dictionary:
	var task := {"domain":"reading","stage":operation,"channel":channel,"part":part,"doc":doc.id,
		"guard":_guard(actor,term,doc),"until":doc.retain}
	if part >= 0:
		task.channel = doc.parts[part].channel
		task.guard.part = part
		task.until = Records.expiry(doc,part)
		task.guard.until = task.until
	else:
		task.guard.channel = channel
	return task

func _read_op(doc: Dictionary, part: int) -> String:
	return "play" if part>=0 and not doc.has("parent") and host.catalog.channels[doc.parts[part].channel].mode=="voice" else "display"

# A directory may refer to any permitted part on its channel. Opening,
# quoting and processing always use the actual part.
func can_use(actor: String, doc: Dictionary, use := "read", part := -1, channel := "") -> bool:
	if use not in doc.rights or (doc.target.kind != "post" and doc.recipient != actor and not doc.persistent):
		return false
	for index in (doc.parts.keys() if part == -1 else [part]):
		if not Records.visible(doc,actor,index,host.now):
			continue
		var medium: String = doc.parts[index].channel
		if (channel == "" or channel == medium) and host.authority.receiving(actor,doc.target,medium,host.now,use):
			return true
	return false

func _can_access(doc: Dictionary, part: int, actor: String) -> bool:
	if part<0 or not can_use(actor,doc,"read",part):
		return false
	var piece: Dictionary = doc.parts[part]
	if not piece.has("saved"):
		return false
	var rule: Dictionary = host.catalog.channels[piece.channel]
	if rule.mode=="courier":
		return piece.saved==actor
	var endpoint: Dictionary = host.operations.device.available(actor,piece.channel,rule,_read_op(doc,part),host.now)
	return endpoint.get("item")==piece.saved and endpoint.get("epoch")==piece.get("epoch")

func receive(letter: Dictionary, task: Dictionary, doc: Dictionary) -> void:
	var s = host
	var channel: String = task.channel
	var rule: Dictionary = s.catalog.channels[channel]
	var actor: String = doc.parts[task.part].recipient
	var term: int = doc.parts[task.part].term
	s.arrival(actor,term,letter,task.part,channel)
	if letter.kind == "mark" and task.part == 0:
		s.sharing.mark(letter,doc.parts[0])
	s.network.receipt(letter,actor,task.attempt,channel,"received")
	if doc.target.kind == "post":
		s.roster.deposit.call(doc.target.id,doc.id,doc.retain)
	if rule.mode == "voice":
		if s.authority.allows(actor,"record",channel,s.now):
			s.enqueue(_task(doc,actor,term,task.part,"record"),s.now)
		for kind in rule.get("processing",[]):
			if s.authority.allows(actor,kind,channel,s.now):
				s.enqueue(_task(doc,actor,term,task.part,kind),s.now)
	else:
		s.enqueue(_task(doc,actor,term,task.part,"store"),s.now)

func remind(id: String, actor: String, term: int, part: int) -> void:
	var doc: Dictionary = host.records.docs.get(id,{})
	if doc.is_empty() or not can_use(actor,doc,"read",part):
		return
	var channel: String = doc.parts[part].channel
	var rule: Dictionary = host.catalog.channels[channel]
	if rule.get("effects",{}).has("alert") and host.term_for(actor).get("alerts",true):
		host.enqueue(_task(doc,actor,term,-1,"alert",channel),host.now)

func _saved(doc: Dictionary, task: Dictionary, action: Dictionary) -> void:
	var s = host
	var piece: Dictionary = doc.parts[task.part]
	var actor: String = task.guard.actor
	if piece.has("saved"):
		return
	var item: String = action.subject
	piece.saved = item
	piece.epoch = action.get("epoch",0)
	piece.extent = action.id
	s.journal.log_event("stored",s.now,{"document":doc.id,"part":task.part,"item":item})
	remind(doc.id,actor,task.guard.term,task.part)

func permitted(scope: Dictionary, args: Dictionary, reply: Dictionary) -> bool:
	var doc: Dictionary = host.records.resolve(args.get("reference",""),scope.actor,scope.term)
	if doc.is_empty() or args.get("version") != doc.version or not can_use(scope.actor,doc):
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
	guard.until = Records.expiry(doc,guard.part)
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
			if args.get("epoch",job.epoch)!=job.epoch: return {"status":"obsolete"}
			var outcome: String = s.stop_read(job.id)
			if outcome=="stopped": job.stopped = true
			else: job.stopping = true
			return {"status":outcome}
		if not job.stopped or not s.valid(job.guard) or args.get("until",job.guard.until) <= s.now or job.index >= job.items.size():
			return {"status":"unavailable"}
		job.stopped = false
		job.wait = args.get("wait",false)==true
		job.epoch += 1
		job.until = mini(job.guard.until,args.get("until",job.guard.until))
		_next(job)
		return {"status":"accepted","operation":job.id,"epoch":job.epoch}
	if op == "inspect":
		return _inspect(scope,args)
	var doc: Dictionary = s.records.resolve(args.get("reference",""),scope.actor,scope.term)
	if doc.is_empty() or args.get("version") != doc.version or not can_use(scope.actor,doc):
		return {"status":"unavailable"}
	if op == "reference":
		return _reference(scope,args,doc)
	if op == "process":
		var kind: String = args.get("kind","")
		if not _can_access(doc,args.get("part",-1),scope.actor):
			return {"status":"unavailable"}
		var channel: String = doc.parts[args.part].channel
		if kind not in s.catalog.channels[channel].get("processing",[]) or not s.authority.allows(scope.actor,kind,channel,s.now):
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
	return _begin(scope,args,"",pieces,doc)

func _inspect(scope: Dictionary, args: Dictionary) -> Dictionary:
	var channel: String = args.get("channel","")
	if not host.catalog.channels.has(channel) or not host.authority.allows(scope.actor,"read",channel,host.now):
		return {"status":"unavailable"}
	var items := []
	for doc in host.records.docs.values():
		for part in doc.parts:
			if doc.parts[part].channel == channel and _can_access(doc,part,scope.actor):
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
		"channel":channel,"doc":doc.get("id",""),"index":0,"stopped":false,"wait":args.get("wait",false)==true,"epoch":1,"until":deadline}
	s.records.reads[job.id] = job
	_next(job)
	return {"status":"accepted","operation":job.id}

func _next(job: Dictionary) -> void:
	if job.stopped or job.index >= job.items.size():
		return
	var task := _read_task(job)
	if task.is_empty():
		job.stopped = true
		return
	host.enqueue(task,host.now)

func _read_task(job: Dictionary) -> Dictionary:
	var directory: bool = job.doc == ""
	var key: String = job.items[job.index] if directory else job.doc
	var task: Dictionary
	if key.is_empty():
		task = {"domain":"reading","stage":"display","doc":"","channel":job.channel,
			"part":-1,"guard":job.guard,"until":job.until}
	else:
		var doc: Dictionary = host.records.docs.get(key,{})
		if doc.is_empty() or (not directory and not doc.parts.has(job.items[job.index])):
			return {}
		var part: int = -1 if directory else job.items[job.index]
		task = _task(doc,job.actor,job.term,part,_read_op(doc,part),job.channel)
	task.read = job.id
	task.epoch = job.epoch
	task.until = mini(job.until,task.until)
	return task

func operation(task: Dictionary) -> Dictionary:
	var op: String = task.stage
	var extra := {}
	var doc: Dictionary = host.records.docs.get(task.doc,{})
	if op in ["display","alert"]:
		extra.effect = op
	elif op == "play":
		var part: Dictionary = doc.parts[task.part]
		extra = {"effect":"speech","speech":part.value.text,"sentence_version":host.records.originals[doc.original].get("sentence_version",0),
			"utterance":[doc.original,task.part,part.attempt,task.channel],"recording":true}
	elif op == "store" and host.catalog.channels[task.channel].mode != "courier":
		extra.record_until = task.until
		extra.record_bytes = doc.parts[task.part].value.text.to_utf8_buffer().size()
	return {"actor":task.guard.actor,"op":op,"manual":op in ["play","display"],"extra":extra}

func recognizes(task: Dictionary, action := {}) -> bool:
	if task.get("stage") not in ["record","store","play","display","alert","summarize","transcribe"] or task.has("recipient"):
		return false
	var guard = task.get("guard")
	if not guard is Dictionary or not guard.get("actor") is String or not guard.get("term") is int or not task.get("part") is int:
		return false
	if not action.is_empty() and action.get("term") != guard.term:
		return false
	if task.has("read"):
		var job: Dictionary = host.records.reads.get(task.read,{})
		if job.get("actor") != guard.actor or job.get("term") != guard.term or not task.get("epoch") is int or not job.get("epoch") is int:
			return false
		# A delayed retry predating a resume will be discarded by dispatch.
		if action.is_empty() and task.epoch < job.epoch:
			return true
		if not job.get("items") is Array or not job.get("index") is int or job.index < 0 or job.index >= job.items.size():
			return false
		var next := _read_task(job)
		if next.is_empty():
			return false
		for key in next:
			if task.get(key) != next[key]:
				return false
		return true
	var doc: Dictionary = host.records.docs.get(task.get("doc"),{})
	if doc.is_empty() or task.stage == "play":
		return false
	if task.stage == "display" and (not task.get("live",false) or not doc.has("parent")):
		return false
	if task.stage == "alert":
		if task.part != -1 or not doc.parts.values().any(func(piece): return piece.channel == task.channel):
			return false
	elif not doc.parts.has(task.part) or doc.parts[task.part].channel != task.channel:
		return false
	var source := _task(doc,guard.actor,guard.term,task.part,task.stage,task.channel)
	return source.guard == guard and task.until == source.until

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
	if op in ["display","alert"] and not rule.get("effects",{}).has(op):
		failed(task,"unavailable")
		return
	if op in ["record","transcribe","summarize"] and not s.authority.allows(actor,op,task.channel,s.now):
		return
	s.start(task)

func started(task: Dictionary, status: String) -> void:
	var s = host
	var rule: Dictionary = s.catalog.channels[task.channel]
	if status == "busy":
		if task.has("read"):
			var job: Dictionary = s.records.reads[task.read]
			if job.epoch!=task.epoch or job.stopped: return
			if not job.get("wait",false):
				failed(task,"busy")
				return
		s.enqueue(task,s.now+rule.retry)
	elif status != "started":
		failed(task,status)

func _span(task: Dictionary) -> Dictionary:
	var doc: Dictionary = host.records.docs.get(task.doc,{})
	return {"doc":task.doc,"version":doc.get("version"),"part":task.part,"use":task.stage,
		"channel":task.channel,"read":task.get("read","")}

func matches_displays(tickets: Dictionary) -> bool:
	var notices: Dictionary = host.records.notices
	if tickets.size() != notices.size():
		return false
	for id in tickets:
		var task = notices.get(id)
		var ticket = tickets[id]
		if not task is Dictionary or task.get("stage") not in ["alert","display"] or not task.get("guard") is Dictionary:
			return false
		if not ticket is Dictionary or ticket.get("id") != id or ticket.get("actor") != task.guard.get("actor") or ticket.get("term") != task.guard.get("term"):
			return false
		if not task.get("doc") is String or not task.get("part") is int or not host.catalog.channels.has(task.get("channel")):
			return false
		if ticket.get("span") != _span(task):
			return false
		if task.doc != "" and (task.guard.get("doc") != task.doc or not host.records.docs.has(task.doc)):
			return false
		if task.part >= 0:
			if task.guard.get("part") != task.part or host.records.docs.get(task.doc,{}).get("parts",{}).get(task.part,{}).get("channel") != task.channel:
				return false
		elif task.guard.get("channel") != task.channel:
			return false
	return true

func completed(task: Dictionary, action: Dictionary, effect: Array) -> void:
	var s = host
	var doc: Dictionary = s.records.docs.get(task.doc,{})
	match task.stage:
		"store": _saved(doc,task,action)
		"record": s.enqueue(_task(doc,action.actor,action.term,task.part,"store"),s.now)
		"display","alert":
			s.operations.display(action.contact,action,_span(task),effect)
			s.records.notices[action.contact] = task
		"transcribe","summarize": _request_processing(task,action)
	if task.has("read"):
		var job: Dictionary = s.records.reads[task.read]
		if job.index == 0 and task.part >= 0:
			s.network.receipt(s.records.originals[doc.original],action.actor,doc.parts[task.part].attempt,task.channel,
				"played" if task.stage == "play" else "opened")
		job.index += 1
		if job.erase("stopping"):
			job.stopped = true
			s.post(job.actor,job.term,"B3","portions",{"operation":job.id,"status":"stopped","at":s.now},job.guard)
			return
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
		if status=="cancelled": return
		host.post(job.actor,job.term,"B3","portions",{"operation":job.id,"epoch":job.epoch,"status":"busy" if status=="busy" else "interrupted"},job.guard)
		host.next_round.call(true)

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
		s.adopt_piece(s.records.originals[doc.original],actor,term,doc,piece,task.guard)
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
	var channel: String = doc.parts[guard.part].channel
	var rule: Dictionary = s.catalog.channels[channel]
	var keep: bool = rule.get("functions",{}).has("store") and s.authority.allows(scope.actor,"store",channel,s.now)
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
			if s.term_for(ref.actor).get("term") != ref.term or not can_use(ref.actor,doc):
				item.revoked = true
				s.records.refs.erase(item.handle)
				s.post(ref.actor,ref.term,"B3","withdrawals",{"reference":item.handle,"status":"withdrawn"})

func deadlines() -> Array:
	var list := []
	for entry in pending.values() + permits.values():
		list.append(entry.until)
	for ref in host.records.refs.values():
		var doc: Dictionary = host.records.docs[ref.doc]
		for part in doc.parts:
			list.append(Records.expiry(doc,part))
	return list

func capture() -> Dictionary:
	return {"observations":observations,"pending":pending,"permits":permits}

func restore(data: Dictionary) -> bool:
	for doc in host.records.docs.values():
		for index in doc.parts:
			var piece: Dictionary = doc.parts[index]
			if not piece.has("saved"):
				continue
			if not piece.saved is String or not piece.get("extent") is String or not host.catalog.channels.has(piece.channel):
				return false
			if host.catalog.channels[piece.channel].mode == "courier":
				continue
			var until := Records.expiry(doc,index)
			if not host.operations.device.recorded(piece.saved,piece.extent,piece.value.text.to_utf8_buffer().size(),until):
				return false
	for key in capture():
		if not data.get(key) is Dictionary:
			return false
		set(key,data[key])
	for item in pending.values() + permits.values():
		if not host.records.docs.has(item.doc):
			return false
	return true
