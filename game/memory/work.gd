extends RefCounted
## Links a bounded body of evidence to work. A subscription cannot change
## the task, issue an order, or trigger a decision itself.
const Materials = preload("materials.gd")
const Experience = preload("experience.gd")
const Vault = preload("../runtime/vault.gd")
const Journal = preload("../runtime/delivery.gd")

static func address(s: Dictionary, use: String) -> String:
	if use == "changes":
		return JSON.stringify([s.actor,Materials.key(s),use])
	return Journal.address(s.actor,s.term,s.role,use)

static func close(book: Dictionary, owner: String, now: int) -> void:
	for packet in book.packets.values():
		if packet.owner == owner:
			packet.closed = true
	for job in book.processing.values():
		if job.owner == owner and job.status in ["queued","claimed"]:
			job.status = "cancelled"
	for ref in book.focus.keys():
		if book.focus[ref].owner == owner:
			book.focus.erase(ref)
			Experience.change(book,[ref],"released",now)

static func attach(book: Dictionary, s: Dictionary, args: Dictionary, now: int) -> Dictionary:
	var owner := Materials.key(s)
	var last: Dictionary = book.work.get(owner,{})
	if s.work == "" or last.get("phase") == "ended":
		return {"status":"inactive"}
	var incoming = args.get("incoming",last.get("incoming",false))
	if not incoming is bool or (incoming and s.role not in ["C1","C3"]): return {"status":"forbidden"}
	var start: int = last.get("start",book.revision) if incoming and last.get("incoming",false) else book.revision
	var phase: String = args.get("phase","active")
	var ids: Array = args.get("refs",last.get("refs",[]))
	var revision: int = args.get("seen",last.get("seen",book.revision))
	if not phase in ["active","paused"] or revision > book.revision or revision < last.get("seen",0):
		return {"status":"invalid_range"}
	for id in ids:
		if not book.rows.has(id):
			return {"status":"unavailable"}
	if not last.is_empty() and (ids != last.refs or phase != last.phase or args.get("question",last.question) != last.question):
		close(book,owner,now)
	book.work[owner] = {"owner":owner,"incoming":incoming,"start":start,
		"received":last.get("received",{}) if last.get("incoming",false)==incoming else {},
		"role":s.role,"generation":s.generation,"work":s.work,"phase":phase,"refs":ids.duplicate(),"term":s.term,
		"question":args.get("question",last.get("question","")),"seen":revision,"at":now,
		"address":address(s,"changes"),"until":mini(s.until,args.get("until",s.until))}
	return {"status":"accepted","version":book.revision,"phase":phase}

static func visible(book: Dictionary, work: Dictionary, id: String, withdrawn: bool, now: int, profile: Dictionary) -> bool:
	if not book.active or work.get("phase","ended")=="ended" or work.term!=book.term or now>=work.until: return false
	var row: Dictionary = book.rows.get(id,{})
	if row.is_empty(): return false
	var fixed: bool = id in work.refs
	if not fixed and (not work.get("incoming",false) or row.get("created",0)<=work.start or row.term!=work.term or row.kind not in ["B1","B2","C2","notice","D1","feeling"]): return false
	if withdrawn: return row.restricted and (fixed or work.get("received",{}).has(id))
	return not row.restricted and not Experience.retrieve(book,id,now,0,profile).is_empty()

static func update(book: Dictionary, journal, now: int, schedule: Callable, profile: Dictionary) -> void:
	for work in book.work.values():
		if work.phase == "ended": continue
		if work.term != book.term or not book.active or work.until <= now:
			work.phase = "ended"
			close(book,work.owner,now)
			continue
		schedule.call(work.until)
		if work.phase != "active" or work.seen == book.revision: continue
		for index in range(work.seen,book.changes.size()):
			var change: Dictionary = book.changes[index]
			var withdrawn: bool = change.reason=="withdrawn"
			for id in change.ids:
				if not visible(book,work,id,withdrawn,now,profile): continue
				if id not in work.refs and not withdrawn:
					if change.reason!="formed" and not work.received.has(id): continue
					var first: Dictionary = book.rows[change.ids.front()]
					if first.kind not in ["B1","B2","C2","notice","D1","feeling"]: continue
					if first.id!=id and id not in first.conflicts and not work.received.has(id): continue
				journal.append(work.address,now,{"revision":change.revision,"at":change.at,
					"reason":change.reason,"refs":[id],"until":work.until},
					{"actor":book.actor,"owner":work.owner,"refs":[id],"withdrawn":withdrawn})
		work.seen = book.revision
	for job in book.processing.values():
		if job.status in ["queued","claimed"]:
			if job.until <= now or not book.active or job.term != book.term or changed(book,book.packets[job.package]):
				job.status = "expired"
			else:
				schedule.call(job.until)

static func receipt(book: Dictionary, s: Dictionary, packet: Dictionary, args: Dictionary, now: int) -> Dictionary:
	var refs: Array = args.get("refs",[])
	var outcome: String = args.get("outcome","used")
	if outcome not in ["used","discarded","input","consulted"] or refs.is_empty() or not refs.all(func(id): return packet.versions.has(id)):
		return {"status":"invalid_basis"}
	var receipt := {"id":Vault.identity(),"package":packet.view.package,"owner":Materials.key(s),
		"role":s.role,"claim":args.get("claim",""),"outcome":outcome,"at":now,"refs":refs.duplicate(),"generation":s.generation}
	if s.role=="A2":
		receipt.materials = packet.versions.duplicate(true)
		receipt.term = s.term
	book.receipts.append(receipt)
	return {"status":"accepted","receipt":receipt.id}

static func interpret(book: Dictionary, s: Dictionary, packet: Dictionary, args: Dictionary, now: int, catalog, journal) -> Dictionary:
	if not args.get("text") is String or args.text == "" or args.get("stance") not in ["accept","doubt","reject","hypothesis","clarify"]:
		return {"status":"invalid_interpretation"}
	var refs: Array = args.get("refs",[])
	var data := {"text":args.text,"confidence":args.get("confidence","unknown"),"stance":args.stance,
		"package":packet.view.package,"source":"personal","disputes":args.get("disputes",[])}
	if not data.disputes.all(func(id): return id in refs):
		return {"status":"invalid_basis"}
	if args.has("connection"):
		var edge: Dictionary = args.connection
		if not edge.get("from") in refs or not edge.get("to") in refs:
			return {"status":"invalid_basis"}
		data.features = [{"kind":"connection","value":{"from":edge.from,"to":edge.to,"conjecture":true}}]
	var receipt_data := receipt(book,s,packet,args,now)
	if receipt_data.status != "accepted":
		return receipt_data
	data.receipt = receipt_data.receipt
	var id := Experience.add(book,"interpretation",data,now,catalog,refs)
	if refs.all(func(ref): return book.rows[ref].term==s.term and not book.rows[ref].restricted and book.rows[ref].kind in ["B1","B2","C2"]):
		journal.append(Journal.address(s.actor,s.term,"D1","handled"),now,
			{"stance":data.stance,"understanding":id,"basis":refs.duplicate(),"at":now,"receipt":data.receipt})
	for ref in refs:
		var basis: Dictionary = book.rows[ref]
		var raw: Dictionary = basis.raw
		if args.get("meaning") not in ["support","pressure"] or basis.kind not in ["B1","B2","C2"]:
			continue
		var cause: String = basis.family
		if basis.kind == "B1" and (not raw.has("part") or raw.get("derived",false) or raw.get("kind") == "forward"):
			continue
		if book.understood.has(cause):
			continue
		book.understood[cause] = id
		journal.append(Journal.address(s.actor,s.term,"C5","understood"),now,
			{"id":id,"basis":ref,"link":raw.get("link",""),"meaning":args.meaning,"at":now,
			 "context":args.get("context",""),"relation":args.get("relation","")})
	return {"status":"accepted","id":id,"receipt":data.receipt,"version":book.revision}

static func changed(book: Dictionary, packet: Dictionary) -> bool:
	return packet.get("closed",false) or Materials.dependencies(book,packet).status!="current"
