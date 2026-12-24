extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"B1","opening_guard":true,"version":2,"upgrade":{"prior":1,"call":preload("checkpoint.gd").prior},"after":["E5","B2"],
		"needs":["D1.action_proof","B3.action_proof","D1.action_message","E2.read",{"name":"E2.evidence","version":2},"C2.roster","C2.directory","G6.channels","G6.visibility",{"name":"D2.media","version":3},"E5.endpoint","E5.samples","B2.register","D5.receive","D5.reply"],
		"schema":schema,"history":history,
		"projections":{"personal":{"to":["B3"],"version":2,"fields":["streams","terms"],"select":_personal},
			"reports":{"to":["B4"],"version":1,"fields":["reports","coverage"]},
			"device":{"to":["X3"],"version":1,"fields":["device"]}},
		"import_prior":import_prior,
		"give":{"withdrawal":[["E3"],withdrawal],"action_proof":[["E3","B3","D1","D2"],action_proof,1,true],"processing_events":[["X3"],processing_events],"finish_processing":[["X3"],finish_processing],"action_send":[["E3"],send_batch],"read_close":[["B3"],read_close],
			"heard":[["B2"],heard],
			"message":[["B3","C1","C3","D1","D3","D5","C2","E1","X3"],issue,2,true],
			"contacts":[["B4"],contacts],
			"send":[["D5"],send]}}

var _links := {}
var service
var _converted_empty := false

func withdrawal(key: String, ids: Array, cut: Dictionary) -> bool:
	return service.withdrawal(key,ids,cut)

func mount(content: Dictionary) -> String:
	var empty: bool = previous.get("B1")=={"empty_history":true}
	if empty!=_converted_empty: return "B1/invalid_import"
	if empty:
		if not restoring or not _prior_opening or not take("E2.evidence",["empty_history",{}]).get("empty",false):
			return "B1/unproven_empty_history"
	_converted_empty = false
	service = preload("service.gd").new(take("C2.roster"),take("G6.channels"))
	parts.B1 = service
	service.next_round = queue.request_round
	service.action_grant = ports["D1.action_message"]
	service.bind(take("E2.read",[{}]),queue.bind("B1",service))
	var slots: Dictionary = take("D2.media",["communication"])
	if slots.is_empty(): return "B1/media_access"
	var error: String = service.configure(content,slots,take("E5.endpoint"),ports["E5.samples"],ports["B2.register"],approvals,restoring)
	if error != "": return error
	_links = service.connect_command(take("G6.visibility"),take("C2.directory"),ports["D5.receive"],ports["D5.reply"])
	queue.after_settlement(service.advance)
	return ""

func issue(caller: String) -> Callable:
	return service.input_for(caller)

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
	if not preload("checkpoint.gd").consistent(state,ports["E2.evidence"],service.clock.pending_work()): return {"error":"inconsistent_history"}
	var coverage: Dictionary = state.disclosure.coverage
	if coverage.version != coverage.taken: return {"error":"unconfirmed_contact_period"}
	var streams := {}
	for key in state.journal.streams:
		var fields = JSON.parse_string(key)
		if not fields is Array or fields.size()!=4 or fields[2]!="B3": continue
		var item: Dictionary = state.journal.streams[key]
		streams[JSON.stringify([fields[0],int(fields[1]),fields[3]])] = {"cursor":item.cursor,"used":item.last!=""}
	var extra := preload("checkpoint.gd").device(state)
	if extra.has("error"): return extra
	return {"device":extra,"reports":Edition.receipt(state.sharing.edition),"streams":streams,"coverage":coverage.taken}

# Only correlate the recipient's actual deliveries in the common cut.
# No journal, source device or other recipient is projected.
func _personal(record: Dictionary, caller: String, request: Dictionary) -> Dictionary:
	if caller!="B3" or not request.has("point") or not at_evidence(request.point): return {}
	var terms := {}
	var state: Dictionary = _evidence_own.B1
	var needed: Dictionary = request.portions
	if not needed.is_empty():
		for event in state.journal.history:
			if event.event!="released": continue
			var item: Dictionary = event.data.item
			if not needed.has(item.id): continue
			var link: Dictionary = needed[item.id]
			var address := preload("../runtime/delivery.gd").address(link.actor,link.term,"B3","portions")
			if event.data.address!=address or terms.has(item.id): return {}
			if item.guard.get("part")!=link.part or item.guard.get("actor")!=link.actor or item.guard.get("term")!=link.term: return {}
			for field in ["reference","version","part","read_at","attachment_version","operation","retain"]:
				if link.get(field)!=item.data.get(field): return {}
			var doc: Dictionary = state.records.docs.get(item.guard.get("doc"),{})
			if not doc.get("parts",{}).has(link.part): return {}
			var until := preload("records.gd").expiry(doc,link.part)
			if item.guard.get("until")!=until: return {}
			terms[item.id] = until
	if terms.size()!=needed.size(): return {}
	return {"streams":record.streams,"terms":terms}

func schema() -> Dictionary:
	return S.grant({"version":3},{"read":["placement","identity","environment"]+S.LIMITS,
		"propose":true,"receive":true,"emit":["sound","light","vibration"],"deliver":["B1"]})

func import_prior(saved: Dictionary, versions: Dictionary, _store) -> Dictionary:
	if saved.owners.get("B1")=={"empty_history":true}: return {}
	if saved.versions.get("B1")==2:
		saved.empty_evidence["C2.appointments"] = "B1"
		var converted := preload("checkpoint.gd").upgrade(saved,versions.B1)
		_converted_empty = not converted.is_empty()
		return converted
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


func processing_events(notify: Callable, verify: Callable) -> bool:
	return service.reading.bind_processor(notify,verify)


func finish_processing(id: String, cursor: String, digest: String) -> bool:
	return running() and service.reading.close_unretained(id,cursor,digest)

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
