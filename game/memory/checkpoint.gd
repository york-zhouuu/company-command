extends RefCounted
## An empty history can only be introduced before anyone has perceived
## anything. Never synthesize an individual's memories from a replay.
static func upgrade(saved: Dictionary, version: int) -> Dictionary:
	var owners: Dictionary = saved.get("owners",{})
	if owners.has("B3") or not owners.get("B2",{}).get("books",{}).is_empty():
		return {}
	if not owners.get("B1",{}).get("journal",{}).get("streams",{}).is_empty():
		return {}
	if not saved.get("content",{}).get("modules",{}).get("C2",{}).get("sensory",{}).is_empty():
		return {}
	for key in saved.get("agenda",{}).get("generation",{}):
		if key.begins_with("[\"B3\",") or key.begins_with("[\"E3.reading\","):
			return {}
	var result := saved.duplicate(true)
	result.versions.B3 = version
	result.owners.B3 = {"empty_history":true}
	return result

static func consistent(state: Dictionary, inputs: Dictionary, cut: Dictionary, jobs: Dictionary) -> bool:
	var people: Dictionary = state.people
	if state.point != [cut.seq,cut.at] or people.size()!=inputs.B2.active.size(): return false
	for actor in inputs.B2.active:
		if people.get(actor,{}).get("active") != inputs.B2.active[actor]: return false
	var upstream: Dictionary = inputs.B2.streams.duplicate()
	upstream.merge(inputs.B1.streams)
	var adopted: Dictionary = state.sources.cursors
	var pending: Dictionary = state.sources.pending
	for key in upstream:
		if upstream[key].used and not adopted.has(key): return false
	for key in adopted:
		if not upstream.has(key): return false
		if upstream[key].cursor!=adopted[key] and pending.get(key,{}).get("next")!=upstream[key].cursor: return false
	for row in inputs.E3.reading:
		var task: Dictionary = people.get(row.actor,{}).get("reading",{}).get(row.id,{})
		if task.get("term")!=row.term or task.get("provider")!=row.get("source","E3"): return false
	var alarm: String = state.schedule.alarm
	if alarm == "": return jobs.is_empty()
	return jobs.size()==1 and jobs.has(alarm) and jobs[alarm].data.get("deadline",false)

const Processing = preload("processing.gd")

static func from_processor(key: String) -> bool:
	var address = JSON.parse_string(key)
	if not address is Array or address.size()!=4 or not address[0] is String: return true
	var origin = JSON.parse_string(address[0])
	return not origin is Array or origin.size()!=6 or origin[1]=="X3"

static func processing(state: Dictionary) -> Dictionary:
	var inputs := {}
	var claimed := {}
	for actor in state.people:
		var person: Dictionary = state.people[actor]
		var adopted := {}
		for id in person.processing:
			var job: Dictionary = person.processing[id]
			var packet: Dictionary = person.packets.get(job.package,{})
			if job.id!=id or packet.get("owner")!=job.owner or packet.generation!=job.generation or packet.term!=job.term or job.until>packet.view.until: return {"error":"wrong_processing_origin"}
			if not job.has("claimed"):
				if job.status in ["claimed","adopted"] or job.has("prior") or job.has("receipt"): return {"error":"missing_claim"}
				continue
			if claimed.has(id) or job.status not in ["claimed","expired","cancelled","original","adopted"] or not job.has_all(["run","at","until"]): return {"error":"bad_processing_claim"}
			var runs := {}
			var tokens := {}
			for link in job.get("prior",[])+[{"run":job.run,"claim":job.claimed}]:
				if link.get("run","")=="" or link.get("claim","")=="" or runs.has(link.run) or tokens.has(link.claim): return {"error":"invalid_renewal"}
				runs[link.run] = true
				tokens[link.claim] = true
			var row := {"claim":job.claimed,"run":job.run,"at":job.at,"package":job.package,"until":job.until,
				"prior":job.get("prior",[]),"status":job.status,"generation":job.generation,"version":packet.view.version,
				"owner":packet.role,"actor":actor}
			if job.status=="adopted":
				if not job.has_all(["receipt","material"]) or job.receipt=="" or adopted.has(job.receipt) or not job.material.get("items") is Array: return {"error":"missing_adoption"}
				var order: Array = job.material.items.map(func(item): return item.id)
				if job.material!=Processing.ordered(packet.view,order): return {"error":"changed_material"}
				row.receipt = job.receipt
				row.order_digest = JSON.stringify(order).sha256_text()
				adopted[job.receipt] = id
			elif job.has("receipt") or job.has("material"): return {"error":"unused_material"}
			claimed[id] = row
		var receipts := {}
		for receipt in person.receipts:
			if receipt.role=="X3" and receipt.outcome=="input":
				if receipts.has(receipt.id): return {"error":"duplicate_input"}
				receipts[receipt.id] = receipt
		for packet in person.packets.values():
			for attempt in packet.get("inputs",{}):
				var row: Dictionary = packet.inputs[attempt]
				var basis: Dictionary = row.basis
				if basis.get("actor")!=actor or basis.get("generation")!=packet.generation or basis.get("run","")=="": return {"error":"wrong_person"}
				if basis.operation!="":
					if not Processing.belongs(person.processing.get(basis.operation,{}),basis): return {"error":"unknown_claim"}
				elif basis.claim!="": return {"error":"unexpected_claim"}
				if inputs.has(attempt) or basis.attempt!=attempt or basis.owner!=packet.owner or basis.package!=packet.view.package or basis.version!=packet.view.version or basis.refs!=packet.versions.keys(): return {"error":"wrong_packet"}
				var coverage := []
				for segment in row.segments:
					var portion: Dictionary = row.segments[segment]
					for ref in portion.refs:
						if ref not in basis.refs or portion.state!="proved": return {"error":"wrong_input"}
						if ref not in coverage: coverage.append(ref)
				if coverage!=row.covered or (row.receipt!="")!=(not coverage.is_empty() and coverage.size()==basis.refs.size()): return {"error":"input_scope"}
				if row.receipt!="":
					var receipt: Dictionary = receipts.get(row.receipt,{})
					if receipt.get("attempt")!=attempt or receipt.owner!=basis.owner or receipt.generation!=basis.generation or receipt.claim!=basis.claim or receipt.package!=basis.package or receipt.refs!=coverage: return {"error":"input_receipt"}
					if adopted.has(row.receipt):
						if adopted[row.receipt]!=basis.operation: return {"error":"different_receipt"}
						claimed[basis.operation].attempt = attempt
						adopted.erase(row.receipt)
					receipts.erase(row.receipt)
				inputs[attempt] = {"actor":actor,"run":basis.run,"generation":basis.generation,"operation":basis.operation,"package":basis.package,"version":basis.version,"claim":basis.claim,"receipt":row.receipt,
					"segments":row.segments.duplicate(true),"proof":row.proof}
		if not adopted.is_empty() or not receipts.is_empty(): return {"error":"unclaimed_input"}
	return {"claims":claimed,"inputs":inputs}

static func prior(own: Dictionary, proof: Dictionary, signed: bool) -> Dictionary:
	if own.size()!=1 or not own.get("B3") is Dictionary: return {}
	var state: Dictionary = own.B3
	if state=={"empty_history":true} and not signed: return {"fragments":own,"proof":{}}
	if not state.has("people"): return {}
	for person in state.people.values():
		for key in person.requests:
			if from_processor(key): return {}
			var reply: Dictionary = person.requests[key].get("reply",{})
			if reply.get("status") in ["claimed","adopted"] or reply.has("claim"): return {}
		for job in person.processing.values():
			if job.status not in ["expired","cancelled","original"] or job.has("claimed") or job.has("reissued"): return {}
		for packet in person.packets.values():
			if packet.has("inputs"): return {}
		for receipt in person.receipts:
			if receipt.get("role")=="X3": return {}
	if signed and (proof.size()!=1 or not proof.has("briefing")): return {}
	var expected := proof.duplicate(true)
	expected.processing = {"claims":{},"inputs":{}}
	return {"fragments":own,"proof":expected}
