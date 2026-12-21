extends RefCounted
## Links a bounded body of evidence to work. A subscription cannot change
## the task, issue an order, or trigger a decision itself.
const Materials = preload("materials.gd")
const Experience = preload("experience.gd")
const Vault = preload("../runtime/vault.gd")
const Journal = preload("../communication/journal.gd")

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
	book.work[owner] = {"owner":owner,"phase":phase,"refs":ids.duplicate(),"term":s.term,
		"question":args.get("question",last.get("question","")),"seen":revision,"at":now,
		"address":address(s,"changes"),"until":mini(s.until,args.get("until",s.until))}
	return {"status":"accepted","version":book.revision,"phase":phase}

static func update(book: Dictionary, journal, now: int, schedule: Callable) -> void:
	for work in book.work.values():
		if work.phase == "ended":
			continue
		if work.term != book.term or not book.active or work.until <= now:
			work.phase = "ended"
			close(book,work.owner,now)
			continue
		schedule.call(work.until)
		if work.phase != "active" or work.seen == book.revision:
			continue
		for index in range(work.seen,book.changes.size()):
			var change: Dictionary = book.changes[index]
			var refs: Array = change.ids.filter(func(id): return id in work.refs)
			if not refs.is_empty():
				journal.append(work.address,now,{"revision":change.revision,"at":change.at,
					"reason":change.reason,"refs":refs},{"actor":book.actor,"owner":work.owner,"refs":refs})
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
	for ref in refs:
		var basis: Dictionary = book.rows[ref]
		var raw: Dictionary = basis.raw
		if basis.kind == "B1" and raw.has("order") and basis.term == s.term and not basis.restricted:
			var handled := {"order":raw.order,"version":raw.version,"part":raw.part,"gaps":raw.gaps,
				"stance":data.stance,"understanding":id,"basis":ref,"at":now}
			journal.append(Journal.address(s.actor,s.term,"D1","handled"),now,handled)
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

static func processing(book: Dictionary, s: Dictionary, op: String, args: Dictionary, packet: Dictionary, now: int, available: bool) -> Dictionary:
	var view: Dictionary = packet.view
	if s.role != "X3" and op == "organize" and not args.has("operation"):
		if not available or not "organize" in s.permissions:
			return {"status":"original","material":view}
		var until := mini(view.until,args.get("until",view.until))
		if until <= now:
			return {"status":"expired"}
		var request := {"id":Vault.identity(),"status":"queued","package":view.package,"until":until,"at":now,
			"owner":packet.owner,"term":s.term,"generation":s.generation,"external":"external" in s.permissions}
		book.processing[request.id] = request
		return {"status":"queued","operation":request.id,"until":until}
	var operation: String = args.get("operation","")
	if s.role == "X3" and op == "organize" and operation == "":
		for waiting in book.processing.values():
			if waiting.status == "queued" and waiting.package == view.package:
				operation = waiting.id
				break
	var job: Dictionary = book.processing.get(operation,{})
	if job.get("package") != view.package or job.generation != s.generation or job.until <= now:
		return {"status":"unavailable"}
	if op == "cancel":
		job.status = "cancelled"
	if s.role != "X3" or job.status in ["expired","cancelled","adopted","original"]:
		return {"status":job.status,"material":job.get("material",view)}
	if op == "organize" and job.status == "queued":
		if args.get("external",false) and (not job.external or "external" not in s.permissions):
			return {"status":"forbidden"}
		job.status = "claimed"
		job.claimed = Vault.identity()
		return {"status":"claimed","claim":job.claimed,"operation":job.id,"until":job.until,"material":view}
	if op != "result" or job.status != "claimed" or args.get("claim") != job.claimed:
		return {"status":"unavailable"}
	var input := false
	for r in book.receipts:
		if r.id == args.get("receipt") and r.owner == Materials.key(s) and r.package == view.package and r.outcome == "input" and r.claim == job.claimed and r.at >= job.at:
			input = packet.versions.keys().all(func(ref): return ref in r.refs)
	var order: Array = args.get("order",[])
	# Extractive results can reorder evidence, never manufacture a qualifier.
	if not input or order.size() != packet.versions.size() or not packet.versions.keys().all(func(ref): return ref in order):
		job.status = "original"
		return {"status":"original"}
	var by_id := {}
	for item in view.items:
		by_id[item.id] = item
	var result := view.duplicate(true)
	result.items = order.map(func(ref): return by_id[ref])
	result.text = "\n".join(PackedStringArray(result.items.map(func(item): return Materials.describe(item))))
	job.status = "adopted"
	job.material = result
	job.receipt = args.receipt
	return {"status":"adopted"}

static func changed(book: Dictionary, packet: Dictionary) -> bool:
	return packet.get("closed",false) or packet.versions.keys().any(func(id): return book.rows[id].revision != packet.versions[id])
