extends RefCounted
## B3 owns the evidence index. A registered input is not a receipt.
const Id = preload("../runtime/vault.gd")
const Materials = preload("materials.gd")
const OPEN := ["queued","claimed"]

static func _stamp(view: Dictionary) -> String:
	# A legal empty packet contains no personal rows, including in v1.
	if view.items.is_empty() and view.text=="": return "empty"
	return JSON.stringify([view.items,view.text],"",true,true).sha256_text()

static func scope(book: Dictionary, packet: Dictionary, s: Dictionary, now: int) -> Dictionary:
	var basis := Materials.dependencies(book,packet)
	if basis.status!="current": return basis
	var view: Dictionary = packet.view
	var bound := {"status":"current","package":view.package,"version":view.version,"basis":basis.basis,
		"until":mini(view.until,s.until),"refs":packet.versions.keys(),"local":true,"external":false}
	if s.operation=="":
		bound.merge({"continuity":true,"text_result":basis.text_result,"retain":basis.retain,"stamp":_stamp(view)})
		return bound
	var job: Dictionary = book.processing.get(s.operation,{})
	if job.get("package")!=view.package or job.owner!=packet.owner or job.status not in OPEN or job.until<=now:
		return {"status":"inactive"}
	bound.until = mini(bound.until,job.until)
	bound.merge({"operation":s.operation,"order_allowed":true,"claim":job.get("claimed",""),"phase":job.status})
	return bound

# Checks the frozen packet, never returns the view or issues a capability.
static func matches_original(book: Dictionary, q: Dictionary, bound: Dictionary, until: int, at: int) -> bool:
	if book.is_empty() or q.get("role") not in ["C1","C3"] or book.actor!=q.get("actor"): return false
	var packet: Dictionary = book.packets.get(q.get("package"),{})
	if packet.is_empty(): return false
	for k in ["term","role","work","generation","purpose","post"]:
		if not q.has(k) or packet.get(k)!=q[k]: return false
	if packet.owner!=Materials.key(q): return false
	var view: Dictionary = packet.view
	if view.get("status")!="ok" or view.get("work")!=q.work or view.package!=q.package or view.version!=q.version: return false
	if not q.get("entered") is int or not view.get("at") is int or view.at<0 or view.at>q.entered or q.entered>at: return false
	if view.until<=at or until<=at: return false
	if not view.complete or not view.more.is_empty() or view.items.size()!=packet.versions.size(): return false
	if bound.get("refs")!=packet.versions.keys() or bound.get("stamp")!=_stamp(view): return false
	for i in view.items.size():
		var item: Dictionary = view.items[i]
		if item.id!=bound.refs[i] or item.revision!=packet.versions.get(item.id): return false
	var basis := Materials.dependencies(book,packet,true)
	if basis.status!="current" or basis.basis!=bound.get("basis"): return false
	if not basis.changed and (bound.get("retain")!=basis.retain or bound.get("text_result")!=basis.text_result): return false
	return bound.get("package")==view.package and bound.get("version")==view.version and bound.get("until")==mini(view.until,until)

static func register(packet: Dictionary, s: Dictionary, args: Dictionary, bound: Dictionary) -> Dictionary:
	var attempt = args.get("attempt","")
	if not attempt is String or attempt=="" or bound.get("status")!="current": return {"status":"invalid_basis"}
	if s.operation!="" and (bound.phase!="claimed" or bound.claim!=args.get("claim")): return {"status":"unclaimed"}
	var index: Dictionary = packet.get_or_add("inputs",{})
	var claim: String = bound.get("claim","")
	var basis := {"attempt":attempt,"operation":s.operation,"claim":claim,"version":bound.version,
		"actor":s.actor,"owner":packet.owner,"package":s.package,"generation":s.generation,"run":s.run,
		"basis":bound.basis,"refs":bound.refs}
	if index.has(attempt):
		if index[attempt].basis!=basis: return {"status":"conflict"}
	else:
		index[attempt] = {"basis":basis,"segments":{},"covered":[],"receipt":"","proof":Id.identity()}
	return {"status":"registered","proof":index[attempt].proof}

static func evidence(book: Dictionary, packet: Dictionary, data: Dictionary, now: int) -> Dictionary:
	var row: Dictionary = packet.get("inputs",{}).get(data.get("attempt"),{})
	if row.is_empty() or row.proof!=data.get("proof") or row.basis.claim!=data.get("claim","") or row.basis.version!=data.get("version"):
		return {"status":"unapproved"}
	var part = data.get("segment")
	var refs = data.get("refs")
	if not part is int or part<0 or not refs is Array or not data.get("offset") is int or not data.get("count") is int:
		return {"status":"invalid_range"}
	if data.offset<0 or data.count<0 or data.get("state") not in ["proved","unknown","not_consumed","not_sent"]: return {"status":"invalid_range"}
	if not refs.is_empty() and (data.state!="proved" or data.count<=0): return {"status":"invalid_basis"}
	if not refs.all(func(ref): return ref in row.basis.refs): return {"status":"invalid_basis"}
	var piece := {"offset":data.offset,"count":data.count,"state":data.state,"refs":refs.duplicate()}
	if row.segments.has(part):
		if row.segments[part]!=piece: return {"status":"conflict"}
	else:
		row.segments[part] = piece
		for ref in refs:
			if ref not in row.covered: row.covered.append(ref)
	if row.receipt=="" and not row.covered.is_empty() and row.covered.size()==row.basis.refs.size():
		row.receipt = Id.identity()
		book.receipts.append({"id":row.receipt,"package":packet.view.package,"owner":packet.owner,"role":"X3",
			"claim":row.basis.claim,"outcome":"input","at":now,"refs":row.covered.duplicate(),
			"attempt":data.attempt,"generation":packet.generation})
	return {"status":"registered","receipt":row.receipt}

static func belongs(job: Dictionary, basis: Dictionary) -> bool:
	if job.get("id")!=basis.operation or job.get("package")!=basis.package or job.get("owner")!=basis.owner or job.get("generation")!=basis.generation: return false
	if basis.claim=="": return false
	return (basis.claim==job.get("claimed") and basis.run==job.get("run")) or job.get("prior",[]).has({"claim":basis.claim,"run":basis.run})

static func used(book: Dictionary, packet: Dictionary, s: Dictionary, args: Dictionary) -> Dictionary:
	var row: Dictionary = packet.get("inputs",{}).get(args.get("attempt"),{})
	if row.is_empty() or row.receipt=="" or row.basis.operation!=s.operation or args.get("refs")!=row.basis.refs:
		return {"status":"invalid_basis"}
	if s.operation!="":
		var job: Dictionary = book.processing.get(s.operation,{})
		if job.get("status")!="claimed" or job.run!=s.run or args.get("claim")!=job.claimed or not belongs(job,row.basis): return {"status":"obsolete"}
	elif row.basis.claim!="" or args.get("claim","")!="": return {"status":"invalid_basis"}
	return {"status":"accepted","receipt":row.receipt}

static func request(book: Dictionary, s: Dictionary, op: String, args: Dictionary, packet: Dictionary, now: int, available: bool) -> Dictionary:
	var view: Dictionary = packet.view
	if s.role!="X3" and op=="organize" and not args.has("operation"):
		if not available or "organize" not in s.permissions or packet.versions.is_empty() or not view.complete:
			return {"status":"original","material":view}
		var until := mini(view.until,mini(s.until,args.get("until",view.until)))
		if until<=now: return {"status":"expired"}
		var id := Id.identity()
		book.processing[id] = {"id":id,"status":"queued","package":view.package,"until":until,"at":now,
			"owner":packet.owner,"term":s.term,"generation":s.generation}
		return {"status":"queued","operation":id,"until":until}
	var key: String = args.get("operation","")
	var job: Dictionary = book.processing.get(key,{})
	if key=="" or job.get("package")!=view.package or job.generation!=s.generation or job.owner!=packet.owner:
		return {"status":"unavailable"}
	if s.role=="X3" and key!=s.operation: return {"status":"forbidden"}
	if job.status in OPEN and now>=job.until: job.status = "expired"
	if job.status not in OPEN:
		if s.role!="X3" and op=="organize" and job.status in ["original","adopted"]:
			return {"status":job.status,"material":job.get("material",view),"reason":job.get("reason","")}
		return {"status":job.status}
	if op=="cancel" or op=="finish_processing":
		if s.role=="X3" and job.get("claimed","")!=args.get("claim",""): return {"status":"obsolete"}
		job.status = "cancelled" if op=="cancel" else "original"
		job.reason = "withdrawn" if op=="cancel" else "not_accepted"
		return {"status":job.status}
	if s.role!="X3": return {"status":job.status}
	if op=="organize" and job.status=="queued":
		if args.get("external",false): return {"status":"forbidden"}
		job.status = "claimed"
		job.claimed = Id.identity()
		job.run = s.run
		return {"status":"claimed","claim":job.claimed,"operation":key,"until":job.until,"at":job.at}
	if job.status!="claimed" or job.claimed!=args.get("claim"): return {"status":"unavailable"}
	if op=="claim_state":
		if job.get("run","")!=s.run:
			if args.get("prior_run")!=job.get("run") or args.get("at")!=job.at: return {"status":"obsolete"}
			job.get_or_add("prior",[]).append({"claim":job.claimed,"run":job.run})
			job.run = s.run
			job.claimed = Id.identity()
		return {"status":"claimed","claim":job.claimed,"until":job.until}
	if op!="result" or job.get("run")!=s.run: return {"status":"obsolete"}
	var row: Dictionary = packet.get("inputs",{}).get(args.get("attempt"),{})
	var order = args.get("order",[])
	var result := ordered(view,order)
	if row.is_empty() or row.receipt=="" or row.receipt!=args.get("receipt") or not belongs(job,row.basis) or result.is_empty():
		job.status = "original"
		job.reason = "invalid_order_or_receipt"
		return {"status":"original"}
	job.status = "adopted"
	job.material = result
	job.receipt = args.receipt
	return {"status":"adopted"}

static func ordered(view: Dictionary, order) -> Dictionary:
	if not order is Array or order.is_empty() or order.size()!=view.items.size() or not view.items.all(func(item): return item.id in order): return {}
	var by_id := {}
	for item in view.items: by_id[item.id] = item
	var result := view.duplicate(true)
	result.items = order.map(func(ref): return by_id[ref])
	result.text = "\n".join(PackedStringArray(result.items.map(func(item): return Materials.describe(item))))
	return result
