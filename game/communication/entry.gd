extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"B1","opening_guard":true,"after":["E5","B2"],
		"needs":["D1.action_proof","B3.action_proof","D1.action_message","E2.read","E2.evidence","C2.roster","C2.directory","G6.channels","G6.visibility",{"name":"D2.media","version":3},"E5.endpoint","B2.register","D5.receive","D5.reply"],
		"schema":schema,"history":history,
		"import_prior":import_prior,
		"give":{"action_proof":[["E3","B3","D1","D2"],action_proof,1,true],"action_send":[["E3"],send_batch],"read_close":[["B3"],read_close],"instruments":[["E5"],instruments],
			"heard":[["B2"],heard],
			"message":[["B3","C1","C3","D1","D3","D5","C2","E1","X3"],issue,2,true],
			"contacts":[["B4"],contacts],
			"send":[["D5"],send]}}

var _links := {}
var service

func mount(content: Dictionary) -> String:
	service = preload("service.gd").new(take("C2.roster"),take("G6.channels"))
	parts.B1 = service
	service.next_round = queue.request_round
	service.action_grant = ports["D1.action_message"]
	service.bind(take("E2.read",[{}]),queue.bind("B1",service))
	var slots: Dictionary = take("D2.media",["communication"])
	if slots.is_empty(): return "B1/media_access"
	var error: String = service.configure(content,slots,take("E5.endpoint"),ports["B2.register"],approvals,restoring)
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

func send_batch(cut: Dictionary, serial: int, keys: Array, withdrawals: Dictionary) -> Dictionary:
	return service.action_send(cut,serial,keys,withdrawals)

func read_close(actor: String, term: int, id: String, epoch: int) -> String:
	var row: Dictionary = service.records.reads.get(id,{})
	if row.get("actor")!=actor or row.term!=term or row.epoch!=epoch: return "unknown"
	if row.stopped or row.index==row.items.size(): return "closed"
	var state: String = service.stop_read(id)
	if state=="stopped": row.stopped = true
	elif state=="stopping": row.stopping = true
	return state

func opening_empty(key: String, data: Dictionary) -> bool:
	return (key=="B1" and data=={"empty_history":true}) or super.opening_empty(key,data)

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if not at_evidence(point): return false
	var state: Dictionary = _evidence_own.B1
	match caller:
		"D1","E3":
			if request.has("attempt"):
				return state.actions.get(request.key)==request.attempt and not state.declined.has(request.key)
			return caller=="E3" and state.declined.get(request.key)==request.get("failure") and state.declined.has(request.key)
		"B3":
			var row: Dictionary = state.records.reads.get(request.id,{})
			return row.get("actor")==request.actor and row.term==request.term and row.epoch==request.epoch
		"D2": return state.execution.resources==request.resources
	return false

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	var state: Dictionary = _evidence_own.B1
	for key in state.actions:
		if state.declined.has(key) or not take("D1.action_proof",[point,{"key":key,"attempt":state.actions[key]}]): return "send_basis"
	for read in state.records.reads.values():
		if not take("B3.action_proof",[point,{"read":read.id,"actor":read.actor,"term":read.term,"epoch":read.epoch}]): return "reader_basis"
	return ""
