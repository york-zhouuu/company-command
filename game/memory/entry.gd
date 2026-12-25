extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"B3","opening_guard":true,"version":3,"upgrade":{"prior":2,"call":retained_fragments,"earlier":{"prior":1,"call":preload("checkpoint.gd").prior}},"after":["E3","C5"],
		"needs":["D1.emergency_letter","B1.speech_group","B1.action_proof","B2.action_proof","E3.action_proof","E2.point","E2.memory_cut","B2.personal","B2.attendance","B2.profile","B2.conscious","B2.patch",{"name":"B1.message","version":2},"B1.read_close","C5.feeling","C2.files","D1.personal",{"name":"E3.reading","version":2}],
		"schema":schema,"history":service.history,"authorize":authorize,"proof_for":["B2.personal","B1.message"],"check":["B2",{"source":"E3","version":1,"use":"reading","fields":["reading"]},{"source":"B1","version":2,"use":"personal","fields":["streams","terms"],"request":_portion_request}],
		"projections":{"briefing":{"to":["B4"],"version":1,"fields":["briefing"]},
			"processing":{"to":["X3"],"version":1,"fields":["processing"]}},
		"import_prior":import_prior,
		"give":{"decision_basis":[["X3"],decision_basis],"desk":[["B4"],desk],"material_groups":[["D1"],material_groups],"accept_handling":[["D1"],accept_handling],"emergency":[["B4"],emergency],"vacancy":[["D1"],vacancy],"order_evidence":[["D1"],order_evidence],"action_proof":[["D1","E3","B1"],action_proof,1,true],"finish_processing":[["X3"],service.finish_processing],"processing_events":[["X3"],service.bind_processor],"input_evidence":[["X3"],service.input_evidence],
			"interaction_basis":[["D1"],interaction_basis],"route_basis":[["D1"],route_basis],"action_cue":[["D1"],service.cue],"action_view":[["E3"],service.action_view],
			"on_change":[["C1","C3"],on_change,1,true],"briefing":[["B4"],service.briefing],
			"continuity":[["C2"],continuity,2],
			"memory":[["C1","C3","C4","X3","D1","D2","C5","C2"],service.input_for,1,true]}}

var service = preload("service.gd").new()
var _state := {}

func authorize(proof_data: Dictionary) -> Dictionary:
	var actor: String = proof_data.get("observer","")
	if take("B2.profile",[actor]).is_empty(): return {}
	return {"observer":actor,"term":proof_data.term,"run":run}

func mount(content: Dictionary) -> String:
	parts.B3 = service
	service.next_round = queue.request_round
	service.close_message = ports["B1.read_close"]
	var error: String = service.configure(content.get("modules",{}),approvals,{
		"point":ports["E2.point"],"memory_cut":ports["E2.memory_cut"],"channel":queue.bind("B3",service),"patches":ports["B2.patch"],
		"attendance":ports["B2.attendance"],"conscious":ports["B2.conscious"],"feelings":take("C5.feeling"),
		"restoring":restoring,"files":take("C2.files"),"authority":take("D1.personal"),"reading":take("E3.reading"),
		"personal":ports["B2.personal"],"messages":take("B1.message")})
	if error != "": return error
	queue.after_settlement(service.advance,"memory")
	return ""

func phase(next: String) -> void:
	super.phase(next)
	service.phase = next

func ready() -> String:
	return service.check_pending() if restoring else ""

func continuity(cut: Dictionary, actor: String, person: String, departure: Dictionary) -> Dictionary:
	if stage!="settling" or campaign_use!="campaign" or cut!=take("E2.point"): return {"error":"foreign_memory_cut"}
	var book: Dictionary = service.people.get(actor,{})
	if book.get("person")!=person: return {"error":"missing_personal_memory"}
	var basis: Dictionary = take("E2.memory_cut",[cut,actor,person])
	if not service.matches_end(book,basis,cut.at) or basis.state=="dead" or departure!=basis.get("reference",{}):
		return {"error":"wrong_memory_departure"}
	return preload("experience.gd").carry(book,service.catalog,book.get("ended",cut.at))

func proof(saved: Dictionary) -> Dictionary:
	_state = saved.B3
	if not service.departure_origins(_state.people): return {"error":"invalid_departure_origin"}
	var extra := preload("checkpoint.gd").processing(_state)
	if extra.has("error"): return extra
	return {"processing":extra,"briefing":Edition.receipt(_state.bulletin)}

func decision_basis(point: Dictionary, q: Dictionary, bound: Dictionary, until: int) -> bool:
	if not at_evidence(point): return false
	var book: Dictionary = _evidence_own.B3.get("people",{}).get(q.get("actor"),{})
	return preload("processing.gd").matches_original(book,q,bound,until,point.at)

func _portion_request() -> Dictionary:
	var portions := {}
	if startup_mode!="history":
		for book in _state.people.values():
			for row in book.rows.values():
				if row.kind!="B1" or not row.raw.has("part"): continue
				var link := {"actor":book.actor,"term":row.term}
				for field in ["reference","version","part","read_at","attachment_version","operation","retain"]:
					link[field] = row.raw.get(field)
				var id = row.raw.get("source_event")
				if not id is String or id=="" or portions.has(id): return {}
				portions[id] = link
	return {"point":_evidence_cut,"portions":portions}

func _terms_match(terms: Dictionary, now: int) -> bool:
	if startup_mode=="history": return true
	for book in _state.people.values():
		for row in book.rows.values():
			if row.kind!="B1" or not row.raw.has("part"): continue
			var until = terms.get(row.raw.get("source_event"))
			if not until is int or until!=row.raw.get("part_until",until): return false
			if not row.restricted and until<=book.get("ended",now): return false
			if not row.raw.has("part_until"):
				if not restoring: return false
				service.people[book.actor].rows[row.id].raw.part_until = until
	return true

func reconcile(inputs: Dictionary, cut: Dictionary) -> String:
	for book in _state.people.values():
		var basis: Dictionary = take("E2.memory_cut",[cut,book.actor,book.person])
		if not service.matches_end(book,basis,cut.at): return "inconsistent_memory_end/"+book.actor
	var ok: bool = _terms_match(inputs.B1.terms,cut.at) and _action_boundary(cut) and preload("checkpoint.gd").consistent(_state,inputs,cut,service.channel.pending_work())
	_state = {}
	return "" if ok else "inconsistent_history"

func schema() -> Dictionary:
	return S.grant({"version":1},{"read":[]})

func import_prior(saved: Dictionary, versions: Dictionary, _store) -> Dictionary:
	if not saved.versions.has("B3"):
		for key in ["C2.files","D1.feedback","E3.reading"]: saved.empty_evidence[key] = "B3"
		return preload("checkpoint.gd").upgrade(saved,versions.B3)
	var prior: Dictionary = saved.owners.get("B3",{})
	var transfer := {"files":"C2.files","physical":"E3.reading","feedback":"D1.feedback"}
	for name in transfer:
		if not prior.get(name) is Dictionary or saved.owners.has(transfer[name]): return {}
		saved.owners[transfer[name]] = prior[name]
		prior.erase(name)
	return saved

func collect() -> void:
	service.collect()

func on_change(wake: Callable, caller: String) -> bool:
	if not wake.is_valid() or service.incoming_wake.has(caller): return false
	service.incoming_wake[caller] = wake
	return true

func opening_empty(key: String, data: Dictionary) -> bool:
	return (key=="B3" and data=={"empty_history":true}) or super.opening_empty(key,data)

# D1 can only inspect spatial impressions from the named decision packet.
# The live path honours revocation. Evidence keeps the original, not a
# new recollection made with the person's current state of mind.
func route_basis(request: Dictionary, at: int, original: Dictionary) -> Dictionary:
	var packet := _decision_packet(request,at,original)
	return {} if packet.is_empty() else preload("materials.gd").space(packet.view)

func interaction_basis(request: Dictionary, at: int, original: Dictionary) -> Dictionary:
	var use = request.get("use","target")
	var basis = preload("interaction_evidence.gd")
	if use=="later":
		if original.is_empty():
			if not running() or at!=take("E2.point").at: return {}
		elif not at_evidence(original) or at>original.at: return {}
		var people: Dictionary = service.people if original.is_empty() else _evidence_own.B3.people
		return basis.later(people.get(request.get("actor"),{}),request,at,not original.is_empty())
	var packet := _decision_packet(request,at,original)
	if packet.is_empty(): return {}
	var home: Dictionary = service.people if original.is_empty() else _evidence_own.B3.people
	return basis.select(home[request.actor],packet,request,at)

func _decision_packet(request: Dictionary, at: int, original: Dictionary) -> Dictionary:
	var live := original.is_empty()
	if live:
		if not running() or at!=take("E2.point").at: return {}
	elif not at_evidence(original) or at>original.at: return {}
	var people: Dictionary = service.people if live else _evidence_own.B3.people
	var book: Dictionary = people.get(request.get("actor"),{})
	var packet: Dictionary = book.get("packets",{}).get(request.get("package"),{})
	if packet.is_empty() or request.get("role") not in ["C1","C3"]: return {}
	for key in ["term","role","work","generation","purpose","post"]:
		if not request.has(key) or packet.get(key)!=request[key]: return {}
	var view: Dictionary = packet.view
	if view.package!=request.package or view.version!=request.get("revision") or view.at>at or view.until<=at: return {}
	var materials = preload("materials.gd")
	if packet.owner!=materials.key(request): return {}
	if live and (not book.awake or materials.check(book,request,packet,at).status!="current"): return {}
	for item in view.items:
		if packet.versions.get(item.id)!=item.revision: return {}
	return packet

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if not at_evidence(point): return false
	var book: Dictionary = _evidence_own.B3.people.get(request.actor,{})
	if book.is_empty(): return false
	if caller=="B1":
		var read: Dictionary = book.reading.get(request.read,{})
		return read.get("provider")=="B1" and read.term==request.term and read.epoch==request.epoch
	if caller not in ["D1","E3"]: return false
	if caller=="D1" and request.has("material"):
		var source: Dictionary = request.material
		if source.actor!=request.actor or source.term!=request.term: return false
		var original := interaction_basis(source,request.at,point)
		if original.is_empty(): return false
		if source.get("use")!="later":
			if request.view.until<=request.at or request.view.until>mini(original.until,source.until): return false
			original.until = request.view.until
		return original==request.view
	if caller=="D1" and request.has("packets"):
		var packages := {}
		for src in request.sources:
			if src.actor!=request.actor or src.term!=request.term or request.at>=src.until: return false
			if _decision_packet(src,request.at,point).is_empty(): return false
			packages[src.package] = src
		for proof in request.packets:
			var source: Dictionary = packages.get(proof.package,{})
			if source.is_empty() or proof.observer!=source.actor or proof.term!=source.term or proof.until<=request.at: return false
			if proof.post!=source.post or proof.work!=source.work or proof.generation!=source.generation or proof.purpose!=source.purpose or proof.uses!=["basis"]: return false
			var packet: Dictionary = book.packets[proof.package]
			if proof.get("through",-1)<packet.view.version or proof.through>book.revision: return false
			for change in book.changes:
				if change.at<request.at and change.revision>proof.through: return false
				if change.at>request.at and change.revision<=proof.through: return false
			var materials = preload("materials.gd")
			var signed: Dictionary = materials.dependencies(book,packet,true)
			var at_use := packet.duplicate()
			at_use.view = packet.view.duplicate()
			at_use.view.version = proof.through
			var adopted: Dictionary = materials.dependencies(book,at_use,true)
			if signed.status!="current" or adopted.status!="current" or signed.basis!=adopted.basis: return false
			packages.erase(proof.package)
		return packages.is_empty()
	if request.has("start"): return request.start>=0 and request.start<=book.revision
	var row: Dictionary = book.rows.get(request.ref,{})
	if row.get("term")!=request.term or row.get("created",0)>request.revision or row.revision<request.revision: return false
	if request.has("action"):
		var trace: Dictionary = row.get("action_trace",{})
		if trace.get("action")!=request.action or trace.get("version")!=request.version: return false
	return true

func _action_boundary(point: Dictionary) -> bool:
	for actor in _state.people:
		var book: Dictionary = _state.people[actor]
		for read in book.reading.values():
			if read.provider not in ["E3","B1","C2"]: return false
			var query := {"id":read.id,"actor":actor,"term":read.term,"epoch":read.get("epoch",1),"source":read.provider}
			var owner: String = "B1" if read.provider=="B1" else "E3"
			if not take(owner+".action_proof",[point,query]): return false
		for row in book.rows.values():
			for field in ["action_trace","signal_cue","control_samples"]:
				if not row.has(field): continue
				var query := {"actor":actor,"id":row.raw.get("id",""),"field":field,"link":row[field]}
				if not take("B2.action_proof",[point,query]): return false
	return true

# Only materials actually read under this seat can become a player judgement.
func _recall(book: Dictionary, piece: Dictionary, now: int) -> Dictionary:
	return preload("experience.gd").retrieve(book,piece.id,now,0,service.catalog.profiles[book.profile])

func desk(scope: Dictionary, request: Dictionary) -> Dictionary:
	var denied := {"status":"unavailable"}
	var book: Dictionary = service.people.get(scope.actor,{})
	var now: int = take("E2.point").at
	if not running() or book.get("term")!=scope.term or not book.active or not book.awake or now>=scope.until: return denied
	var s := {"actor":scope.actor,"term":scope.term,"role":"A2","post":scope.post,"purpose":"desk","work":"briefing","generation":1,"until":scope.until}
	var op: String = request.get("op","")
	if op=="materials":
		var offers := []
		for ref in book.known:
			var known: Dictionary = book.known[ref]
			if known.term==scope.term and known.until>now and known.provider in ["B1","C2"]:
				offers.append({"reference":ref,"version":known.version,"kind":known.kind})
		var speech := []
		for piece in book.rows.values():
			if piece.kind!="B2" or piece.term!=scope.term or piece.restricted or not piece.raw.has("source_event"): continue
			if take("B1.speech_group",[scope.actor,scope.term,piece.raw.source_event]).is_empty(): continue
			for part in piece.raw.get("features",[]):
				if part.kind=="sentence" and part.precision=="heard" and _recall(book,piece,now).get("text","").contains(part.value): speech.append({"ref":piece.id,"text":part.value})
		return {"status":"available","documents":offers,"heard":speech}
	var row: Dictionary = book.reading.get(request.get("operation"),{})
	var owner := preload("materials.gd").key(s)
	if op in ["feedback","cancel","resume","handle"] and row.get("owner")!=owner: return denied
	if op=="feedback":
		var pages := []
		for ref in row.results:
			var piece: Dictionary = book.rows[ref]
			if piece.term==scope.term and not piece.restricted: pages.append({"ref":ref,"text":_recall(book,piece,now).get("text",""),"reference":piece.raw.get("reference",""),"version":piece.raw.get("version",0)})
		return {"status":row.status,"pages":pages}
	if op=="cancel":
		service.reading.stop(book,row,now)
		return {"status":row.status}
	if op not in ["heard","handle","read","inspect","directory","resume"] or not request.get("id") is String or request.id=="": return denied
	var key := JSON.stringify([owner,request.id])
	var previous: Dictionary = book.requests.get(key,{})
	if not previous.is_empty(): return previous.reply.duplicate() if request==previous.input else {"status":"conflict"}
	var result: Dictionary
	if op in ["handle","heard"]:
		if not request.get("refs") is Array: return denied
		var packet := {"view":{"package":row.id if op=="handle" else "speech"},"versions":{}}
		for id in request.refs:
			var part: Dictionary = book.rows.get(id,{})
			if part.get("term")!=scope.term or part.restricted: return denied
			if op=="handle":
				if not book.reading.values().any(func(r):return r.owner==owner and id in r.results): return denied
				if not part.raw.has("part") or not _recall(book,part,now).has("text"): return denied
				packet.versions[id] = [part.raw.reference,part.raw.version,part.raw.part,part.raw.read_at]
			else:
				if part.kind!="B2" or not _recall(book,part,now).has("text") or not part.raw.has("source_event") or take("B1.speech_group",[scope.actor,scope.term,part.raw.source_event]).is_empty(): return denied
				packet.versions[id] = [part.raw.source_event,part.raw.available]
		result = preload("work.gd").interpret(book,s,packet,{"refs":request.get("refs",[]),"text":request.get("text",""),"stance":request.get("stance","")},now,service.catalog,service.journal)
	else:
		var args := {"mode":"open" if op=="read" else op,"channel":request.get("channel",""),"reread":true,"reference":request.get("reference",""),"version":request.get("version",0),"operation":request.get("operation","")}
		result = service.reading.submit(book,s,"read",args,now)
	if result.status=="accepted":
		book.requests[key] = {"input":request.duplicate(true),"reply":result.duplicate()}
		queue.request_round(true)
	return result

# P6 holds the only interpretation. Do not disclose the interpretation text,
# the rest of the packet, other people's work, or even how many parts are missing.
func emergency(scope: Dictionary, request: Dictionary) -> Dictionary:
	var denied := {"status":"unavailable"}
	var book: Dictionary = service.people.get(scope.actor,{})
	if not running() or book.get("term")!=scope.term or not book.active or not book.awake: return denied
	var s := {"term":scope.term,"role":"B4","post":request.post,"purpose":"emergency","work":"briefing","generation":1,"until":scope.until}
	var now: int = take("E2.point").at
	if request.get("op")=="materials":
		var offers := []
		for ref in book.known:
			var known: Dictionary = book.known[ref]
			if known.term==scope.term and known.provider=="B1" and known.kind=="appointment" and known.until>now:
				if take("D1.emergency_letter",[scope.actor,scope.term,request.post,ref]):
					offers.append({"reference":ref,"version":known.version})
		var observations := []
		var heard := []
		for entry in book.rows.values():
			if entry.term!=scope.term or entry.restricted or entry.kind!="B2": continue
			if entry.raw.has("source_event") and take("D1.emergency_letter",[scope.actor,scope.term,request.post,entry.raw.source_event,true]):
				for part in entry.raw.get("features",[]):
					if part.kind=="sentence" and part.precision=="heard" and _recall(book,entry,now).get("text","").contains(part.value): heard.append({"ref":entry.id,"text":part.value})
			var subject: String = entry.get("action_trace",{}).get("unresponsive",{}).get("subject","")
			if subject!="" and subject in scope.get("named",[]): observations.append({"id":entry.id,"subject":subject,"at":entry.at})
		return {"status":"available","documents":offers,"heard":heard,"observations":observations}
	if request.get("op") in ["read","inspect"]:
		if not request.get("id") is String or request.id=="": return denied
		var key := JSON.stringify(["emergency",scope.term,request.post,request.id])
		var previous: Dictionary = book.requests.get(key,{})
		if not previous.is_empty(): return previous.reply.duplicate() if previous.input==request else {"status":"conflict"}
		var args := {"mode":"emergency","post":request.post,"register":request.get("register",false)}
		if request.op=="inspect":
			args = {"mode":"inspect","emergency_post":request.post,"channel":request.get("channel","")}
		elif request.has("reference"):
			var known: Dictionary = book.known.get(request.reference,{})
			if known.get("provider")!="B1" or known.kind!="appointment" or known.term!=scope.term or known.until<=now: return denied
			if not take("D1.emergency_letter",[scope.actor,scope.term,request.post,request.reference]): return denied
			args = {"mode":"open","reference":request.reference,"version":known.version,"reread":true}
		var result: Dictionary = service.reading.submit(book,s,"read",args,now)
		if result.status=="accepted":
			book.requests[key] = {"input":request.duplicate(true),"reply":result.duplicate()}
			queue.request_round(true)
		return result
	var row: Dictionary = book.reading.get(request.get("operation"),{})
	if row.get("owner")!=preload("materials.gd").key(s): return denied
	if request.get("op")=="cancel":
		service.reading.stop(book,row,now)
		return {"status":row.status}
	if request.get("op")!="feedback": return denied
	var pages := []
	for ref in row.results:
		var piece: Dictionary = book.rows[ref]
		if row.mode!="inspect" and not piece.restricted and piece.term==scope.term: pages.append({"ref":ref,"text":_recall(book,piece,now).get("text","")})
	return {"status":row.status,"pages":pages}

func vacancy(actor: String, term: int, post: String, observation: String, historical := false) -> Dictionary:
	if historical and _evidence_cut.is_empty(): return {}
	var book: Dictionary = service.people.get(actor,{})
	var row: Dictionary = book.get("rows",{}).get(observation,{})
	if row.get("term")!=term or (not historical and row.restricted) or row.kind!="B2": return {}
	var finding: Dictionary = row.get("action_trace",{}).get("unresponsive",{})
	if finding.is_empty(): return {}
	return {"observer":actor,"observation":observation,"subject":finding.subject,"post":post,"at":row.at,"term":term}

func material_groups(actor: String, term: int) -> Array:
	var book: Dictionary = service.people.get(actor,{})
	if book.get("term")!=term or not book.active or not book.awake: return []
	var families := {}
	for row in book.rows.values():
		if row.term!=term or row.restricted: continue
		if row.kind=="B1" and row.raw.has("part") and not row.raw.get("derived",false):
			families.get_or_add(row.raw.reference,{}).get_or_add(row.raw.part,row.id)
		if row.kind=="B2" and row.raw.has("source_event") and row.raw.get("features",[]).any(func(f):return f.kind=="sentence"):
			var source: Dictionary = take("B1.speech_group",[actor,term,row.raw.source_event])
			if not source.is_empty(): families.get_or_add(source.group,{}).get_or_add(source.part,row.id)
	return families.values().map(func(pieces):return pieces.values())

func accept_handling(actor: String, term: int, handling: String) -> void:
	var address := preload("../runtime/delivery.gd").address(actor,term,"D1","handled")
	var journal = service.journal
	var stream: Dictionary = journal.stream(address)
	if not stream.offer.is_empty(): return
	for row in stream.rows:
		if row.data.understanding==handling:
			stream.rows.erase(row)
			journal.log_event("adopted",take("E2.point").at,{"address":address,"handling":handling})
			return

func order_evidence(actor: String, term: int, query: Dictionary, historical := false) -> Dictionary:
	if historical and _evidence_cut.is_empty(): return {}
	var book: Dictionary = service.people.get(actor,{})
	if book.is_empty() or not historical and (not book.active or book.term!=term or not book.awake): return {}
	var chosen: Array = query.get("refs",[])
	var interpretation: String = query.get("handling","")
	var source := {}
	if interpretation!="":
		var row: Dictionary = book.rows.get(interpretation,{})
		if row.get("term")!=term or row.kind!="interpretation": return {}
		var address := preload("../runtime/delivery.gd").address(actor,term,"D1","handled")
		for entry in service.journal.history:
			if entry.event!="released" or entry.data.address!=address: continue
			var claimed: Dictionary = entry.data.item.data
			if claimed.get("understanding")!=interpretation: continue
			if claimed.get("stance")!=row.raw.get("stance") or claimed.get("basis")!=row.causes or claimed.get("receipt")!=row.raw.receipt or claimed.at!=row.at: return {}
			source = claimed
			break
		if source.is_empty() or not book.receipts.any(func(r): return r.id==source.receipt and r.refs==row.causes and r.role in ["C1","C3","A2"] and r.outcome!="discarded"): return {}
		chosen = row.causes
	if chosen.is_empty(): return {}
	var items := []
	var kind := ""
	var latest := -1
	for id in chosen:
		var row: Dictionary = book.rows.get(id,{})
		if row.get("term")!=term or (not historical and row.restricted): return {}
		var raw: Dictionary = row.raw
		if kind!="" and kind!=row.kind: return {}
		kind = row.kind
		latest = maxi(latest,row.at)
		if kind=="B2":
			var sentences: Array = raw.get("features",[]).filter(func(f): return f.kind=="sentence" and f.precision=="heard")
			if sentences.size()!=1: return {}
			items.append({"fragment":raw.source_event,"at":raw.available,"text":sentences[0].value})
		elif kind in ["B1","C2"] and raw.has_all(["reference","version","part","read_at","text"]) and not raw.get("derived",false):
			items.append({"reference":raw.reference,"version":raw.version,"part":raw.part,
				"read_at":raw.read_at,"text":raw.text,"at":row.at})
		else: return {}
	return {"kind":kind,"handling":interpretation,"items":items,"refs":chosen.duplicate(),
		"stance":source.get("stance",""),"at":source.get("at",latest),"received":latest}
