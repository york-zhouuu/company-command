extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"B3","opening_guard":true,"after":["E3","C5"],
		"needs":["B1.action_proof","B2.action_proof","E3.action_proof","E2.point","B2.personal","B2.attendance","B2.profile","B2.conscious","B2.patch",{"name":"B1.message","version":2},"B1.read_close","C5.feeling","C2.files","D1.personal",{"name":"E3.reading","version":2}],
		"schema":schema,"history":service.history,"register":"continuity","seal":seal,"authorize":authorize,"proof_for":["B2.personal","B1.message"],"check":["B1","B2","E3"],
		"import_prior":import_prior,
		"give":{"action_proof":[["D1","E3","B1"],action_proof,1,true],"action_cue":[["D1"],service.cue],"action_view":[["E3"],service.action_view],
			"on_change":[["C1","C3"],on_change,1,true],"briefing":[["B4"],service.briefing],
			"memory":[["C1","C3","C4","X3","D1","D2","C5","C2","D4"],service.input_for,1,true]}}

var service = preload("service.gd").new()
var _state := {}

func authorize(proof_data: Dictionary) -> Dictionary:
	var actor: String = proof_data.get("observer","")
	if take("B2.profile",[actor]).is_empty(): return {}
	return {"observer":actor,"term":proof_data.term,"run":run}

func mount(content: Dictionary) -> String:
	parts.B3 = service
	service.close_message = ports["B1.read_close"]
	service.tickets = sealed_info
	var error: String = service.configure(content.get("modules",{}),approvals,{
		"point":ports["E2.point"],"channel":queue.bind("B3",service),"patches":ports["B2.patch"],
		"attendance":ports["B2.attendance"],"conscious":ports["B2.conscious"],"feelings":take("C5.feeling"),
		"files":take("C2.files"),"authority":take("D1.personal"),"reading":take("E3.reading"),
		"personal":ports["B2.personal"],"messages":take("B1.message")})
	if error != "": return error
	queue.after_settlement(service.advance,"memory")
	return ""

func phase(next: String) -> void:
	super.phase(next)
	service.phase = next

func seal(_proof: Dictionary) -> Dictionary:
	var error: String = service.seal(battle)
	return {"history":service.tickets.duplicate(true)} if error == "" else {"error":error}

func proof(saved: Dictionary) -> Dictionary:
	_state = saved.B3
	return {"briefing":Edition.receipt(_state.bulletin)}

func reconcile(inputs: Dictionary, cut: Dictionary) -> String:
	var ok: bool = _action_boundary(cut) and preload("checkpoint.gd").consistent(_state,inputs,cut,service.channel.pending_work())
	_state = {}
	return "" if ok else "inconsistent_history"

func schema() -> Dictionary:
	return S.grant({"version":1},{"read":[]})

func import_prior(saved: Dictionary, versions: Dictionary, _store) -> Dictionary:
	if not saved.versions.has("B3"):
		saved.approved_empty.append_array(["C2.files","D1.feedback"])
		saved.empty_evidence.get_or_add("E3",{})["E3.reading"] = "B3"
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
