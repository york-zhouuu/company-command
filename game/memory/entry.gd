extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"B3","after":["E3","C5"],
		"needs":["E2.point","B2.personal","B2.attendance","B2.profile","B2.conscious","B2.patch","B1.message","C5.feeling","C2.files","D1.personal","E3.reading","E3.continue"],
		"schema":schema,"history":service.history,"register":"continuity","seal":seal,"authorize":authorize,"proof_for":["B2.personal","B1.message"],"check":["B1","B2","E3"],
		"import_prior":import_prior,
		"give":{"briefing":[["B4"],service.briefing],
			"memory":[["C1","C3","C4","X3","D1","D2","C5","C2","D4"],service.input_for,1,true]}}

var service = preload("service.gd").new()
var _state := {}

func authorize(proof_data: Dictionary) -> Dictionary:
	var actor: String = proof_data.get("observer","")
	if take("B2.profile",[actor]).is_empty(): return {}
	return {"observer":actor,"term":proof_data.term,"run":run}

func mount(content: Dictionary) -> String:
	parts.B3 = service
	service.tickets = sealed_info
	var error: String = service.configure(content.get("modules",{}),approvals,{
		"point":ports["E2.point"],"channel":queue.bind("B3",service),"patches":ports["B2.patch"],
		"attendance":ports["B2.attendance"],"conscious":ports["B2.conscious"],"feelings":take("C5.feeling"),
		"files":take("C2.files"),"authority":take("D1.personal"),"reading":take("E3.reading"),
		"personal":ports["B2.personal"],"messages":take("B1.message")})
	if error != "": return error
	queue.after_settlement(service.advance)
	queue.after_settlement(ports["E3.continue"])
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
	var ok: bool = preload("checkpoint.gd").consistent(_state,inputs,cut,service.channel.pending_work())
	_state = {}
	return "" if ok else "inconsistent_history"

func schema() -> Dictionary:
	return S.grant({"version":1},{"read":[]})

func import_prior(saved: Dictionary, versions: Dictionary, _store) -> Dictionary:
	if not saved.versions.has("B3"):
		saved.approved_empty.append_array(["C2.files","D1.feedback","E3.reading"])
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
