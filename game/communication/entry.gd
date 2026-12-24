extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"B1","opening_guard":true,"version":3,"upgrade":{"prior":2,"call":retained_fragments,"earlier":{"prior":1,"call":preload("checkpoint.gd").prior}},"after":["E5","B2"],
		"needs":["D1.letter_scope","D5.progressValid","D1.can_emit","D1.action_proof","B3.action_proof","D1.action_message","E2.read",{"name":"E2.evidence","version":2},{"name":"C2.roster","version":2},{"name":"C2.directory","version":2},"G6.channels","G6.visibility",{"name":"D2.media","version":3},"E5.endpoint","E5.samples","B2.register","D5.emit","D5.reply"],
		"schema":schema,"history":history,
		"projections":{"personal":{"to":["B3"],"version":2,"fields":["streams","terms"],"select":_personal},
			"reports":{"to":["B4"],"version":1,"fields":["reports","coverage"]},
			"device":{"to":["X3"],"version":1,"fields":["device"]}},
		"import_prior":import_prior,
		"give":{"progress_proof":[["D5"],progress_proof],"progressScope":[["D5"],progress_scope],"withdrawal":[["E3"],withdrawal],"action_proof":[["E3","B3","D1","D2"],action_proof,1,true],"processing_events":[["X3"],processing_events],"finish_processing":[["X3"],finish_processing],"action_send":[["E3"],send_batch],"read_close":[["B3"],read_close],
			"heard":[["B2"],heard],
			"message":[["B3","C1","C3","D1","D3","D5","C2","E1","X3"],issue,2,true],
			"contacts":[["B4"],contacts],
			"resend":[["D5"],resend],"send":[["D5","D1","D3"],send,1,true],"speech_group":[["B3"],speech_group],"letter":[["D1"],letter],"formal":[["D1"],formal],
			"appointment_path":[["D1"],appointment_path],"transmission":[["D5","D1"],transmission,1,true]}}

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
	_links = service.connect_command(take("G6.visibility"),take("C2.directory"),ports["D5.reply"])
	service.can_emit = ports["D5.emit"]
	service.letter_scope = ports["D1.letter_scope"]
	service.appointment_valid = ports["D1.can_emit"]
	service.progress_valid = ports["D5.progressValid"]
	queue.after_settlement(service.advance)
	return ""

func issue(caller: String) -> Callable:
	return service.input_for(caller)

func heard() -> Callable:
	return _links.heard

func progress_proof(point: Dictionary, sample: Dictionary) -> bool:
	if not at_evidence(point): return false
	return _evidence_own.B1.sharing.supplied.get(sample.subscription,{}).get("progress")==sample

func progress_scope() -> Array:
	var result := []
	for sub in service.sharing.subscriptions.values():
		if "progress" not in sub.fields: continue
		result.append({"id":sub.id,"actor":sub.actor,"term":sub.term,"target":sub.target.duplicate(),
			"channel":sub.channel,"since":sub.get("since",0),"until":sub.until,"revoked":sub.revoked,"generation":sub.get("generation",1),
			"precision":sub.get("progress_precision","reported"),"orders":sub.get("orders",[]).duplicate()})
	return result

func resend(scope: Dictionary, attempt: String) -> Dictionary:
	if not running() or not service.grant_current(scope): return {"status":"unavailable"}
	var sender := scope.duplicate()
	sender.owner = "D5"
	sender.role = "D5"
	sender.run = run
	return service.request(sender,"retry",{"id":preload("../runtime/vault.gd").identity(),"attempt":attempt},"")

func send(caller: String) -> Callable:
	return _links.send.bind(caller)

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

# This projection is internal to D1. A document number without the actual
# personal pieces, or the acoustic signal alone, cannot identify an issuer.
func speech_group(actor: String, term: int, ref: String) -> Dictionary:
	var row: Dictionary = service._spoken.get(ref,{})
	if row.get("actor")!=actor or row.term!=term: return {}
	return {"group":row.doc,"part":row.part}

# No live handle is issued to the caller. Revoking access to a document
# cannot erase the actual reading that justified a previous decision.
func _original_read(actor: String, term: int, part: Dictionary) -> Dictionary:
	if _evidence_cut.is_empty(): return {}
	var address := preload("../runtime/delivery.gd").address(actor,term,"B3","portions")
	for event in _evidence_own.B1.journal.history:
		if event.event!="released" or event.data.address!=address: continue
		var item: Dictionary = event.data.item
		if item.guard.get("actor")!=actor or item.guard.get("term")!=term or item.guard.get("part")!=part.part: continue
		if not ["reference","part","version","read_at"].all(func(k):return item.data.get(k)==part[k]): continue
		return _evidence_own.B1.records.docs.get(item.guard.get("doc"),{})
	return {}

func letter(actor: String, term: int, reference: String, heard: bool) -> String:
	var doc := {}
	if heard:
		var sound: Dictionary = service._spoken.get(reference,{})
		if sound.get("actor")!=actor or sound.term!=term: return ""
		doc = service.records.docs.get(sound.doc,{})
	else: doc = service.records.resolve(reference,actor,term)
	var source: Dictionary = service.records.originals.get(doc.get("original"),{})
	if source.get("role")!="D1" or source.kind!="appointment" or source.target.get("id")!=actor: return ""
	return source.get("document","")

func formal(actor: String, term: int, items: Array, historical: bool) -> Dictionary:
	if items.is_empty() or (historical and _evidence_cut.is_empty()): return {}
	var origin := ""
	var attempts := []
	var seen := {}
	for part in items:
		var doc := {}
		var index := -1
		if part.has("fragment"):
			var spoken: Dictionary = service._spoken.get(part.fragment,{})
			if spoken.get("actor")!=actor or spoken.term!=term or spoken.at!=part.at: return {}
			doc = service.records.docs.get(spoken.doc,{})
			index = spoken.part
		else:
			doc = _original_read(actor,term,part) if historical else service.records.resolve(part.reference,actor,term)
			if doc.is_empty() or doc.has("parent") or part.version!=doc.version: return {}
			index = part.part
			if not historical and not service.records.progress(doc,actor,term).has(index): return {}
			if not historical and not service.reading.can_use(actor,doc,"read",index): return {}
		if not doc.get("parts",{}).has(index): return {}
		var actual: Dictionary = doc.parts[index]
		if part.has("fragment"):
			var voice: Dictionary = service._spoken[part.fragment]
			var heard: Dictionary = actual.get("deliveries",{}).get(JSON.stringify([actor,term,voice.get("attempt")]),{})
			if heard.get("actor")!=actor or heard.term!=term or heard.at>part.at: return {}
			var channel: Dictionary = service.catalog.channels.get(heard.channel,{})
			if channel.get("mode")!="voice" or not channel.get("authenticated",false): return {}
			if service.records.attempts.get(voice.attempt,{}).get("original")!=doc.original: return {}
			var seen_key := JSON.stringify([doc.original,actor,term])
			if not service._heard.get(seen_key,{}).has(index): return {}
		if actual.value.text!=part.text or actual.arrived>part.at: return {}
		if origin!="" and origin!=doc.original: return {}
		origin = doc.original
		var attempt: String = service._spoken[part.fragment].attempt if part.has("fragment") else actual.attempt
		if attempt not in attempts: attempts.append(attempt)
		seen[index] = true
	var source: Dictionary = service.records.originals.get(origin,{})
	if source.is_empty() or source.units.size()!=seen.size() or source.has("original"): return {}
	if not historical and service.now>=source.retain: return {}
	for index in source.units.size():
		if not seen.has(index): return {}
	return {"role":source.role,"actor":source.actor,"term":source.term,"target":source.target.duplicate(),
		"document":source.get("document",""),"pledge":source.get("pledge",""),"order":source.get("order",""),"version":source.version,
		"kind":source.kind,"attempts":attempts,"original":origin,"until":source.retain}

func transmission(attempt: String, caller: String) -> Dictionary:
	var item: Dictionary = service.records.attempts.get(attempt,{})
	var origin: Dictionary = service.records.originals.get(item.get("original"),{})
	if origin.get("role")!=caller and not (caller=="D1" and origin.get("role")=="D5" and origin.get("kind")=="cancel"): return {}
	var sent := {}
	for index in origin.emitted:
		for emission in origin.emitted[index]:
			if emission.attempt==attempt: sent[index] = emission.at
	return {"failed":item.get("failed",false) or item.get("stopped",false),"sent":sent.size(),"complete":sent.size()==origin.units.size(),"at":sent.values().max() if not sent.is_empty() else -1,
		"actor":origin.actor,"term":origin.term,"target":origin.target.duplicate(),"order":origin.get("order",""),
		"version":origin.version,"document":origin.get("document",""),"issuance":origin.get("issuance",""),"pledge":origin.get("pledge","")}

func appointment_path(actor: String, post: String, channels: Array) -> Dictionary:
	var cut: Dictionary = service.facts.cursor()
	var result := {"state":"unknown","at":cut.at,"seq":cut.seq,"next":-1}
	var manager: String = service.roster.holder.call(post,cut.at)
	if manager=="" or not running() or channels.is_empty(): return result
	var unknown := false
	var available := [false,false]
	var unresolved := [false,false]
	for direction in 2:
		var sender := actor if direction==0 else manager
		var target := {"kind":"person","id":manager if direction==0 else actor}
		var receiver := manager if direction==0 else actor
		for channel in channels:
			if not service.catalog.channels.has(channel):
				unresolved[direction] = true
				continue
			if not preload('../resources/personnel_catalog.gd').appointment_medium(service.catalog.channels[channel]): continue
			if not service.authority.permits_target(sender,target,channel,cut.at): continue
			if not service.authority.receiving(receiver,target,channel,cut.at): continue
			if service.view.position(sender)==null or service.view.position(receiver)==null:
				unresolved[direction] = true
				continue
			var rule: Dictionary = service.catalog.channels[channel]
			for route in rule.get("routes",[]):
				if route.any(func(relay):return service.view.position(relay)==null): unresolved[direction] = true
			for site in rule.get("environment",[]):
				if service.view.position(site)==null or not service.facts.read(site,["environment"]).get("facts",{}).has("environment"):
					unresolved[direction] = true
			var path: Dictionary = service.network.path_window({"actor":sender,"channel":channel,"target":target})
			if not path.is_empty():
				available[direction] = true
				if path.until>cut.at and (result.next<0 or path.until<result.next): result.next = path.until
		if not available[direction]:
			if not unresolved[direction]:
				result.state = "unavailable"
				return result
			unknown = true
	result.state = "unknown" if unknown else "available"
	return result
