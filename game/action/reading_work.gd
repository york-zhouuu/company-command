extends RefCounted
## E3 owns the time and physical progress of C2 file access and personal notes.
const Vault = preload("../runtime/vault.gd")
var media
var paper = preload("../equipment/notebook.gd").new()
var permits
var files
var rules
var facts
var clock
var work := {}
var reading := {}
var results := []
var seen := {}
var lawful: Callable

func configure(world, queue, operator, custody, authority, equipment, catalog) -> void:
	files = custody
	permits = authority
	media = operator
	rules = catalog
	facts = world.access("E3")
	clock = queue.bind("E3.reading",self)
	media.view = preload("../world/communication_view.gd").new()
	media.view.reader = facts
	paper.equipment = equipment
	paper.directory = files.appointments
	media.device.owner = equipment
	media.device.directory = files.appointments

func accessible(actor: String, term: int, channel: String, piece: Dictionary, now: int) -> bool:
	return permits.permits(actor,term,channel,"note",now) and rules.channels.has(channel) and paper.held(actor,channel,rules.channels[channel],piece,now)

func quote(actor: String, term: int, ref: String, version: int, part: int, now: int) -> Dictionary:
	var key := JSON.stringify([actor,term,ref,version,part])
	var doc: Dictionary = files.resolve(actor,ref,version,now)
	if not seen.has(key) or not doc.get("quote",false) or not permits.permits(actor,term,doc.channel,"file",now):
		return {}
	return {"status":"ok","permit":Vault.identity(),"reference":ref,"version":version,
		"part":part,"text":doc.parts[part],"until":doc.until}

func submit(actor: String, term: int, mode: String, args: Dictionary, until: int) -> Dictionary:
	var now: int = facts.cursor().at
	var channel: String = args.get("channel","")
	var parts := []
	var id := Vault.identity()
	if mode == "directory":
		for name in files.list_for(actor,now):
			if files.header(actor,name,now).channel == channel:
				parts.append(name)
		if parts.is_empty():
			parts.append("")
	elif mode == "file":
		var doc: Dictionary = files.resolve(actor,args.reference,args.version,now)
		if doc.is_empty() or doc.kind == "message":
			return {"status":"unavailable"}
		channel = doc.channel
		until = mini(until,doc.until)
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
	work[id] = row
	var status := _begin(row)
	if status != "started":
		work.erase(id)
		return {"status":status}
	return {"status":"accepted","operation":id}

func _valid(row: Dictionary, now: int) -> bool:
	var purpose := "file" if row.mode in ["file","directory"] else "note"
	if row.until <= now or not permits.permits(row.actor,row.term,row.channel,purpose,now):
		return false
	if row.args.has("permit") and not lawful.call(row.actor,row.args.permit,now):
		return false
	if row.mode == "file":
		return not files.resolve(row.actor,row.args.reference,row.args.version,now).is_empty()
	if row.mode == "directory":
		return row.parts[row.index] == "" or row.parts[row.index] in files.list_for(row.actor,now)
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
	var step: Dictionary = media.begin(id,row.actor,row.channel,rule,op,cut,true)
	if step.status != "started":
		return step.status
	var act: Dictionary = step.action
	if act.due >= row.until or not act.device or (row.has("carrier") and row.carrier != act.item):
		media.finish(id)
		return "unavailable"
	row.carrier = act.item
	if op == "display":
		act.contact = Vault.identity()
	var ticket: Dictionary = clock.plan(id,0,act.due,{"operation":row.id})
	if ticket.status != "scheduled":
		media.finish(id)
		return ticket.status
	row.stage = "operating"
	row.active = id
	return "started"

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
		media.display(act.contact,act,{"reference":row.args.get("reference",""),"version":row.args.get("version",0),
			"part":row.index,"operation":row.id},result.effect)

func _emit(row: Dictionary, result: Dictionary) -> void:
	results.append({"actor":row.actor,"term":row.term,"operation":row.id,"mode":row.mode,"result":result})

func _end(row: Dictionary, status: String) -> void:
	_emit(row,{"status":status})
	work.erase(row.id)

func _next(row: Dictionary) -> void:
	row.index += 1
	if row.index == row.parts.size():
		_end(row,"finished")
	else:
		row.stage = "ready"

func cancel(id: String, actor: String, term: int) -> bool:
	var row: Dictionary = work.get(id,{})
	if row.get("actor") != actor or row.term != term:
		return false
	if row.stage == "operating":
		if clock.cancel(clock.result(row.active)) != "cancelled":
			return false
		media.finish(row.active)
	_end(row,"interrupted")
	return true

func _recognize(row: Dictionary, page: Dictionary, now: int) -> void:
	var piece = row.parts[row.index]
	var data := {"at":page.at,"link":page.link,"source":"C2","channel":row.channel}
	if row.mode == "directory":
		if piece == "":
			data.empty = true
		else:
			data.merge(files.header(row.actor,piece,now))
	elif row.mode == "file":
		var doc: Dictionary = files.resolve(row.actor,row.args.reference,row.args.version,now)
		data.merge(files.header(row.actor,doc.id,now))
		data.part = piece
		data.text = doc.parts[piece]
		data.read_at = page.at
		data.features = doc.get("maps",{}).get(piece,[]).duplicate(true)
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

func collect(now: int) -> Array:
	for page in media.collect():
		var row: Dictionary = work.get(reading.get(page.id,""),{})
		reading.erase(page.id)
		media.completed.erase(page.id)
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
		elif row.stage == "ready" and _begin(row) != "started":
			_end(row,"interrupted")
		elif row.stage == "operating" and not media.eligible(media.active[row.active],rules.channels[row.channel],now):
			cancel(row.id,row.actor,row.term)
	var out := results
	results = []
	return out

func capture() -> Dictionary:
	return {"work":work,"results":results,"reading":reading,"media":media.capture(),"seen":seen}

func restore(state: Dictionary) -> bool:
	if not state.get("results") is Array or not state.get("media") is Dictionary or not media.restore(state.media):
		return false
	for key in ["work","reading","seen"]:
		if not state.get(key) is Dictionary:
			return false
		set(key,state[key])
	results = state.results
	for row in work.values():
		if row.index < 0 or row.index >= row.parts.size():
			return false
		if row.stage == "operating" and (not media.active.has(row.active) or clock.result(row.active).status != "pending"):
			return false
	for key in reading:
		if not media.reading.has(key):
			return false
	return true
