extends "schedule.gd"
const Experience = preload("experience.gd")
const Activities = preload("activities.gd")
const Materials = preload("materials.gd")
const Work = preload("work.gd")
const Journal = preload("../runtime/delivery.gd")
const Departure = preload("departure.gd")
const FORMAT := "personal-memory/2"
var ports
var attendance: Callable
var _memory_cut: Callable
var conscious: Callable
var feelings
var sources = preload("sources.gd").new()
var catalog = preload("../resources/memory_catalog.gd").new()
var files
var feedback
var close_message: Callable
var reading = preload("reading.gd").new()
var journal = Journal.new()
var people := {}
const Processing = preload("processing.gd")
var next_round: Callable
var _withdraw: Callable
var _watching := {}
var _prior_claims := {}

func bind_processor(withdraw: Callable) -> bool:
	if _withdraw.is_valid() or not withdraw.is_valid() or not ports.for_owner("X3").is_valid(): return false
	_withdraw = withdraw
	return true

func finish_processing(data: Dictionary) -> Dictionary:
	# Closing an exact historical claim never requires fresh read authority.
	if phase!="running": return {"status":"unavailable"}
	var book: Dictionary = people.get(data.get("actor"),{})
	var job: Dictionary = book.get("processing",{}).get(data.get("operation"),{})
	if job.is_empty() or not job.has("claimed") or job.claimed!=data.get("claim") or job.package!=data.get("package"):
		return {"status":"obsolete"}
	if job.get("run")!=point.call().run:
		if _prior_claims.get(job.id)!=job.claimed or data.get("prior_run")!=job.run: return {"status":"obsolete"}
		_prior_claims.erase(job.id)
	if job.status=="claimed":
		job.status = "original" if book.active and book.awake and book.term==job.term and time()<job.until and not Work.changed(book,book.packets[job.package]) else "expired"
		job.reason = data.get("reason","not_completed")
		_watching.erase(job.id)
		next_round.call(true)
	return {"status":job.status}

func input_evidence(data: Dictionary) -> Dictionary:
	if phase!="running": return {"status":"unavailable"}
	var book: Dictionary = people.get(data.get("actor"),{})
	var packet: Dictionary = book.get("packets",{}).get(data.get("package"),{})
	if packet.is_empty(): return {"status":"unapproved"}
	return Processing.evidence(book,packet,data,time())

func _revoke_closed() -> void:
	for key in _watching.keys():
		var job: Dictionary = _watching[key]
		if job.status in Processing.OPEN: continue
		_watching.erase(key)
		if _withdraw.is_valid() and job.status in ["cancelled","expired"]: _withdraw.call(key,job.status)

var bulletin = preload("briefing.gd").new()

func briefing(scope: Dictionary) -> Dictionary:
	var book: Dictionary = people.get(scope.get("actor",""),{})
	return bulletin.prepare(scope,book,time(),catalog.profiles.get(book.get("profile",""),{}))
var due := -1

func input_for(role: String) -> Callable:
	return ports.for_owner(role) if ports != null else Callable()

func configure(modules: Dictionary, issuers: Dictionary, access: Dictionary) -> String:
	reading.physical = access.reading
	if access.channel == null or not access.personal.is_valid() or not access.messages.is_valid():
		return "B3/missing_input"
	files = access.files
	reading.custody = files
	bulletin.patches = access.patches
	feedback = access.authority
	point = access.point
	_memory_cut = access.memory_cut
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
	reading.physical.bind_permits.call(_lawful)
	reading.file_available = files.available
	ports = preload("permissions.gd").new(self,point.call().run,issuers)
	issue = check_pending()
	return _attend(time(),access.restoring) if issue=="" else issue

func check_pending() -> String:
	var adopted := people.values().map(func(book): return book.person)
	var selected: Dictionary = files.pending.call(adopted)
	if selected.has("error"): return "C2/"+selected.error
	for id in selected.profiles:
		if not catalog.profiles.has(selected.profiles[id]): return "C2/G6/missing_memory_profile/"+id
	var pending: Dictionary = selected.records
	for book in people.values():
		if selected.profiles.get(book.person)!=book.profile: return "C2/inconsistent_memory_profile"
		if pending.has(book.person): return "C2/already_adopted"
	for id in pending:
		if not Experience.can_continue(pending[id],catalog): return "B3/invalid_personal_history"
	return ""

func grant(actor: String) -> Dictionary:
	var book: Dictionary = people.get(actor,{})
	if not book.get("active",false):
		return {}
	var current: Dictionary = files.grant.call(actor,time())
	return current if current.get("term") == book.term and current.person == book.person else {}

func _lawful(actor: String, permit: String, now: int) -> bool:
	var entry: Dictionary = people.get(actor,{}).get("permits",{}).get(permit,{})
	return entry.get("until",now) > now and people[actor].active

func _attend(now: int, restoring := false) -> String:
	var present: Array = attendance.call()
	var identities := {}
	for actor in people:
		var old: Dictionary = people[actor]
		if not old.active or actor in present: continue
		var basis: Dictionary = _memory_cut.call(point.call(),actor,old.person)
		match basis.get("state"):
			"departed":
				old.exit_receipt = basis.reference
				old.ended = basis.reference.at
			"dead": old.ended = now
			_: return "E2/missing_attendance_end/"+actor
		old.active = false
		old.awake = false
		Experience.refresh(old,catalog.profiles[old.profile],old.ended)
		_retire(old,old.ended)
	for actor in present:
		var g: Dictionary = files.grant.call(actor,now)
		if g.is_empty() or not catalog.profiles.has(g.profile) or identities.has(g.person):
			return "C2/G6/missing_or_ambiguous_memory_profile/"+actor
		identities[g.person] = true
		if not people.has(actor):
			var book := Experience.create(actor,g,catalog.profiles[g.profile],now)
			people[actor] = book
			# The transient shell supplies identity only. Restore adopts the original rows.
			if restoring: continue
			var previous: Dictionary = files.consume.call(g.person)
			if not previous.is_empty():
				Experience.resume_history(book,previous,catalog.profiles[g.profile],now)
			var issue: Dictionary = files.departure.call(actor,g.person)
			if not Departure.issue(book,issue,now,catalog): return "C2/missing_departure/"+actor
		var current: Dictionary = people[actor]
		if not current.active or current.person != g.person or current.profile != g.profile:
			return "C2/inconsistent_attendance"
		if current.term != g.term:
			_retire(current,now)
			current.term = g.term
		current.awake = conscious.call(actor)
		_deadline(g.until)
	return ""

# Technical read closures can arrive later. They must not reopen work
# or supply a second, later cut for the person's lived experience.
static func matches_end(book: Dictionary, basis: Dictionary, now: int) -> bool:
	if book.active:
		return basis.get("state")=="present" and not book.has("ended") and not book.has("exit_receipt")
	if book.awake or not book.get("ended") is int or book.ended<0 or book.ended>now: return false
	match basis.get("state"):
		"departed":
			if book.get("exit_receipt")!=basis.reference or book.ended!=basis.reference.at: return false
		"dead":
			if book.has("exit_receipt"): return false
		_: return false
	if not book.focus.is_empty() or not book.known.is_empty(): return false
	for row in book.rows.values():
		if row.at>book.ended: return false
	for job in book.jobs.values():
		if job.status in ["active","waiting","paused"]: return false
	for job in book.processing.values():
		if job.status in ["queued","claimed"]: return false
	for work in book.work.values():
		if work.phase!="ended": return false
	for packet in book.packets.values():
		if not packet.closed: return false
	for read in book.reading.values():
		if read.status=="reading": return false
	return true

func _retire(book: Dictionary, now: int) -> void:
	for ref in book.known.keys():
		Experience.revoke(book,ref,now)
	for row in book.reading.values():
		if row.status in ["reading","stopping"]: row.status = "stopping"
	_close_prior(book,now)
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

var incoming_wake := {}
var live_work := {}
var notified := {}
var cue_changed: Callable
var cue_positions := {}

func _visible(guard: Dictionary) -> bool:
	var book: Dictionary = people.get(guard.actor,{})
	if book.is_empty(): return false
	var work: Dictionary = book.work.get(guard.owner,{})
	return guard.refs.all(func(ref): return Work.visible(book,work,ref,guard.get("withdrawn",false),time(),catalog.profiles[book.profile]))

func _notify() -> String:
	for book in people.values():
		if not book.active: continue
		if cue_positions.get(book.actor,-1)!=book.revision and cue_changed.is_valid():
			cue_positions[book.actor] = book.revision
			cue_changed.call(book.actor)
		for work in book.work.values():
			var role: String = work.get("role","")
			if work.phase!="active" or not incoming_wake.has(role): continue
			if not live_work.has([book.actor,work.owner]) or not live_work[[book.actor,work.owner]].call(): continue
			var stream: Dictionary = journal.streams.get(work.address,{})
			if stream.get("rows",[]).is_empty():
				notified.erase(work.address)
				continue
			var mark := [stream.cursor,stream.rows.front().id]
			if notified.get(work.address)==mark: continue
			if not incoming_wake[role].call(book.actor,work.term,work.work,work.generation): return "B3/unclaimed_change"
			notified[work.address] = mark
	return ""

func _basis(actor: String, term: int, row: Dictionary, now: int) -> bool:
	var book: Dictionary = people.get(actor,{})
	return book.get("active",false) and book.term==term and row.get("term")==term and not row.restricted and not row.stale and row.available<=now and now<row.stale_at and row.lost.is_empty()

# D1 can check an exact condition, never enumerate a person's observations.
func cue(actor: String, term: int, condition: Dictionary) -> Dictionary:
	var book: Dictionary = people.get(actor,{})
	if condition.has("listen"):
		cue_changed = condition.listen
		return {}
	if book.is_empty() or term!=book.term: return {}
	if condition.is_empty(): return {"position":book.revision}
	var type: String = condition.get("kind","")
	var now := time()
	for id in book.rows:
		var row: Dictionary = book.rows[id]
		if row.at<condition.get("since",-1) or row.get("created",0)<=condition.get("after",-1) or not _basis(actor,term,row,now): continue
		if condition.has("ref") and condition.ref!=id: continue
		var evidence: Dictionary = row.get(type,{})
		if type=="message" and row.kind=="B1" and row.raw.has("part"):
			evidence = row.raw.duplicate()
			evidence.actor = row.raw.get("author","")
			if evidence.get("temporary",false) and evidence.get("derived",false): evidence.text = row.text
		if evidence.is_empty() or now>=evidence.get("until",row.stale_at): continue
		var match_fields: Dictionary = condition.get("equals",{})
		if match_fields.is_empty() or not match_fields.keys().all(func(key): return evidence.has(key) and evidence[key]==match_fields[key]): continue
		return {"ref":id,"revision":row.revision,"at":row.at,"until":mini(row.stale_at,evidence.get("until",row.stale_at))}
	return {}

func action_view(actor: String, term: int, trace: Dictionary, after: int) -> Array:
	var found := []
	var book: Dictionary = people.get(actor,{})
	if book.is_empty() or trace.is_empty(): return found
	for row in book.rows.values():
		var origin: Dictionary = row.get("action_trace",{})
		if book.term!=term or row.term!=term or origin.get("action")!=trace.get("action") or origin.get("version") not in trace.get("versions",[]): continue
		if row.revision<=after or not _basis(actor,term,row,time()): continue
		found.append({"ref":row.id,"version":origin.version,"revision":row.revision,"at":row.at,"until":row.stale_at,
			"features":row.raw.get("features",[]).duplicate(true),"resolution":row.raw.get("resolution","impression")})
	return found

func advance(cut: Dictionary, serial: int) -> String:
	if phase != "running":
		return ""
	due = -1
	var issue := _attend(cut.at)
	if issue != "":
		return issue
	for actor in people:
		var book: Dictionary = people[actor]
		_close_prior(book,cut.at)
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
	for item in reading.physical.take_results.call():
		var book: Dictionary = people.get(item.actor,{})
		if book.get("active",false) and book.term == item.term:
			reading.receive(book,item.operation,item.result,"E3",cut.at)
	for item in files.read_results.call():
		var book: Dictionary = people.get(item.actor,{})
		if book.get("active",false) and book.term == item.term:
			reading.receive(book,item.operation,item.result,"C2",cut.at)
	for item in feedback.collect.call():
		var book: Dictionary = people.get(item.actor,{})
		if book.get("active",false) and book.term == item.term:
			Experience.add(book,"D1",item,cut.at,catalog)
	for book in people.values():
		if not book.active:
			continue
		reading.refresh(book,cut.at,_deadline)
		_deadline(Experience.refresh(book,catalog.profiles[book.profile],cut.at))
		var revision: int = book.revision
		Activities.advance(book,cut.at,catalog,_deadline)
		if revision!=book.revision:
			_deadline(Experience.refresh(book,catalog.profiles[book.profile],cut.at))
		Work.update(book,journal,cut.at,_deadline,catalog.profiles[book.profile])
	_revoke_closed()
	journal.prune(_visible)
	issue = _notify()
	if issue!="": return issue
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
		var page: Dictionary = journal.page(Work.address(s,op),args,token,now)
		if op=="changes" and page.status=="ok" and args.page=="take":
			for item in page.items:
				for ref in item.data.refs:
					var row: Dictionary = book.rows[ref]
					if not Experience.received(link,row) and not row.conflicts.is_empty():
						for prior in book.packets.values():
							if prior.owner==owner and row.conflicts.any(func(other): return prior.versions.has(other)):
								prior.closed = true
					link.get_or_add("received",{})[ref] = item.data.revision
		return page
	if s.role in ["C1","C3"] and link.get("phase") == "ended":
		return {"status":"inactive"}
	if op == "progress":
		return Activities.state(book,s,args.get("operation",""),now)
	if op in ["material","expand","context"] and s.role in ["C1","C3"]:
		if op == "expand" and args.get("refs",[]).is_empty():
			return {"status":"invalid_range"}
		return Materials.build(book,s,args,catalog.profiles[book.profile],now)
	var packet: Dictionary = book.packets.get(args.get("package",s.package),{})
	if op in ["context","space","recheck","basis","interpret","used","organize","result","finish_processing","claim_state","material_scope","register_input"]:
		if op=="claim_state" and _prior_claims.get(s.operation)!=args.get("claim"): return {"status":"obsolete"}
		var status := Materials.check(book,s,packet,now)
		if op == "basis":
			return {"status":status.status,"through":book.revision} if status.status=="current" else {"status":status.status}
		if s.role == "X3" and op == "context" and args.get("external",false) and not "external" in s.permissions:
			return {"status":"forbidden"}
		if status.status != "current" or op == "recheck":
			return status
		if s.role=="X3" and op not in ["finish_processing","claim_state"]:
			var bound := Processing.scope(book,packet,s,now)
			if bound.status!="current" or op=="material_scope": return bound
			if op=="register_input": return Processing.register(packet,s,args,bound)
			if op=="used": return Processing.used(book,packet,s,args)
			if s.operation!="" and op=="context" and (bound.phase!="claimed" or args.get("claim")!=bound.claim): return {"status":"unclaimed"}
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
	var before: String = book.processing.get(args.get("operation",""),{}).get("status","")
	var reply := _act(book,s,op,args,packet,now)
	book.requests[unique] = {"run":s.run,"at":now,"args":args,"reply":reply}
	if op in ["organize","result","finish_processing","cancel","claim_state"] and book.processing.has(reply.get("operation",args.get("operation",""))):
		var job: Dictionary = book.processing[reply.get("operation",args.get("operation",""))]
		if job.status=="claimed":
			_watching[job.id] = job
			if op=="claim_state": _prior_claims.erase(job.id)
		_revoke_closed()
		if before=="" and job.status=="queued": wake(job.until)
		elif before in Processing.OPEN and job.status not in Processing.OPEN: next_round.call(true)
	elif op!="used":
		_revoke_closed()
		wake(now)
	return reply

func _act(book: Dictionary, s: Dictionary, op: String, args: Dictionary, packet: Dictionary, now: int) -> Dictionary:
	var owner := Materials.key(s)
	match op:
		"feedback":
			return feedback.disclose.call(s.actor,s.term,args,now)
		"publish":
			return {"status":"accepted" if files.publish.call(args.get("document",{}),now) else "rejected"}
		"withdraw":
			return {"status":"accepted" if files.withdraw.call(args.get("document",""),args.get("version",0),now) else "unavailable"}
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
		"organize","result","finish_processing","claim_state":
			return Processing.request(book,s,op,args,packet,now,_withdraw.is_valid())
		"cancel":
			var id: String = args.get("operation","")
			if book.processing.has(id):
				var job: Dictionary = book.processing[id]
				packet = book.packets[job.package]
				if Materials.check(book,s,packet,now).status == "current":
					return Processing.request(book,s,op,args,packet,now,_withdraw.is_valid())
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
		"bulletin":bulletin.edition.capture(),"schedule":super.capture(),"people":people,"sources":sources.capture(),"journal":journal.capture(),
		"self_feelings":feelings.capture()}.duplicate(true)

func restore(saved: Dictionary) -> bool:
	if saved == {"empty_history":true}:
		if not people.is_empty(): return false
		saved = capture()
	if not saved.get("self_feelings") is Dictionary:
		return false
	if saved.has("bulletin") and not bulletin.edition.restore(saved.bulletin): return false
	feelings.restore(saved.self_feelings)
	var current: Dictionary = point.call()
	if saved.get("format") != FORMAT or saved.get("revision") != catalog.revision or saved.get("point") != [current.seq,current.at]:
		return false
	for field in ["people","schedule","sources","journal"]:
		if not saved.get(field) is Dictionary:
			return false
	if not super.restore(saved.schedule) or not sources.restore(saved.sources) or not journal.restore(saved.journal,current.at):
		return false
	for actor in people:
		if not saved.people.has(actor) or saved.people[actor].get("person") != people[actor].person or saved.people[actor].get("profile") != people[actor].profile:
			return false
	for actor in saved.people:
		var book: Dictionary = saved.people[actor]
		if book.get("actor") != actor or book.get("active") != people.has(actor) or not catalog.profiles.has(book.get("profile")):
			return false
		# Only a first epoch can be reconstructed without an explicit generation.
		# The producing reader must independently match it at the common cut.
		for operation in book.get("reading",{}).values():
			if not operation.has("epoch"): operation.epoch = 1
		var shape := Experience.create(actor,book,catalog.profiles[book.profile],current.at)
		for field in shape:
			if typeof(book.get(field)) != typeof(shape[field]):
				return false
		if book.active and files.grant.call(actor,current.at).get("term") != book.term:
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
		for work in book.work.values():
			if work.get("incoming",false) and (work.get("role") not in ["C1","C3"] or work.get("start",-1)<0 or work.start>book.revision): return false
			if work.seen>book.revision: return false
			for ref in work.get("received",{}):
				if not book.rows.has(ref) or work.received[ref]>book.revision: return false
		for packet in book.packets.values():
			if not packet.versions.keys().all(func(id): return book.rows.has(id)):
				return false
		for receipt in book.receipts:
			if receipt.get("role")=="A2":
				var operation: Dictionary = book.reading.get(receipt.package,{})
				if receipt.refs.is_empty() or not receipt.has("materials"): return false
				for ref in receipt.refs:
					var source: Dictionary = book.rows.get(ref,{})
					if source.get("term")!=receipt.term or source.at>receipt.at: return false
					var raw: Dictionary = source.raw
					if receipt.package=="speech":
						if source.kind!="B2" or receipt.materials.get(ref)!=[raw.get("source_event"),raw.get("available")]: return false
					elif operation.get("owner")!=receipt.owner or not book.reading.values().any(func(op):return op.owner==receipt.owner and ref in op.results) or receipt.materials.get(ref)!=[raw.get("reference"),raw.get("version"),raw.get("part"),raw.get("read_at")]: return false
				continue
			if not book.packets.has(receipt.package):
				return false
		for job in book.jobs.values():
			if job.status == "active" and (job.due < current.at or alarm.is_empty() or channel.result(alarm).due > job.due):
				return false
		for job in book.processing.values():
			if not book.packets.has(job.package):
				return false
			if job.status == "claimed" and (not job.get("claimed") is String or not job.get("run") is String):
				return false
			if job.status=="claimed": _prior_claims[job.id] = job.claimed
	people = saved.people.duplicate(true)
	return true

func departure_origins(books: Dictionary) -> bool:
	for actor in books:
		var book: Dictionary = books[actor]
		if book.actor!=actor or not Departure.consistent(book,files.departure.call(actor,book.person)):
			return false
	return true

func history() -> Dictionary:
	if phase not in ["finished","history"]:
		return {"status":"forbidden"}
	var public_people := {}
	for actor in people:
		var book: Dictionary = people[actor].duplicate()
		book.erase("changes")
		book.erase("exit_receipt")
		book.rows = book.rows.duplicate()
		# Personal continuity is not a second archive of an earlier battle.
		# Keep this battle's actual recollections, packets and receipts.
		for id in book.rows.keys():
			if book.rows[id].kind=="prior": book.rows.erase(id)
		book = book.duplicate(true)
		public_people[actor] = book
		for token in book.subjects.keys():
			book.subjects[token] = book.subjects[token].filter(func(id): return book.rows.has(id))
			if book.subjects[token].is_empty(): book.subjects.erase(token)
		for key in book.requests.keys():
			if preload("checkpoint.gd").from_processor(key): book.requests.erase(key)
		for job in book.processing.values():
			for field in ["claimed","prior","run","receipt"]: job.erase(field)
		for packet in book.packets.values(): packet.erase("inputs")
		book.receipts = book.receipts.filter(func(record): return record.get("role")!="X3")
	return {"status":"ok","format":FORMAT,"people":public_people,
		"delivery":journal.history.duplicate(true)}

func close() -> void:
	_withdraw = Callable()
	_watching.clear()
	_prior_claims.clear()
	live_work.clear()
	incoming_wake.clear()
	phase = "closed"
	if ports != null:
		ports.close()
	sources.ports.clear()
	sources.bind_personal = Callable()
	sources.bind_messages = Callable()
	people.clear()

func _close_prior(book: Dictionary, now: int) -> void:
	for row in book.reading.values():
		if row.status!="stopping": continue
		var finish: Callable = reading.physical.read_close
		if row.provider=="B1": finish = close_message
		if row.provider=="C2": finish = files.close_read
		if finish.call(book.actor,row.term,row.id,row.get("epoch",1)) in ["stopped","closed"]:
			row.status = "stopped"
			row.elapsed = now-row.at
