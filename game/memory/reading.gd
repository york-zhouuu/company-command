extends RefCounted
const Vault = preload("../runtime/vault.gd")
const Materials = preload("materials.gd")
const Experience = preload("experience.gd")
var physical
var custody
var file_available: Callable
var sources
var catalog

func _reference(book: Dictionary, args: Dictionary, use: String, now: int) -> Dictionary:
	var ref: String = args.get("reference","")
	var known: Dictionary = book.known.get(ref,{})
	if known.is_empty() or known.term != book.term or known.until <= now or known.version != args.get("version"):
		return {}
	if known.provider == "B1":
		return sources.message(book.actor,"reference",{"id":Vault.identity(),"reference":ref,"version":known.version,
			"part":args.get("part",-1),"use":use})
	if use == "bookmark":
		if not file_available.call(book.actor,ref,known.version,now):
			return {}
		return {"status":"ok","reference":ref,"version":known.version,"until":known.until}
	return custody.quote_read.call(book.actor,book.term,ref,known.version,args.get("part",-1),now)

func submit(book: Dictionary, s: Dictionary, op: String, args: Dictionary, now: int) -> Dictionary:
	var owner := Materials.key(s)
	var mode: String = args.get("mode","open")
	var until := mini(s.until,args.get("until",s.until))
	if until <= now:
		return {"status":"expired"}
	var data := {"id":Vault.identity(),"until":until,"wait":args.get("wait",false)==true,"channel":args.get("channel","")}
	if s.purpose=="emergency" and mode=="inspect": data.emergency_post = s.post
	var note := {}
	var mark: String = args.get("bookmark","")
	if mark != "":
		var item: Dictionary = book.marks.get(mark,{})
		if item.is_empty() or item.purpose != s.purpose or item.get("closed",false) or item.until <= now:
			return {"status":"unavailable"}
		args = args.duplicate()
		args.reference = item.reference
		args.version = item.version
	if op in ["bookmark","excerpt"]:
		var ref := _reference(book,args,"bookmark" if op == "bookmark" else "quote",now)
		if ref.get("status") != "ok":
			return {"status":"unavailable"}
		if op == "bookmark":
			var id := Vault.identity()
			ref.purpose = s.purpose
			ref.reason = args.get("reason","")
			book.marks[id] = ref
			return {"status":"ok","bookmark":id,"until":ref.until}
		data.permit = ref.permit
		book.permits[ref.permit] = {"reference":ref.reference,"until":ref.until,"version":ref.version,"part":args.part}
		data.parts = [ref.text]
		until = mini(until,ref.until)
	if op in ["note","excerpt","reopen"]:
		var name: String = args.get("note","")
		var previous: Dictionary = book.notes.get(name,{})
		if name != "" and (previous.is_empty() or previous.closed or args.get("version") != previous.version):
			return {"status":"unavailable"}
		if not previous.is_empty() and (previous.purpose != s.purpose or previous.term != s.term):
			return {"status":"unavailable"}
		for id in args.get("refs",[]):
			if not book.rows.has(id) or book.rows[id].restricted or not Experience.received(book.work.get(owner,{}),book.rows[id]):
				return {"status":"invalid_basis"}
		if op == "reopen":
			if previous.is_empty() or previous.parts.is_empty():
				return {"status":"unavailable"}
			mode = "reopen"
			note = previous
			data.channel = note.channel
			data.parts = note.parts.duplicate(true)
			if note.has("permit"):
				data.permit = note.permit
		else:
			mode = "write"
			if op == "note":
				if not args.get("parts") is Array or not args.parts.all(func(v): return v is String and v != ""):
					return {"status":"invalid_range"}
				data.parts = args.parts
			note = {"id":Vault.identity(),"version":previous.get("version",0)+1,"channel":data.channel,
				"previous":name,"parts":[],"closed":false,"term":s.term,"purpose":s.purpose,"basis":args.get("refs",[])}
			if data.has("permit"):
				note.permit = data.permit
	elif mode == "resume":
		var prior: Dictionary = book.reading.get(args.get("operation",""),{})
		if prior.get("owner") != owner or prior.status not in ["interrupted","stopped","busy"] or prior.term!=book.term:
			return {"status":"unavailable"}
		if prior.provider=="B1":
			data.operation = prior.id
			var resumed: Dictionary = sources.message(book.actor,"resume",data)
			if resumed.status == "accepted":
				prior.status = "reading"
				prior.epoch = resumed.epoch
				prior.input.wait = data.wait
				prior.until = until
			return resumed
		if prior.mode not in ["directory","file"]:
			return {"status":"unavailable"}
		mode = prior.mode
		data.channel = prior.input.channel
		if mode=="file":
			data.reference = prior.input.reference
			data.version = prior.input.version
			if prior.input.has("parts"): data.parts = prior.input.parts.duplicate()
		else:
			var seen: Array = prior.input.get("seen_headers",[]).duplicate(true)
			for id in prior.results:
				var raw: Dictionary = book.rows.get(id,{}).get("raw",{})
				if raw.has_all(["reference","version"]):
					var key := [raw.reference,raw.version]
					if key not in seen: seen.append(key)
			data.seen_headers = seen
	elif mode=="emergency":
		var original: Dictionary = custody.emergency.call(book.actor,args.get("post",""),now,args.get("register",false))
		if original.is_empty(): return {"status":"unavailable"}
		data.reference = original.reference
		data.version = original.version
		data.channel = original.channel
		data.reread = true
		mode = "file"
	elif mode == "open":
		var known: Dictionary = book.known.get(args.get("reference",""),{})
		if known.is_empty() or known.version != args.get("version") or known.term != book.term:
			return {"status":"unavailable"}
		data.reference = args.reference
		data.version = args.version
		data.reread = args.get("reread",false)
		if args.has("parts"):
			data.parts = args.parts
		if known.provider == "C2":
			mode = "inspect" if known.kind == "message" else "file"
			data.channel = known.channel
	elif mode not in ["inspect","directory"]:
		return {"status":"invalid_range"}
	var provider := "E3"
	var reply: Dictionary
	match mode:
		"inspect","open":
			provider = "B1"
			reply = sources.message(book.actor,mode,data)
		"directory","file":
			provider = "C2"
			reply = custody.read.call(book.actor,book.term,mode,data,until)
		_:
			reply = physical.submit.call(book.actor,book.term,mode,data,until)
	if reply.status != "accepted":
		return reply
	var row := {"id":reply.operation,"mode":mode,"status":"reading","results":[],"provider":provider,
		"at":now,"epoch":reply.get("epoch",1),"owner":owner,"term":book.term,"until":until,"input":data,"completed":0}
	if not note.is_empty():
		row.note = note.id
		row.version = note.version
		if mode == "write":
			book.notes[note.id] = note
	book.reading[row.id] = row
	return reply

func stop(book: Dictionary, row: Dictionary, now: int) -> void:
	if row.status != "reading":
		return
	var status: String
	match row.provider:
		"B1": status = sources.message(book.actor,"stop",{"id":Vault.identity(),"operation":row.id,"epoch":row.get("epoch",1)}).status
		"C2": status = custody.cancel_read.call(row.id,book.actor,row.term)
		_: status = physical.cancel.call(row.id,book.actor,row.term)
	if status not in ["stopped","stopping"]: return
	row.status = status
	if status=="stopped": row.elapsed = now-row.at

func receive(book: Dictionary, operation: String, data: Dictionary, provider: String, now: int) -> void:
	var row: Dictionary = book.reading.get(operation,{})
	if row.get("term",book.term) != book.term:
		return
	if data.get("epoch",row.get("epoch",1))!=row.get("epoch",1): return
	if data.has("status"):
		if not row.is_empty() and data.status != "empty":
			row.status = data.status
			row.elapsed = now-row.at
		return
	if data.has("extent"):
		var note: Dictionary = book.notes[row.note]
		note.parts.append({"extent":data.extent,"carrier":data.carrier,"at":data.at,"text":row.input.parts[data.index]})
		row.completed += 1
		return
	if data.get("empty",false):
		return
	if data.get("source") == "note" and provider == "E3":
		var note: Dictionary = book.notes[row.note]
		if note.closed:
			return
		data.text = note.parts[data.index].text
		data.family = note.id
		data.note = note.id
		data.written = note.parts[data.index].at
		if note.has("permit"):
			data.permit = note.permit
	var kind := "B1" if provider == "B1" else ("note" if data.has("note") else "C2")
	var id := Experience.add(book,kind,data,now,catalog,book.notes.get(data.get("note",""),{}).get("basis",[]))
	if not row.is_empty():
		row.results.append(id)
		row.completed += 1

func refresh(book: Dictionary, now: int, schedule: Callable) -> void:
	for ref in book.known.keys():
		var known: Dictionary = book.known[ref]
		if known.term != book.term or known.provider == "C2" and not file_available.call(book.actor,ref,known.version,now):
			Experience.revoke(book,ref,now)
	for note in book.notes.values():
		if note.closed:
			continue
		var valid: bool = note.term == book.term and note.parts.all(func(piece): return physical.accessible.call(book.actor,book.term,note.channel,piece,now))
		if not valid and not note.get("lost",false):
			note.lost = true
			var affected := []
			for entry in book.rows.values():
				if entry.raw.get("note") == note.id:
					affected.append(entry.id)
			Experience.change(book,affected,"carrier",now)
		if valid:
			note.lost = false
	for row in book.reading.values():
		if row.status != "reading":
			continue
		if book.work.get(row.owner,{}).get("phase") in ["paused","ended"] or row.term != book.term or not book.active or not book.awake or row.until <= now or book.revoked.has(row.input.get("reference")):
			stop(book,row,now)
			if row.status=="stopped": row.status = "interrupted"
		else:
			schedule.call(row.until)
