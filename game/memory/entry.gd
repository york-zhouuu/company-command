extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"B3","opening_guard":true,"version":2,"upgrade":{"prior":1,"call":preload("checkpoint.gd").prior},"after":["E3","C5"],
		"needs":["B1.action_proof","B2.action_proof","E3.action_proof","E2.point","E2.memory_cut","B2.personal","B2.attendance","B2.profile","B2.conscious","B2.patch",{"name":"B1.message","version":2},"B1.read_close","C5.feeling","C2.files","D1.personal",{"name":"E3.reading","version":2}],
		"schema":schema,"history":service.history,"authorize":authorize,"proof_for":["B2.personal","B1.message"],"check":["B2",{"source":"E3","version":1,"use":"reading","fields":["reading"]},{"source":"B1","version":2,"use":"personal","fields":["streams","terms"],"request":_portion_request}],
		"projections":{"briefing":{"to":["B4"],"version":1,"fields":["briefing"]},
			"processing":{"to":["X3"],"version":1,"fields":["processing"]}},
		"import_prior":import_prior,
		"give":{"action_proof":[["D1","E3","B1"],action_proof,1,true],"finish_processing":[["X3"],service.finish_processing],"processing_events":[["X3"],service.bind_processor],"input_evidence":[["X3"],service.input_evidence],
			"route_basis":[["D1"],route_basis],"action_cue":[["D1"],service.cue],"action_view":[["E3"],service.action_view],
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
	return materials.space(view)

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if not at_evidence(point): return false
	var book: Dictionary = _evidence_own.B3.people.get(request.actor,{})
	if book.is_empty(): return false
	if caller=="B1":
		var read: Dictionary = book.reading.get(request.read,{})
		return read.get("provider")=="B1" and read.term==request.term and read.epoch==request.epoch
	if caller not in ["D1","E3"]: return false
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
			if read.provider not in ["E3","B1"]: return false
			var query := {"id":read.id,"actor":actor,"term":read.term,"epoch":read.get("epoch",1)}
			if not take(read.provider+".action_proof",[point,query]): return false
		for row in book.rows.values():
			for field in ["action_trace","signal_cue"]:
				if not row.has(field): continue
				var query := {"actor":actor,"id":row.raw.get("id",""),"field":field,"link":row[field]}
				if not take("B2.action_proof",[point,query]): return false
	return true
