extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"B1","after":["E5","B2"],
		"needs":["E2.read","E2.evidence","C2.roster","C2.directory","G6.channels","G6.visibility","D2.media","E5.endpoint","B2.register","D5.receive","D5.reply"],
		"schema":schema,"history":history,
		"import_prior":import_prior,
		"give":{"instruments":[["E5"],instruments],
			"heard":[["B2"],heard],
			"message":[["B3","C1","C3","D1","D3","D5","C2","E1","X3"],issue,1,true],
			"contacts":[["B4"],contacts],
			"send":[["D5"],send]}}

var _links := {}
var service

func mount(content: Dictionary) -> String:
	service = preload("service.gd").new(take("C2.roster"),take("G6.channels"))
	parts.B1 = service
	service.bind(take("E2.read",[{}]),queue.bind("B1",service))
	var error: String = service.configure(content,take("D2.media",["B1"]),take("E5.endpoint"),ports["B2.register"],approvals,restoring)
	if error != "": return error
	_links = service.connect_command(take("G6.visibility"),take("C2.directory"),ports["D5.receive"],ports["D5.reply"])
	queue.after_settlement(service.advance)
	return ""

func issue(caller: String) -> Callable:
	return service.input_for(caller)

func instruments(consume: Callable,recognizes: Callable) -> Dictionary:
	return service.bind_instruments(consume,recognizes)

func heard() -> Callable:
	return _links.heard

func send() -> Callable:
	return _links.send

func contacts() -> Dictionary:
	return {"links":_links.links,"ack":_links.ack,"shared":_links.shared,"valid":_links.valid,"delivery":_links.delivery}

func phase(next: String) -> void:
	super.phase(next)
	if service != null: service.phase = next

func history() -> Dictionary:
	return service.history()

func proof(saved: Dictionary) -> Dictionary:
	var state: Dictionary = saved.B1
	if not preload("checkpoint.gd").consistent(state,take("E2.evidence"),service.clock.pending_work()): return {"error":"inconsistent_history"}
	var coverage: Dictionary = state.disclosure.coverage
	if coverage.version != coverage.taken: return {"error":"unconfirmed_contact_period"}
	var streams := {}
	for key in state.journal.streams:
		var fields = JSON.parse_string(key)
		if not fields is Array or fields.size()!=4 or fields[2]!="B3": continue
		var item: Dictionary = state.journal.streams[key]
		streams[JSON.stringify([fields[0],int(fields[1]),fields[3]])] = {"cursor":item.cursor,"used":item.last!=""}
	return {"reports":Edition.receipt(state.sharing.edition),"streams":streams,"coverage":coverage.taken}

func schema() -> Dictionary:
	return S.grant({"version":3},{"read":["placement","identity","environment"]+S.LIMITS,
		"propose":true,"receive":true,"emit":["sound","light","vibration"],"deliver":["B1"]})

func import_prior(saved: Dictionary, versions: Dictionary, _store) -> Dictionary:
	if saved.owners.get("B1")=={"empty_history":true}: return {}
	if saved.versions.get("B1")==2:
		saved.approved_empty.append("C2.appointments")
		return preload("checkpoint.gd").upgrade(saved,versions.B1)
	var state: Dictionary = saved.owners.get("B1",{})
	if saved.owners.has("B4") and not saved.owners.B4.has("legacy"):
		var contact: Dictionary = state.get("disclosure",{}).get("coverage",{})
		if not contact.has("taken") or contact.taken != contact.get("version"): return {}
		saved.contact_revision = contact.taken
	if not state.get("appointments") is Dictionary or saved.owners.has("C2.appointments"): return {}
	saved.owners["C2.appointments"] = state.appointments
	state.erase("appointments")
	return saved

func collect() -> void:
	service.collect()
