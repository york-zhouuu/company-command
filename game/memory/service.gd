extends "../runtime/memory_schedule.gd"
const Experience = preload("experience.gd")
const Activities = preload("activities.gd")
const Materials = preload("materials.gd")
const Work = preload("work.gd")
const Journal = preload("../communication/journal.gd")
const FORMAT := "personal-memory/1"
var ports
var attendance: Callable
var conscious: Callable
var feelings
var sources = preload("sources.gd").new()
var catalog = preload("../resources/memory_catalog.gd").new()
var files
var feedback
var reading = preload("reading.gd").new()
var journal = Journal.new()
var people := {}
var processing_available := false
var tickets := {}
var due := -1

func input_for(role: String) -> Callable:
	return ports.for_owner(role) if ports != null else Callable()

func configure(modules: Dictionary, issuers: Dictionary, access: Dictionary) -> String:
	reading.physical = access.reading
	if access.channel == null or not access.personal.is_valid() or not access.messages.is_valid():
		return "B3/missing_input"
	files = access.files
	feedback = access.authority
	point = access.point
	channel = access.channel
	attendance = access.attendance
	conscious = access.conscious
	feelings = access.feelings
	sources.bind_personal = access.personal
	sources.bind_messages = access.messages
	if modules.get("B3",{}).get("version",1) != 1:
		return "B3/unsupported_version"
	var issue: String = catalog.freeze(modules.get("G6",{}).get("memory",{}))
	if not issue.is_empty():
		return "G6/"+issue
	reading.catalog = catalog
	reading.sources = sources
	reading.physical.bind_permits(_lawful)
	reading.file_available = files.available
	ports = preload("../runtime/memory_access.gd").new(self,point.call().run,issuers)
	processing_available = ports.for_owner("X3").is_valid()
	return _attend(time())

func grant(actor: String) -> Dictionary:
	var book: Dictionary = people.get(actor,{})
	if not book.get("active",false):
		return {}
	var current: Dictionary = files.grant(actor,time())
	return current if current.get("term") == book.term and current.person == book.person else {}

func _lawful(actor: String, permit: String, now: int) -> bool:
	var entry: Dictionary = people.get(actor,{}).get("permits",{}).get(permit,{})
	return entry.get("until",now) > now and people[actor].active

func _attend(now: int) -> String:
	var present: Array = attendance.call()
	var identities := {}
	for actor in people:
		var old: Dictionary = people[actor]
		if old.active and actor not in present:
			old.active = false
			old.awake = false
			old.ended = now
			_retire(old,now)
	for actor in present:
		var g: Dictionary = files.grant(actor,now)
		if g.is_empty() or not catalog.profiles.has(g.profile) or identities.has(g.person):
			return "C2/G6/missing_or_ambiguous_memory_profile/"+actor
		identities[g.person] = true
		if not people.has(actor):
			var book := Experience.create(actor,g,catalog.profiles[g.profile],now)
			people[actor] = book
			for item in files.prior.get(g.person,[]):
				Experience.add(book,"prior",item,now,catalog)
		var current: Dictionary = people[actor]
		if not current.active or current.person != g.person or current.profile != g.profile:
			return "C2/inconsistent_attendance"
		if current.term != g.term:
			_retire(current,now)
			current.term = g.term
		current.awake = conscious.call(actor)
		_deadline(g.until)
	return ""

func _retire(book: Dictionary, now: int) -> void:
	for ref in book.known.keys():
		Experience.revoke(book,ref,now)
	for row in book.reading.values():
		reading.stop(book,row,now)
	for job in book.jobs.values():
		if job.status in ["active","waiting","paused"]:
			Activities.halt(job,"expired",now)
	book.focus.clear()
	for packet in book.packets.values():
		packet.closed = true
	for work in book.work.values():
		work.phase = "ended"
	for job in book.processing.values():
		if job.status in ["queued","claimed"]:
			job.status = "cancelled"
	sources.ports.erase(book.actor)
	book.events.append({"term_end":book.term,"at":now})

func _deadline(at: int) -> void:
	if at >= 0 and at < 9223372036854775807 and (due < 0 or at < due):
		due = at

func _receive(actor: String, use: String, data: Dictionary, id: String) -> void:
	var book: Dictionary = people[actor]
	var now := time()
	data.source_event = id
	match use:
		"withdrawals":
			Experience.revoke(book,data.get("reference",data.get("permit","")),now)
		"portions":
			reading.receive(book,data.get("operation",""),data,"B1",now)
		_:
			Experience.add(book,use,data,now,catalog)

func _visible(guard: Dictionary) -> bool:
	var work: Dictionary = people.get(guard.actor,{}).get("work",{}).get(guard.owner,{})
	return work.get("phase","ended") != "ended" and guard.refs.all(func(ref): return ref in work.refs)

func advance(cut: Dictionary, serial: int) -> String:
	if phase != "running":
		return ""
	due = -1
	var issue := _attend(cut.at)
	if issue != "":
		return issue
	for actor in people:
		var book: Dictionary = people[actor]
		if not book.active:
			continue
		var p: Dictionary = catalog.profiles[book.profile]
		issue = sources.pull(actor,book.term,cut.at,p.page,_receive)
		if issue != "":
			return "B3/"+issue
		if book.awake:
			var delivery: Dictionary = feelings.delivery(actor,cut.at)
			for felt in delivery.items:
				var material: Dictionary = felt.value.duplicate(true)
				material.merge({"change":felt.change,"at":felt.at,"family":felt.id})
				Experience.add(book,"feeling",material,cut.at,catalog)
			_deadline(delivery.due)
	for item in reading.physical.take_results():
		var book: Dictionary = people.get(item.actor,{})
		if book.get("active",false) and book.term == item.term:
			reading.receive(book,item.operation,item.result,"E3",cut.at)
	for item in feedback.collect():
		var book: Dictionary = people.get(item.actor,{})
		if book.get("active",false) and book.term == item.term:
			Experience.add(book,"D1",item,cut.at,catalog)
	for book in people.values():
		if not book.active:
			continue
		reading.refresh(book,cut.at,_deadline)
		_deadline(Experience.refresh(book,catalog.profiles[book.profile],cut.at))
		Activities.advance(book,cut.at,catalog,_deadline)
		Work.update(book,journal,cut.at,_deadline)
	journal.prune(_visible)
	settled_cut = [cut.seq,cut.at]
	round_id = serial
	if due >= 0:
		wake(due)
	return fault

func request(s: Dictionary, op: String, args: Dictionary, token: String) -> Dictionary:
	var now := time()
	if phase != "running" or s.run != point.call().run or grant(s.actor).is_empty():
		return {"status":"obsolete"}
	var book: Dictionary = people[s.actor]
	if not book.awake and s.role in ["C1","C3","C4","X3"]:
		return {"status":"interrupted"}
	var owner := Materials.key(s)
	var link: Dictionary = book.work.get(owner,{})
	if op == "changes" and s.role == "C4":
		var scoped: Dictionary = book.packets.get(s.package,{})
		if not Materials.matches(book,s,scoped):
			return {"status":"unavailable"}
		return Materials.check(book,s,scoped,now)
	if op in ["handled","understood","changes"]:
		if not args.has("page") or op == "changes" and (link.get("phase") != "active" or link.until <= now):
			return {"status":"inactive"}
		journal.prune(_visible)
		return journal.page(Work.address(s,op),args,token,now)
	if s.role in ["C1","C3"] and link.get("phase") == "ended":
		return {"status":"inactive"}
	if op == "progress":
		return Activities.state(book,s,args.get("operation",""),now)
	if op in ["material","briefing","expand","context"] and s.role in ["C1","C3","B4"]:
		if op == "expand" and args.get("refs",[]).is_empty():
			return {"status":"invalid_range"}
		if s.role == "B4" and args.has("actor") and args.actor != s.actor:
			return {"status":"forbidden"}
		return Materials.build(book,s,args,catalog.profiles[book.profile],now)
	var packet: Dictionary = book.packets.get(args.get("package",s.package),{})
	if op in ["context","space","recheck","basis","interpret","used","organize","result"]:
		var status := Materials.check(book,s,packet,now)
		if op == "basis":
			return {"status":status.status}
		if s.role == "X3" and op == "context" and args.get("external",false) and not "external" in s.permissions:
			return {"status":"forbidden"}
		if status.status != "current" or op == "recheck":
			return status
		if op == "context":
			return packet.view
		if op == "space":
			return Materials.space(packet.view)
	if link.get("phase") == "ended" or link.get("phase") == "paused" and op not in ["attach","detach","cancel"]:
		return {"status":"inactive"}
	if not args.get("id") is String or args.id == "" or args.get("generation",s.generation) != s.generation:
		return {"status":"invalid_request"}
	var unique := JSON.stringify([owner,op,args.id,s.package])
	var prior: Dictionary = book.requests.get(unique,{})
	if not prior.is_empty():
		if s.role == "X3" and prior.get("run") != s.run:
			return {"status":"obsolete"}
		if prior.args != args:
			return {"status":"conflict"}
		if prior.reply.has("material"):
			return {"status":"duplicate","operation":args.get("operation","")}
		return prior.reply
	var reply := _act(book,s,op,args,packet,now)
	book.requests[unique] = {"run":s.run,"at":now,"args":args,"reply":reply}
	wake(now)
	return reply

func _act(book: Dictionary, s: Dictionary, op: String, args: Dictionary, packet: Dictionary, now: int) -> Dictionary:
	var owner := Materials.key(s)
	match op:
		"feedback":
			return feedback.disclose(s.actor,s.term,args,now)
		"publish":
			return {"status":"accepted" if files.publish(args.get("document",{}),now) else "rejected"}
		"withdraw":
			return {"status":"accepted" if files.withdraw(args.get("document",""),args.get("version",0),now) else "unavailable"}
		"settle":
			var entries := []
			for ref in args.get("refs",[]):
				if not book.rows.has(ref) or book.rows[ref].restricted or not ref in s.permissions:
					return {"status":"unavailable"}
				var item := Experience.retrieve(book,ref,now,0,catalog.profiles[book.profile])
				if item.is_empty() or not item.has("text") or item.has("reference") or item.kind == "note":
					return {"status":"unavailable"}
				entries.append({"text":item.text,"at":item.at,"confidence":item.get("confidence","unknown")})
			return {"status":"accepted" if files.transfer(book.person,args.get("decision",""),entries) else "rejected"}
		"attach":
			var attached := Work.attach(book,s,args,now)
			if attached.status == "accepted" and attached.phase == "paused":
				for row in book.reading.values():
					if row.owner == owner:
						reading.stop(book,row,now)
			return attached
		"detach":
			if not book.work.has(owner):
				return {"status":"unavailable"}
			book.work[owner].phase = "ended"
			Work.close(book,owner,now)
			for job in book.jobs.values():
				if job.owner == owner and job.status in ["active","waiting","paused"]:
					Activities.halt(job,"cancelled",now)
			for row in book.reading.values():
				if row.owner == owner:
					reading.stop(book,row,now)
			return {"status":"ended"}
		"read","note","reopen","bookmark","excerpt":
			return reading.submit(book,s,op,args,now)
		"recall","maintain","release":
			return Activities.start(book,s,op,args,now,catalog.profiles[book.profile])
		"interpret":
			return Work.interpret(book,s,packet,args,now,catalog,journal)
		"used":
			return Work.receipt(book,s,packet,args,now)
		"organize","result":
			return Work.processing(book,s,op,args,packet,now,processing_available)
		"cancel":
			var id: String = args.get("operation","")
			if book.processing.has(id):
				var job: Dictionary = book.processing[id]
				packet = book.packets[job.package]
				if Materials.check(book,s,packet,now).status == "current":
					return Work.processing(book,s,op,args,packet,now,processing_available)
			var current := Activities.state(book,s,id,now)
			if current.status in ["active","paused","waiting"]:
				var next := "paused" if args.get("pause",false) and current.status == "active" else "cancelled"
				Activities.halt(book.jobs[id],next,now)
			elif current.status == "reading":
				reading.stop(book,book.reading[id],now)
			return Activities.state(book,s,id,now)
	return {"status":"unsupported"}

func capture() -> Dictionary:
	var current: Dictionary = point.call()
	return {"format":FORMAT,"point":[current.seq,current.at],"revision":catalog.revision,
		"schedule":super.capture(),"people":people,"sources":sources.capture(),"journal":journal.capture(),
		"self_feelings":feelings.capture(),"feedback":feedback.capture(),"files":files.capture(),"physical":reading.physical.capture()}.duplicate(true)

func restore(saved: Dictionary) -> bool:
	if saved == {"empty_history":true}:
		saved = capture()
	if not saved.get("self_feelings") is Dictionary:
		return false
	feelings.restore(saved.self_feelings)
	var current: Dictionary = point.call()
	if saved.get("format") != FORMAT or saved.get("revision") != catalog.revision or saved.get("point") != [current.seq,current.at]:
		return false
	for field in ["people","schedule","sources","journal","feedback","files","physical"]:
		if not saved.get(field) is Dictionary:
			return false
	if not super.restore(saved.schedule) or not sources.restore(saved.sources) or not journal.restore(saved.journal,current.at):
		return false
	if not files.restore(saved.files) or not feedback.restore(saved.feedback) or not reading.physical.restore(saved.physical):
		return false
	for actor in people:
		if not saved.people.has(actor) or saved.people[actor].get("person") != people[actor].person or saved.people[actor].get("profile") != people[actor].profile:
			return false
	for actor in saved.people:
		var book: Dictionary = saved.people[actor]
		if book.get("actor") != actor or book.get("active") != people.has(actor) or not catalog.profiles.has(book.get("profile")):
			return false
		var shape := Experience.create(actor,book,catalog.profiles[book.profile],current.at)
		for field in shape:
			if typeof(book.get(field)) != typeof(shape[field]):
				return false
		if book.active and files.grant(actor,current.at).get("term") != book.term:
			return false
		if book.changes.size() != book.revision or book.energy < 0 or book.energy > catalog.profiles[book.profile].reserve:
			return false
		for id in book.rows:
			var row: Dictionary = book.rows[id]
			if row.get("id") != id or row.get("at",current.at+1) > current.at or not row.get("raw") is Dictionary:
				return false
			for cause in row.causes + row.similar + row.conflicts:
				if not book.rows.has(cause):
					return false
		for packet in book.packets.values():
			if not packet.versions.keys().all(func(id): return book.rows.has(id)):
				return false
		for receipt in book.receipts:
			if not book.packets.has(receipt.package):
				return false
		for job in book.jobs.values():
			if job.status == "active" and (job.due < current.at or alarm.is_empty() or channel.result(alarm).due > job.due):
				return false
		for job in book.processing.values():
			if not book.packets.has(job.package):
				return false
			if job.status == "claimed":
				job.status = "queued"
				job.at = current.at
				job.reissued = true
	people = saved.people.duplicate(true)
	return true

func seal(battle: String) -> String:
	var survivors := []
	for book in people.values():
		if book.active:
			survivors.append(book.person)
	var result: Dictionary = files.seal(battle,survivors)
	if result.has("error"):
		return result.error
	tickets = result.tickets
	return ""

func history() -> Dictionary:
	if phase not in ["finished","history"]:
		return {"status":"forbidden"}
	return {"status":"ok","format":FORMAT,"people":people.duplicate(true),
		"delivery":journal.history.duplicate(true),"continuity":tickets.duplicate(true)}

func close() -> void:
	phase = "closed"
	if ports != null:
		ports.close()
	if reading.physical != null:
		reading.physical.close()
	sources.ports.clear()
	sources.bind_personal = Callable()
	sources.bind_messages = Callable()
	people.clear()
