extends RefCounted
const Experience = preload("experience.gd")
const Materials = preload("materials.gd")
const Vault = preload("../runtime/vault.gd")

static func state(book: Dictionary, s: Dictionary, id: String, now: int) -> Dictionary:
	var job: Dictionary = book.jobs.get(id,book.reading.get(id,{}))
	if job.get("owner") != Materials.key(s):
		return {"status":"unavailable"}
	var remaining: int = job.get("remaining",0)
	if job.status == "active":
		remaining = maxi(0,job.due-now)
	var result := {"status":job.status,"operation":id,"at":job.at,"until":job.until,
		"results":job.results.duplicate(),"elapsed":job.get("elapsed",0),"remaining":remaining}
	for field in ["note","version","completed","reason","mode","spent"]:
		if job.has(field):
			result[field] = job[field]
	if job.status == "active":
		result.elapsed += now-job.started
	return result

static func _start(book: Dictionary, job: Dictionary, now: int) -> void:
	job.started = now
	job.due = now + job.remaining
	job.status = "active"
	if not job.paid:
		book.energy -= 1
		job.spent += 1
		job.paid = true

static func halt(job: Dictionary, status: String, now: int) -> void:
	if job.status == "active":
		job.elapsed += now-job.started
		job.remaining = maxi(0,job.due-now)
	job.status = status

static func start(book: Dictionary, s: Dictionary, op: String, args: Dictionary, now: int, p: Dictionary) -> Dictionary:
	var owner := Materials.key(s)
	var mode: String = "recall" if op == "recall" else args.get("mode","focus")
	var refs: Array = args.get("refs",[])
	if args.has("operation") and book.jobs.has(args.operation):
		refs = book.jobs[args.operation].refs
		mode = book.jobs[args.operation].mode
	var cue: String = args.get("cue","") if mode=="recall" and refs.is_empty() else ""
	if mode not in ["recall","focus","rehearse","organize"] or (refs.is_empty() and cue=="" and not args.has("operation")):
		return {"status":"invalid_range"}
	if op == "release":
		for id in refs:
			if book.focus.get(id,{}).get("owner") == owner:
				book.focus.erase(id)
				Experience.change(book,[id],"released",now)
		return {"status":"released"}
	if args.has("operation"):
		var prior: Dictionary = book.jobs.get(args.operation,{})
		if prior.get("owner") != owner or prior.status != "paused" or prior.until <= now or prior.mode != mode:
			return {"status":"unavailable"}
		_start(book,prior,now)
		return state(book,s,prior.id,now)
	var until := mini(args.get("until",s.until),s.until)
	var effort: int = args.get("effort",1)
	if until <= now or effort < 1 or effort > p.reserve:
		return {"status":"invalid_range"}
	var unique := {}
	for id in refs:
		if unique.has(id) or not book.rows.has(id) or not Experience.received(book.work.get(owner,{}),book.rows[id]) or (mode!="recall" and Experience.retrieve(book,id,now,0,p).is_empty()):
			return {"status":"unavailable"}
		unique[id] = true
	var slots: Dictionary = book.focus.duplicate()
	for ongoing in book.jobs.values():
		if ongoing.mode == "focus" and ongoing.status in ["active","paused","waiting"]:
			for id in ongoing.refs.slice(ongoing.index):
				slots[id] = ongoing
	if mode == "focus":
		for id in refs:
			if slots.has(id):
				return {"status":"occupied","ref":id}
		if slots.size()+refs.size() > p.slots:
			return {"status":"capacity","releasable":book.focus.keys().filter(func(k): return book.focus[k].owner == owner)}
	if book.energy <= 0:
		return {"status":"busy","next":book.recovered+p.recover}
	var job := {"id":Vault.identity(),"actor":book.actor,"owner":owner,"term":book.term,"at":now,"elapsed":0,
		"until":until,"refs":refs,"mode":mode,"index":0,"remaining":p[mode],"effort":effort,
		"paid":false,"spent":0,"step":0,"results":[],"status":"created"}
	if cue!="":
		job.refs = []
		job.cue = cue
	book.jobs[job.id] = job
	_start(book,job,now)
	return state(book,s,job.id,now)

static func _apply(book: Dictionary, job: Dictionary, at: int, catalog) -> void:
	var p: Dictionary = catalog.profiles[book.profile]
	var work: Dictionary = book.work.get(job.owner,{})
	# A cue spends the first recall interval even when nothing comes back.
	if job.refs.is_empty():
		for key in book.rows:
			if Experience.matches_cue(Experience.retrieve(book,key,at,job.effort,p,work),job.cue):
				job.refs.append(key)
		if job.refs.is_empty():
			job.results.append({"status":"unavailable","at":at})
			return
	var id: String = job.refs[job.index]
	var row: Dictionary = book.rows[id]
	var recall: bool = job.mode == "recall"
	var value := Experience.retrieve(book,id,at,job.effort if recall else 0,p,work)
	if value.is_empty():
		job.results.append({"ref":id,"status":"unavailable","at":at})
		return
	if recall:
		var causes := [id]
		for confusion in value.basis:
			causes.append(confusion.from)
		var data := {"family":row.family,"text":value.get("text",""),"confidence":"subjective",
			"source":value.get("source",""),"recollection":value,"at":at,"disputes":value.conflicts}
		for field in ["observed","received","read_at","sent_at"]: data[field] = value.get(field)
		var new_id := Experience.add(book,"recall",data,at,catalog,causes)
		book.rows[new_id].stale_at = row.stale_at
		book.rows[new_id].stale = row.stale or row.stale_at<=at
		book.rows[new_id].traces = value.traces.duplicate(true)
		job.results.append({"ref":id,"status":"recalled","id":new_id,"at":at})
	else:
		if job.mode == "focus":
			book.focus[id] = {"owner":job.owner,"until":job.until}
		if job.mode == "organize":
			book.attention[id] = {"owner":job.owner,"related":job.refs.duplicate(),"at":at}
		for facet in row.due:
			if row.due[facet] > at:
				row.due[facet] += p.boost*job.effort

		Experience.change(book,[id],job.mode,at)
		job.results.append({"ref":id,"status":"retained","at":at})

static func advance(book: Dictionary, now: int, catalog, schedule: Callable) -> void:
	var p: Dictionary = catalog.profiles[book.profile]
	for job in book.jobs.values():
		if job.status not in ["active","paused","waiting"]:
			continue
		if job.until <= now or job.term != book.term or not book.active:
			halt(job,"expired",now)
			continue
		schedule.call(job.until)
		if not book.awake or book.work.get(job.owner,{}).get("phase") in ["paused","ended"]:
			if book.work.get(job.owner,{}).get("phase") == "ended":
				halt(job,"cancelled",now)
				continue
			if job.status == "active":
				halt(job,"paused",now)
			continue
		if job.status == "active" and job.due <= now:
			halt(job,"waiting",now)
			job.step += 1
			if job.step == job.effort:
				_apply(book,job,now,catalog)
				job.step = 0
				job.index += 1
				if job.index >= job.refs.size():
					job.status = "finished"
					continue
			job.paid = false
			job.remaining = p[job.mode]
		if job.status == "waiting":
			if book.energy == 0:
				schedule.call(book.recovered+p.recover)
				continue
			_start(book,job,now)
		if job.status == "active":
			schedule.call(job.due)
