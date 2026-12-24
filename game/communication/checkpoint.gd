extends RefCounted
## X2 never synthesizes addressees, fragments or receipt positions.
static func upgrade(saved: Dictionary, version: int) -> Dictionary:
	if saved.get("owners",{}).get("B1") != {} or not saved.get("agenda") is Dictionary:
		return {}
	for id in saved.agenda.get("generation",{}):
		if id.begins_with("[\"B1\","):
			return {}
	var next := saved.duplicate(true)
	next.versions.B1 = version
	next.owners.B1 = {"empty_history":true}
	return next

static func consistent(state: Dictionary, evidence: Callable, pending: Dictionary) -> bool:
	var issued: Dictionary = evidence.call("claims",{})
	if issued.is_empty() or state.get("point")!=[issued.point.seq,issued.point.at]: return false
	var remaining: Dictionary = issued.pending
	var jobs := pending.duplicate()
	for job in jobs.values():
		if job.continuous or job.condition!="": return false
	if not state.alarm.is_empty():
		if state.alarm!="deadline": return false
		if jobs.get(state.alarm,{}).get("data")!={"alarm":true}: return false
		jobs.erase(state.alarm)
	if remaining.size()!=state.claims.size(): return false
	for id in state.working:
		var work: Dictionary = state.working[id]
		var key: String = "take/"+id if work.has("effect") else id
		var job: Dictionary = jobs.get(key,{})
		if job.is_empty() or job.generation!=1 or job.data.get("work")!=id: return false
		if work.has("effect"):
			var claim: String = job.data.get("claim","")
			if state.claims.get(claim)!=id or not remaining.has(claim): return false
			var letter: Dictionary = remaining[claim]
			if letter.work!=id or letter.subject!=work.action.subject or letter.effect!=work.effect: return false
			if job.data!={"claim":claim,"work":id,"subject":letter.subject}: return false
			if job.start!=issued.point.at or job.due!=issued.point.at: return false
			remaining.erase(claim)
		elif job.data!={"work":id} or work.action.due!=job.due or work.action.start!=job.start:
			return false
		jobs.erase(key)
	return jobs.is_empty() and remaining.is_empty()

# No text is needed to prove the process stream or its confirmation.
static func device(state: Dictionary) -> Dictionary:
	var refs := {}
	var offered := {}
	var streams := {}
	for key in state.journal.streams:
		var address = JSON.parse_string(key)
		if not address is Array or address.size()!=4 or address[2]!="X3": continue
		if address[3]!="process": return {"error":"foreign_device_stream"}
		var stream: Dictionary = state.journal.streams[key]
		if not stream.offer.is_empty() and (stream.offer.get("size_used")!=1 or stream.rows.is_empty() or stream.offer.get("next","")=="" or stream.offer.next==stream.cursor):
			return {"error":"invalid_processing_offer"}
		streams[key] = stream
		for row in stream.rows:
			var id = row.data.get("request")
			if id==null or offered.has(id) or row.data!={"request":id} or state.reading.pending.get(id)!=row.guard:
				return {"error":"invalid_device_page"}
			if row.guard.actor!=address[0] or row.guard.term!=int(address[1]): return {"error":"wrong_device_recipient"}
			offered[id] = row
	var released := {}
	var positions := {}
	var heads := {}
	var ended := {}
	for event in state.journal.history:
		var data: Dictionary = event.data
		if event.event=="released" and streams.has(data.address):
			var id = data.item.data.get("request")
			if id==null or released.has(id) or data.item.data!={"request":id} or data.item.guard.get("process")!=id:
				return {"error":"wrong_processing_release"}
			released[id] = data
		elif event.event=="processing_page":
			var id = data.request
			if released.get(id,{}).get("address")!=data.address or positions.has(id) or ended.has(id):
				return {"error":"unknown_processing_page"}
			if data.prior=="" or data.cursor=="" or data.prior==data.cursor or heads.get(data.address,{}).get("cursor",data.prior)!=data.prior:
				return {"error":"broken_processing_cursor"}
			positions[id] = data.cursor
			heads[data.address] = data
		elif event.event=="processing":
			if not released.has(data.request) or ended.has(data.request): return {"error":"unknown_processing_end"}
			ended[data.request] = data
	for address in streams:
		var head: Dictionary = heads.get(address,{})
		var stream: Dictionary = streams[address]
		if stream.last!=head.get("prior","") or stream.cursor!=head.get("cursor",stream.cursor): return {"error":"wrong_processing_cursor"}
	var outputs := {}
	for id in ended:
		var end: Dictionary = ended[id]
		if state.reading.pending.has(id) or end.status not in ["unavailable","revoked","accepted","live_only","cancelled"]: return {"error":"invalid_processing_end"}
		if end.status!="accepted" and end.output!="": return {"error":"unexpected_copy"}
		if end.status=="unavailable" or not positions.has(id) and end.status=="revoked": continue
		if not positions.has(id): return {"error":"missing_taken_page"}
		var g: Dictionary = released[id].item.guard
		var receipt := ""
		if end.status=="accepted":
			var child: Dictionary = state.records.docs.get(end.output,{})
			if outputs.has(end.output) or child.get("parent")!=g.doc or child.get("origin_part")!=g.part or child.get("version")!=g.version or child.get("processing")!=g.generation: return {"error":"wrong_copy"}
			if child.get("receipt","")=="" or end.attempt=="" or child.device!=g.item or child.device_epoch!=g.epoch or child.device_host!=g.host: return {"error":"wrong_copy_origin"}
			receipt = child.receipt
			outputs[end.output] = true
		refs[id] = {"identity":JSON.stringify(g,"",true,true).sha256_text(),"cursor":positions[id],"receipt":receipt,"status":end.status,"attempt":end.attempt}
	for doc in state.records.docs.values():
		if doc.has("parent") and not outputs.has(doc.id): return {"error":"missing_processing_end"}
	for id in released:
		if not ended.has(id) and not state.reading.pending.has(id): return {"error":"abandoned_processing"}
	var confirmed: Dictionary = state.reading.get("confirmed",{})
	for id in state.reading.pending:
		var g: Dictionary = state.reading.pending[id]
		if not g.has_all(["process","generation","term","actor","host","item","epoch","doc","part","version","channel","until","endpoint"]) or g.process!=id:
			return {"error":"missing_device_origin"}
		var address := JSON.stringify([g.actor,g.term,"X3","process"])
		if released.get(id,{}).get("address")!=address or released[id].item.guard!=g or positions.get(id)!=confirmed.get(id): return {"error":"unknown_processing_origin"}
		if offered.has(id) and released[id].item!=offered[id]: return {"error":"changed_processing_page"}
		if not streams.has(address) or offered.has(id)==confirmed.has(id): return {"error":"device_position"}
		if confirmed.has(id) and (not confirmed[id] is String or confirmed[id]==""): return {"error":"missing_confirmation"}
		var part: Dictionary = state.records.docs.get(g.doc,{}).get("parts",{}).get(g.part,{})
		if part.get("channel")!=g.channel or state.records.docs[g.doc].version!=g.version or g.endpoint.get("item")!=g.item or g.endpoint.get("epoch")!=g.epoch or g.endpoint.get("host")!=g.host:
			return {"error":"foreign_device_part"}
		refs[id] = {"identity":JSON.stringify(g,"",true,true).sha256_text(),"until":g.until,"cursor":confirmed.get(id,"")}
	for id in confirmed:
		if not refs.has(id): return {"error":"extra_confirmation"}
	return refs

static func prior(own: Dictionary, proof: Dictionary, signed: bool) -> Dictionary:
	if own.size()!=1 or not own.get("B1") is Dictionary: return {}
	var state: Dictionary = own.B1
	if state=={"empty_history":true} and not signed: return {"fragments":own,"proof":{}}
	if not state.has_all(["reading","records","journal","sharing","disclosure","waiting","working"]): return {}
	if state.reading.has("confirmed") or not state.reading.get("pending",{}).is_empty(): return {}
	for doc in state.records.docs.values():
		if doc.has("parent"): return {}
	for task in state.waiting + state.working.values().map(func(row): return row.task):
		if task.get("domain")=="reading" and task.get("stage") in ["summarize","transcribe"] and not task.guard.has("endpoint"): return {}
	for key in state.journal.streams:
		var address = JSON.parse_string(key)
		if address is Array and address.size()==4 and address[2]=="X3":
			var stream: Dictionary = state.journal.streams[key]
			if address[3]!="process" or stream.get("last")!="" or stream.get("rows")!=[] or stream.get("offer")!={}: return {}
	for event in state.journal.history:
		if event.event in ["processing","processing_page"]: return {}
		if event.event!="released": continue
		var address = JSON.parse_string(event.data.address)
		if not address is Array or address.size()!=4 or address[2]!="X3": continue
		var item: Dictionary = event.data.item
		if not state.journal.streams.has(event.data.address) or not item.guard.get("until") is int or item.guard.until>state.point[1] or item.data.get("request","")=="": return {}
		event.event = "prior_processing"
		event.data = {"request":item.data.request,"until":item.guard.until,"status":"expired_before_take"}
	for record in state.journal.requests.values():
		if record.get("args",{}).has("generation_key"): return {}
	if signed and (proof.keys().size()!=3 or not proof.has_all(["reports","streams","coverage"])): return {}
	var expected := proof.duplicate(true)
	expected.device = {}
	state.reading.confirmed = {}
	return {"fragments":own,"proof":expected}
