extends RefCounted
## E3 owns the time and physical progress of C2 file access and personal notes.
const Vault = preload("../runtime/vault.gd")
var media
var paper
var permits
var files
var rules
var facts
var clock
var work := {}
var reading := {}
var results := []
var seen := {}
var _owns_recognition := true
var lawful: Callable
var _terminal := {}
var _wake: Callable

func configure(owner: String, reader, queue, slots, register: Callable, custody, authority, equipment, catalog) -> String:
	_wake = queue.request_round
	files = custody
	permits = authority
	rules = catalog
	facts = reader
	clock = queue.bind("E3.reading" if owner == "B3" else "E3.media",self)
	if slots.is_empty() or clock == null or facts == null or not register.is_valid():
		return "E3/missing_reading_input"
	media = preload("media_operation.gd").new(owner,facts,slots,equipment,register)
	queue.before_observation(self)
	queue.after_settlement(_advance)
	paper = equipment
	return ""

func bind_permits(check: Callable) -> void:
	lawful = check

# The C2 custodian has its own work list. No note writing or device control.
func file_access() -> Dictionary:
	return {"submit":_read_file,"cancel":cancel,"take":take_results,"read_close":read_close,"quote":quote}

func _read_file(actor: String, term: int, mode: String, args: Dictionary, until: int) -> Dictionary:
	if facts == null or not facts.accepting_input():
		return {"status":"obsolete"}
	if mode not in ["directory","file"] or args.has("permit") or not args.get("channel","") is String:
		return {"status":"forbidden"}
	if mode == "file" and (not args.get("reference") is String or not args.get("version") is int or not args.get("parts",[]) is Array or not args.get("reread",false) is bool):
		return {"status":"unavailable"}
	var request := {"channel":args.get("channel",""),"wait":args.get("wait",false)==true}
	if mode == "file":
		request.merge({"reference":args.reference,"version":args.version,"reread":args.get("reread",false)})
		if args.has("parts"):
			if not args.parts.all(func(part): return part is int and part >= 0):
				return {"status":"unavailable"}
			request.parts = args.parts.duplicate()
	elif args.has("seen_headers"):
		if not args.seen_headers is Array or not args.seen_headers.all(func(header):
			return header is Array and header.size()==2 and header[0] is String and header[1] is int):
			return {"status":"unavailable"}
		request.seen_headers = args.seen_headers.duplicate(true)
	return submit(actor,term,mode,request,until)

func submit_notes(actor: String, term: int, mode: String, args: Dictionary, until: int) -> Dictionary:
	if mode not in ["write","reopen"]:
		return {"status":"forbidden"}
	return submit(actor,term,mode,args,until)

# Earlier active reading operations keep their owner and reservation.
# Only the custodian persists the shared file recognition facts.
func share_recognition(custodian) -> void:
	custodian.seen.merge(seen)
	seen = custodian.seen
	_owns_recognition = false

func close() -> void:
	if media != null:
		media.close()
	media = null
	_terminal.clear()
	work.clear()
	results.clear()
	files = null
	permits = null
	lawful = Callable()
	paper = null
	facts = null
	clock = null

func accessible(actor: String, term: int, channel: String, piece: Dictionary, now: int) -> bool:
	return permits.permits.call(actor,term,channel,"note",now) and rules.channels.has(channel) and paper.held(actor,channel,rules.channels[channel],piece,now)

func quote(actor: String, term: int, ref: String, version: int, part: int, now: int) -> Dictionary:
	var key := JSON.stringify([actor,term,ref,version,part])
	var doc: Dictionary = files.resolve.call(actor,ref,version,now)
	if not seen.has(key) or not doc.get("quote",false) or not permits.permits.call(actor,term,doc.channel,"file",now):
		return {}
	return {"status":"ok","permit":Vault.identity(),"reference":ref,"version":version,
		"part":part,"text":doc.parts[part],"until":doc.until}

func submit(actor: String, term: int, mode: String, args: Dictionary, until: int) -> Dictionary:
	var now: int = facts.cursor().at
	var channel: String = args.get("channel","")
	var carrier := ""
	var parts := []
	var id := Vault.identity()
	if mode == "directory":
		if not rules.channels.has(channel) or until<=now or not permits.permits.call(actor,term,channel,"file",now):
			return {"status":"unavailable"}
		for name in files.list_for.call(actor,now):
			var header: Dictionary = files.header.call(actor,name,now)
			if header.get("channel")==channel and [header.reference,header.version] not in args.get("seen_headers",[]):
				parts.append(name)
		if parts.is_empty():
			parts.append("")
	elif mode == "file":
		var doc: Dictionary = files.resolve.call(actor,args.reference,args.version,now)
		if doc.is_empty() or doc.kind == "message":
			return {"status":"unavailable"}
		channel = doc.channel
		until = mini(until,doc.until)
		if doc.has("emergency_posts") or doc.has("register"):
			carrier = doc.carrier
		for index in doc.parts.size():
			if args.has("parts") and index not in args.parts:
				continue
			if args.get("reread",false) or not seen.has(JSON.stringify([actor,term,args.reference,args.version,index])):
				parts.append(index)
	elif mode in ["write","reopen"]:
		parts = args.parts.duplicate(true)
	if not rules.channels.has(channel) or parts.is_empty() or until <= now:
		return {"status":"unavailable"}
	var row := {"actor":actor,"term":term,"mode":mode,"channel":channel,"parts":parts,
		"at":now,"index":0,"id":id,"until":until,"args":args.duplicate(true),"stage":"ready"}
	if carrier!="": row.carrier = carrier
	work[id] = row
	var status := _begin(row)
	if status != "pending":
		work.erase(id)
		return {"status":status}
	return {"status":"accepted","operation":id}

func _valid(row: Dictionary, now: int) -> bool:
	var purpose := "file" if row.mode in ["file","directory"] else "note"
	if row.mode=="file" and row.has("carrier"): purpose = "emergency"
	if row.until <= now or not permits.permits.call(row.actor,row.term,row.channel,purpose,now):
		return false
	if row.args.has("permit") and (not lawful.is_valid() or not lawful.call(row.actor,row.args.permit,now)):
		return false
	if row.mode == "file":
		return not files.resolve.call(row.actor,row.args.reference,row.args.version,now).is_empty()
	if row.mode == "directory":
		return row.parts[row.index] == "" or row.parts[row.index] in files.list_for.call(row.actor,now)
	if row.mode == "reopen":
		return accessible(row.actor,row.term,row.channel,row.parts[row.index],now)
	return true

func _begin(row: Dictionary) -> String:
	var cut: Dictionary = facts.cursor()
	if not _valid(row,cut.at):
		return "unavailable"
	var rule: Dictionary = rules.channels[row.channel]
	var op := "store" if row.mode == "write" else "display"
	if not rule.get("functions",{}).has(op) or op == "display" and not rule.get("effects",{}).has("display"):
		return "unavailable"
	var id := Vault.identity()
	row.active = id
	row.stage = "claiming"
	var eligible := func(action): return _valid(row,cut.at) and action.device and action.due<row.until and (not row.has("carrier") or row.carrier==action.item)
	var step: Dictionary = media.begin(_receive.bind(row),eligible,id,row.actor,row.channel,rule,op,cut,true)
	return step.status

func _receive(status: String, act: Dictionary, row: Dictionary) -> bool:
	if not work.has(row.id) or row.get("active")!=act.id: return false
	if status=="busy" and row.args.get("wait",false) and _valid(row,facts.cursor().at):
		row.stage = "waiting"
		row.latest = row.until-act.duration
		row.claim = act.duplicate(true)
		_listen(row)
		return false
	if status!="started":
		_end(row,status)
		_wake.call()
		return false
	var op: String = act.op
	var id: String = act.id
	if act.due >= row.until or not act.device or (row.has("carrier") and row.carrier != act.item):
		_end(row,"interrupted")
		return false
	row.carrier = act.item
	if op == "display":
		act.contact = Vault.identity()
	var ticket: Dictionary = clock.plan(id,0,act.due,{"operation":row.id})
	if ticket.status != "scheduled":
		_end(row,"interrupted")
		return false
	row.stage = "operating"
	row.active = id
	return true

func prepare(job: Dictionary, at: int) -> Dictionary:
	var row: Dictionary = work[job.data.operation]
	var act: Dictionary = media.active[job.id]
	var rule: Dictionary = rules.channels[row.channel]
	if not _valid(row,at) or not media.eligible(act,rule,at):
		return {"result":{"status":"interrupted"}}
	var cut := {"run":facts.cursor().run,"seq":act.seq,"at":act.start}
	var group = facts.begin(act.id,act.item,"personal_record",cut)
	var size := 0
	if row.mode == "write":
		size = row.parts[row.index].to_utf8_buffer().size()
	else:
		media.view.stimulus(group,rule.effects.display,act,at)
	if not paper.contribute(group,act,size):
		return {"result":{"status":"unavailable"}}
	return {"group":group}

func settled(job: Dictionary, result: Dictionary) -> void:
	var row: Dictionary = work[job.data.operation]
	var act: Dictionary = media.active[job.id]
	media.finish(job.id)
	if not result.status in ["applied","already_applied"]:
		_end(row,"interrupted")
		return
	if row.mode == "write":
		_emit(row,{"extent":act.id,"carrier":act.item,"index":row.index,"at":act.due})
		_next(row)
	else:
		row.stage = "recognizing"
		reading[act.contact] = row.id
		media.display(act.contact,act,_span(row),result.effect)

static func _span(row: Dictionary) -> Dictionary:
	return {"reference":row.args.get("reference",""),"version":row.args.get("version",0),
		"part":row.parts[row.index],"operation":row.id,"mode":row.mode,"channel":row.channel}

func _emit(row: Dictionary, result: Dictionary) -> void:
	results.append({"actor":row.actor,"term":row.term,"operation":row.id,"mode":row.mode,"result":result})

func _end(row: Dictionary, status: String) -> void:
	_terminal[row.id] = [row.actor,row.term,1]
	_emit(row,{"status":status,"epoch":1})
	work.erase(row.id)

func _next(row: Dictionary) -> void:
	row.index += 1
	if row.get("stopping",false):
		_end(row,"stopped")
		return
	if row.index == row.parts.size():
		_end(row,"finished")
	else:
		row.stage = "ready"

func cancel(id: String, actor: String, term: int) -> String:
	var row: Dictionary = work.get(id,{})
	if facts==null or row.get("actor")!=actor or row.term!=term: return "unavailable"
	if row.stage=="operating" and clock.cancel(clock.result(row.active))!="cancelled":
		row.stopping = true
		return "stopping"
	if row.stage=="recognizing":
		row.stopping = true
		return "stopping"
	if row.stage in ["waiting","operating","claiming"]: media.finish(row.active)
	_end(row,"stopped")
	return "stopped"

func _recognize(row: Dictionary, page: Dictionary, now: int) -> void:
	var piece = row.parts[row.index]
	var data := {"at":page.at,"link":page.link,"source":"C2","channel":row.channel}
	if row.mode == "directory":
		if piece == "":
			data.empty = true
		else:
			data.merge(files.header.call(row.actor,piece,now))
	elif row.mode == "file":
		var doc: Dictionary = files.resolve.call(row.actor,row.args.reference,row.args.version,now)
		data.merge(files.header.call(row.actor,doc.id,now))
		data.part = piece
		data.text = doc.parts[piece]
		data.read_at = page.at
		data.features = doc.get("maps",{}).get(piece,[]).duplicate(true)
		if doc.has("emergency_posts"):
			data.emergency_posts = doc.emergency_posts.duplicate()
		if doc.get("appointments",{}).has(piece):
			data.appointment = doc.appointments[piece].duplicate()
		var gaps := []
		seen[JSON.stringify([row.actor,row.term,data.reference,data.version,piece])] = true
		for i in doc.parts.size():
			if not seen.has(JSON.stringify([row.actor,row.term,data.reference,data.version,i])):
				gaps.append(i)
		data.gaps = gaps
	else:
		data.index = row.index
		data.source = "note"
	_emit(row,data)

func _advance(cut: Dictionary, _serial: int) -> String:
	var now: int = cut.at
	for page in media.collect():
		var row: Dictionary = work.get(reading.get(page.id,""),{})
		reading.erase(page.id)
		if row.is_empty():
			continue
		if not _valid(row,now):
			_end(row,"interrupted")
			continue
		if not page.span.is_empty():
			_recognize(row,page,now)
		_next(row)
	for row in work.values():
		if not _valid(row,now):
			cancel(row.id,row.actor,row.term)
		elif row.stage == "ready" and _begin(row) != "pending":
			_end(row,"interrupted")
		elif row.stage == "operating" and not media.eligible(media.active[row.active],rules.channels[row.channel],now):
			cancel(row.id,row.actor,row.term)
	return ""

func take_results() -> Array:
	if facts == null or not facts.accepting_input():
		return []
	var out := results
	results = []
	return out

func capture() -> Dictionary:
	return {"work":work,"terminal":_terminal,"results":results,"reading":reading,"media":media.capture(),"seen":seen if _owns_recognition else {}}

func restore(state: Dictionary) -> bool:
	if not state.get("results") is Array or not state.get("media") is Dictionary or not media.restore(state.media,rules.channels):
		return false
	for key in ["work","reading","seen"]:
		if not state.get(key) is Dictionary:
			return false
		set(key,state[key])
	_terminal = state.get("terminal",{}).duplicate(true)
	results = state.results
	var operating := media.active.duplicate()
	var jobs: Dictionary = clock.pending_work()
	if jobs.size() != operating.size():
		return false
	if reading.size() != media.reading.size():
		return false
	for id in work:
		var row = work[id]
		if not row is Dictionary or row.get("id") != id or row.get("stage") not in ["operating","recognizing","ready","waiting"]:
			return false
		if not row.get("args") is Dictionary or not row.get("parts") is Array or not row.get("index") is int or row.index < 0 or row.index >= row.parts.size():
			return false
		if row.get("mode") not in ["directory","file","reopen","write"]:
			return false
		if not lawful.is_valid() and (row.get("mode") not in ["file","directory"] or row.args.has("permit")):
			return false
		if row.stage=="waiting":
			if not row.args.get("wait",false) or row.get("claim",{}).get("id")!=row.get("active") or row.claim.actor!=row.actor or row.latest!=row.until-row.claim.duration: return false
			_listen(row)
		if row.stage == "operating":
			var act: Dictionary = operating.get(row.get("active"),{})
			if act.is_empty() or not act.manual or act.op != ("store" if row.mode == "write" else "display"):
				return false
			if act.actor != row.get("actor") or act.term != row.get("term") or act.channel != row.get("channel") or act.get("item") != row.get("carrier"):
				return false
			if act.op == "display" and (not act.get("contact") is String or act.contact.is_empty()):
				return false
			var ticket: Dictionary = jobs.get(act.id,{})
			if ticket.is_empty() or ticket.data.get("operation") != id or ticket.start != act.start or ticket.due != act.due:
				return false
			operating.erase(act.id)
		elif row.stage == "recognizing" and id not in reading.values():
			return false
	for key in reading:
		var ticket: Dictionary = media.reading.get(key,{})
		if ticket.get("id") != key or not ticket.get("span") is Dictionary or ticket.span.get("operation") != reading[key]:
			return false
		# A cancelled operation can still have a sensory receipt in flight.
		var pending: Dictionary = work.get(reading[key],{})
		if pending.is_empty():
			continue
		if pending.stage != "recognizing" or ticket.get("op") != pending.get("active") or ticket.span != _span(pending):
			return false
		if ticket.get("actor") != pending.actor or ticket.get("term") != pending.term:
			return false
	return operating.is_empty()

func read_close(actor: String, term: int, id: String, epoch: int) -> String:
	if epoch!=1: return "unknown"
	if not work.has(id): return "closed" if _terminal.get(id)==[actor,term,epoch] else "unknown"
	return cancel(id,actor,term)

func _listen(row: Dictionary) -> void:
	var notify := func():
		if not work.has(row.id) or row.stage!="waiting": return
		row.stage = "ready"
		row.erase("claim")
		row.erase("active")
	media.resources.observe.call(row.claim,rules.channels[row.channel],notify)

func next_at() -> int:
	var due := -1
	for row in work.values():
		if row.stage=="waiting": due = row.latest if due<0 else mini(due,row.latest)
	return due

func collect_due(cut: Dictionary) -> Dictionary:
	for row in work.values():
		if row.stage=="waiting" and row.latest<=cut.at:
			media.finish(row.active)
			_end(row,"expired")
	return {}

func applied(_receipts: Dictionary) -> String:
	return ""
