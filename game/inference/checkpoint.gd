extends RefCounted
## X3/2. A checkpoint carries causal progress, never a process, callback,
## live equipment credential, model cache or wall-clock timestamp.
const Work = preload("work.gd")
const Timeline = preload("timeline.gd")
const Capacity = preload("capacity.gd")
const Continuity = preload("continuity.gd")
const Protocol = preload("protocol.gd")
const FORMAT := "X3/2"
var _entry: WeakRef
var _frozen := {}
var _proof := {}
var _resuming := false

func _init(entry) -> void:
	_entry = weakref(entry)

static func prior(point: Dictionary, battle: String, branch: String) -> Dictionary:
	var state := {"format":"X3/1","origin":"no_prior_inference","point":point,"battle":battle,"branch":branch}
	return {"fragments":{"X3":state},"proof":summary(state)}

static func upgrade(own: Dictionary, receipt: Dictionary, _signed: bool) -> Dictionary:
	if own.size()!=1 or not own.get("X3") is Dictionary: return {}
	var state: Dictionary = own.X3
	if state.get("format")!="X3/1" or not state.has_all(["point","battle","branch"]): return {}
	if state.has("origin"):
		if state!=prior(state.point,state.battle,state.branch).fragments.X3: return {}
	elif not state.get("jobs") is Dictionary or not state.get("records") is Array: return {}
	for job in state.get("jobs",{}).values():
		if not job is Dictionary or not job.has_all(["key","owner","ref","attempt","state","received","q"]): return {}
		if not job.q is Dictionary or not job.q.has_all(["generation","turn"]): return {}
	if summary(state)!=receipt: return {}
	for job in state.get("jobs",{}).values():
		if not Continuity.from_v1(job): return {}
	state.format = FORMAT
	return {"fragments":own,"proof":summary(state)}

static func _account(job: Dictionary, offered: Dictionary, claims: Dictionary) -> bool:
	var closed: bool = job.state in Work.FINAL
	var id: String = job.q.operation
	var adopted: bool = job.get("adopted",false)
	if job.purpose=="process":
		if not job.has("cursor"): return closed and not adopted
		var ref: Dictionary = offered.get(id,{})
		if ref.get("identity")!=job.identity or ref.cursor!=job.cursor or closed!=ref.has("status"): return false
		if closed:
			if adopted!=(ref.status=="accepted") or ref.receipt!=job.get("output_ref",""): return false
			if adopted and ref.attempt!=job.attempt: return false
		elif ref.until!=job.until: return false
		offered.erase(id)
		return true
	if job.purpose!="organize": return false
	var claim: Dictionary = claims.get(id,{})
	if claim.get("claim")!=job.claim or claim.package!=job.q.package or claim.run!=job.claim_run or claim.at!=job.claimed_at or claim.until!=job.claim_until: return false
	if claim.actor!=job.claim_actor or claim.generation!=job.q.generation or claim.version!=job.claim_version or claim.owner!=job.owner or claim.prior!=job.claim_history: return false
	if claim.status!=job.get("conclusion","claimed") or closed!=(claim.status!="claimed") or adopted!=(claim.status=="adopted"): return false
	if adopted and (claim.get("attempt")!=job.attempt or claim.receipt!=job.get("input_receipt") or claim.order_digest!=job.get("order_digest")): return false
	claims.erase(id)
	return true

static func summary(state: Dictionary) -> Dictionary:
	var rows := {}
	for job in state.get("jobs",{}).values():
		var record := {"owner":job.owner,"reference":job.ref,"attempt":job.attempt,"state":job.state,
			"generation":job.q.generation,"turn":job.q.turn,"received":job.received,"confirmed":job.get("confirmed_at",-1)}
		if job.has("purpose"): record.purpose = job.purpose
		if job.has("delivery"): record.delivery = job.delivery
		if state.format==FORMAT:
			for field in ["handoff","prior_delivery","answer_digest","legacy_confirmed","legacy_ended","legacy_gap"]:
				if job.has(field): record[field] = job[field]
		rows[job.key] = record
	return {"work":rows,"point":state.point,"release":state.get("bundle",{}),
		"progress":Work._digest(state),"events":state.get("records",[]).size()}

static func projection(record: Dictionary, owner: String, requested: Dictionary) -> Dictionary:
	var rows := {}
	for key in record.work:
		var row: Dictionary = record.work[key]
		if row.owner!=owner or row.has("purpose"): continue
		if not requested.has(key) or requested[key]!=row.reference: return {}
		rows[key] = row.duplicate(true)
	if rows.size()!=requested.size(): return {}
	return {"work":rows}

static func _valid_order(job: Dictionary, result: Dictionary) -> bool:
	var parsed = result.get("parsed")
	if not parsed is Dictionary or parsed.size()!=1 or not parsed.get("order") is Array: return false
	var refs: Array = job.scope.refs
	return parsed.order.size()==refs.size() and refs.all(func(id): return id in parsed.order)

# A sealed answer is internal to a saved row. Its release still goes
# through the original usage proof, clock tickets and caller approval.
static func _restrict(job: Dictionary, row: Dictionary, result: Dictionary) -> void:
	if job.keep and Work.detail(job): return
	row.erase("input")
	if result.is_empty(): return
	if job.keep and not job.has("purpose"):
		var sealed := {}
		if result.status=="complete":
			sealed = result.sealed if result.has("sealed") else Protocol.parse(job.kind,result,job.q)
		if result.status!="segment": Continuity.compact(job)
		Timeline._redact(result)
		if not sealed.is_empty(): result.sealed = sealed
		return
	var sort_only: bool = job.keep and job.purpose=="organize" and result.status=="complete"
	var order = result.parsed.order if sort_only and _valid_order(job,result) else null
	Timeline._redact(result)
	if order!=null: result.parsed = {"order":order}
	elif sort_only:
		result.status = "failed"
		result.reason = "invalid_order"

static func _allowed(job: Dictionary, row: Dictionary, result: Dictionary) -> bool:
	if not result.is_empty() and result.get("status") not in ["complete","failed","segment"]: return false
	if job.keep and not job.has("purpose") and job.state=="inflight":
		var settled: bool = result.get("status") in ["complete","failed"]
		if job.q.has("request_digest")!=(settled and not Work.detail(job)): return false
	if job.keep and Work.detail(job):
		if result.has("sealed"): return false
		if result.get("status")!="complete": return true
		if job.kind=="choose": return result.get("raw") is Array
		return result.get("raw") is String and result.has("parsed")
	if row.has("input"): return false
	for field in ["raw","consumed","generated"]:
		if result.has(field): return false
	if result.has("sealed"):
		return job.keep and not job.has("purpose") and result.get("status")=="complete" and not result.has("parsed") and result.sealed is Dictionary and Continuity.valid_result(job,result.sealed)
	if job.keep and result.get("status")=="complete":
		return job.get("purpose")=="organize" and _valid_order(job,result)
	return not result.has("parsed")

static func _batch(batch: Dictionary, jobs: Dictionary) -> Dictionary:
	if not batch.get("sent",false): return {}
	var saved := batch.duplicate(true)
	saved.erase("start")
	saved.erase("written")
	if saved.has("event"):
		var event: Dictionary = saved.event
		event.shortfall = event.get("memory",{}).has("shortfall")
		event.erase("arrival")
		event.erase("memory")
	for i in saved.keys_order.size():
		var result: Dictionary = saved.event.rows[i] if saved.has("event") else {}
		_restrict(jobs[saved.keys_order[i]],saved.rows[i],result)
	return saved

func open_for_requests() -> bool:
	return _frozen.is_empty() and not _resuming

func capture() -> Dictionary:
	var entry = _entry.get_ref()
	if not _frozen.is_empty():
		var original := _frozen.duplicate(true)
		# U12 may append facts at the same microsecond after the original
		# comparison. Re-seal the envelope only after selection.
		if entry.stage!="paused" or not entry._selected: return original
		if not original.has("origin"):
			var fresh: Dictionary = entry.queue.stamp()
			if fresh.at!=original.point.at or fresh.seq<original.point.seq: return {"error":"inference_cut_moved"}
			original.branch = entry.branch
			original.point = fresh
			return original
	var work = entry._work
	var timing = entry._timeline
	var point: Dictionary = entry.queue.stamp()
	if not timing._due.is_empty() or not timing._ending.is_empty() or point.get("at")!=work.now: return {"error":"unsettled_inference"}
	var jobs: Dictionary = work.jobs.duplicate(true)
	for job in jobs.values(): Continuity.capture_job(job)
	var holds: Dictionary = timing._holds.duplicate(true)
	for row in holds.values():
		_restrict(jobs[row.key],row,row.result)
		row.remaining = maxi(0,row.eligible-point.at)
	var pending := []
	for batch in timing._pending: pending.append(_batch(batch,jobs))
	var tickets: Dictionary = timing._outstanding.duplicate(true)
	for edge in tickets.values():
		edge.generation = edge.ticket.generation
		edge.erase("ticket")
	return {"format":FORMAT,"battle":entry.battle,"branch":entry.branch,"point":point,
		"bundle":{"id":entry._bundle.id,"version":entry.release_id()},"protocol":entry._bundle.protocol,
		"jobs":jobs,"order":work.sequence,"latest":work._latest.duplicate(),"current":work.current.duplicate(),
		"tickets":tickets,"past":timing._past.duplicate(true),"holds":holds,
		"active":_batch(entry.active_batch(),jobs),"pending":pending,"late":timing._late.duplicate(true),
		"interrupted":timing._interrupted.duplicate(true),"capacity":timing._capacity.capture(),
		"faults":timing.faults.duplicate(true),"fault_run":timing._fault_run if timing._fault_run!="" else entry.run,"fault":timing._fault,"effective":timing._effective_fault,"reported":timing._fault_reported,
		"pressure":timing._pressure,"records":timing.records.duplicate(true),"receipt":timing._receipt.duplicate()}

func restore(state: Dictionary) -> bool:
	var entry = _entry.get_ref()
	if state.get("format")!=FORMAT or state.get("battle")!=entry.battle or state.get("branch")!=entry.source_branch or state.get("point")!=entry.queue.stamp(): return false
	_frozen = state.duplicate(true)
	entry._work.now = state.point.at
	if state.has("origin"):
		return state=={"format":FORMAT,"origin":"no_prior_inference","battle":entry.battle,"branch":entry.source_branch,"point":entry.queue.stamp()}
	if state.get("protocol")!=1 or not state.get("bundle") is Dictionary or not state.bundle.has_all(["id","version"]): return false
	for key in ["jobs","latest","current","tickets","past","holds","active","late","interrupted","capacity","receipt"]:
		if not state.get(key) is Dictionary: return false
	if not state.get("pending") is Array or not state.get("records") is Array or not state.get("faults") is Array: return false
	if not state.has_all(["order","fault","fault_run","effective","reported","pressure"]): return false
	return state.capacity.has_all(["side","actor","recent","last","turn"])

func proof(state: Dictionary) -> Dictionary:
	if state.has("error"): return state
	_proof = state
	return summary(state)

func _tickets(state: Dictionary, cut: Dictionary) -> bool:
	var entry = _entry.get_ref()
	var timing = entry._timeline
	var pending: Dictionary = timing._channel.pending_work()
	var claims: Dictionary = state.get("past",{}).duplicate(true)
	var outstanding: Dictionary = state.get("tickets",{})
	if pending.size()!=outstanding.size(): return false
	for id in claims:
		var closed: Dictionary = timing._channel.result(id)
		var last: Dictionary = claims[id]
		if last.at>cut.at or last.status not in ["cancelled","due"] or closed.get("status")!=last.status or closed.get("at")!=last.at or closed.generation!=last.generation: return false
	var expected := {}
	for job in state.get("jobs",{}).values():
		if job.state in Work.FINAL: continue
		var edge := Capacity.deadline(job)
		if edge.at<=cut.at or not job.has("end") or expected.has(job.end): return false
		expected[job.end] = ["expiry",job.key,edge.at]
	for row in state.get("holds",{}).values():
		if not row.get("result") is Dictionary or not row.get("index") is int or row.index<0 or row.index>=row.width: return false
		if row.result.get("row")!=row.index or row.eligible<=cut.at or row.remaining!=row.eligible-cut.at: return false
		if not row.result.get("count") is int or row.result.count<0 or row.get("consumed")!=(row.result.count>0): return false
		var job: Dictionary = state.jobs.get(row.key,{})
		if job.is_empty() or row.result.attempt!=job.attempt or row.result.segment!=job.segment: return false
		if not row.get("sent") is int or row.sent!=job.get("dispatched") or row.entered!=job.entered: return false
		if not row.get("late") is bool or not row.get("elapsed") is int or row.elapsed<0: return false
		if row.eligible!=maxi(row.arrival,row.sent+row.elapsed) or row.get("proved",false): return false
		if row.id!=JSON.stringify([row.result.attempt,int(row.result.segment),row.index]): return false
	var triggers := {}
	var timeouts := {}
	var fault_count := 0
	for id in outstanding:
		var edge: Dictionary = outstanding[id]
		var actual: Dictionary = pending.get(id,{})
		if claims.has(id) or actual.get("generation")!=edge.generation or actual.due!=edge.at or actual.start>cut.at or actual.continuous: return false
		if actual.data!={"kind":edge.kind}: return false
		var triggered: bool = edge.kind in ["returned","consumed"]
		if actual.condition!=(edge.kind if triggered else "") or actual.get("trigger","")!=(id if triggered else ""): return false
		match edge.kind:
			"expiry":
				if expected.get(id)!=["expiry",edge.subject,edge.at]: return false
				expected.erase(id)
			"returned","consumed":
				var row: Dictionary = state.holds.get(edge.subject,{})
				if row.get("eligible")!=edge.at or (edge.kind=="consumed" and not row.consumed): return false
				var key := JSON.stringify([edge.subject,edge.kind])
				if triggers.has(key): return false
				triggers[key] = true
			"timeout":
				if timeouts.has(edge.subject): return false
				timeouts[edge.subject] = {"id":id,"at":edge.at}
			"fault":
				if edge.subject!=state.fault or state.effective!="": return false
				fault_count += 1
			_: return false
		claims[id] = {"generation":edge.generation,"at":edge.at,"payload":actual.data}
	for row in state.get("holds",{}).values():
		if not triggers.has(JSON.stringify([row.id,"returned"])) or row.consumed!=triggers.has(JSON.stringify([row.id,"consumed"])): return false
	for batch in state.get("pending",[])+[state.get("active",{}),state.get("interrupted",{})]+state.get("late",{}).values():
		if batch.is_empty() or not batch.get("sent",false): continue
		if timeouts.get(batch.id)!={"id":batch.timeout,"at":batch.limit}: return false
		timeouts.erase(batch.id)
	if fault_count!=int(state.get("reported",false) and state.get("effective","")==""): return false
	return timeouts.is_empty() and expected.is_empty() and entry.queue.matches_work("X3",claims)

func _corresponds(state: Dictionary, inputs: Dictionary, cut: Dictionary) -> bool:
	var offered: Dictionary = inputs.B1.device.duplicate(true)
	var claims: Dictionary = inputs.B3.processing.claims.duplicate(true)
	var used: Dictionary = inputs.B3.processing.inputs.duplicate(true)
	var log := {}
	var origins := {}
	for event in state.get("records",[]):
		if event.input_status=="pending_evidence": continue
		if origins.get(event.attempt,[event.run,event.branch])!=[event.run,event.branch]: return false
		origins[event.attempt] = [event.run,event.branch]
		var segments: Dictionary = log.get_or_add(event.attempt,{})
		if segments.has(event.segment): return false
		segments[event.segment] = {"state":event.input_status,"offset":event.get("offset",0),
			"count":event.get("count",0),"refs":event.get("refs",[])}
	var active := {}
	var rows := {}
	var inbound: Array = state.get("pending",[])
	for position in range(inbound.size()+1):
		var arrived := position<inbound.size()
		var batch: Dictionary = inbound[position] if arrived else state.get("active",{})
		if not arrived and batch.is_empty(): continue
		if batch.get("sent")!=true or arrived!=batch.has("event") or not batch.get("at") is int: return false
		if not batch.get("rows") is Array or batch.rows.is_empty() or not batch.has_all(["keys_order","model","charges","run","branch"]): return false
		if batch.rows.size()!=batch.keys_order.size() or batch.charges.size()!=batch.rows.size(): return false
		if arrived:
			if not batch.event is Dictionary: return false
			var event: Dictionary = batch.event
			if event.get("run")!=batch.run or event.get("batch")!=batch.id or event.get("model")!=batch.model: return false
			if not event.get("rows") is Array or event.rows.size()!=batch.rows.size() or not event.get("shortfall") is bool: return false
			if typeof(event.get("elapsed")) not in [TYPE_INT,TYPE_FLOAT] or event.elapsed<0 or int(event.elapsed)!=event.elapsed: return false
		for i in batch.rows.size():
			var key: String = batch.keys_order[i]
			var job: Dictionary = state.jobs.get(key,{})
			if job.is_empty() or rows.has(key) or job.get("attempt")!=batch.rows[i].attempt or job.segment!=batch.rows[i].segment or batch.rows[i].row!=i: return false
			if job.state!="inflight" and job.state not in Work.FINAL: return false
			if job.get("dispatched")!=batch.at or batch.at<job.entered: return false
			if job.kind!=batch.model or (arrived and not batch.event.rows[i] is Dictionary): return false
			var charge: Dictionary = batch.charges[i]
			if charge.get("side")!=job.grant.side or charge.get("bytes")!=job.bytes or charge.get("continued")!=(job.segment>0): return false
			if not charge.has("actor") or charge.get("queued_at")!=job.get("queued_at",job.entered): return false
			if job.state not in Work.FINAL and charge.actor!=job.q.actor: return false
			if job.has("input") and (job.input.run!=batch.run or job.input.branch!=batch.branch): return false
			if not _allowed(job,batch.rows[i],batch.event.rows[i] if batch.has("event") else {}): return false
			if arrived:
				var answer: Dictionary = batch.event.rows[i]
				if answer.get("attempt")!=job.attempt or answer.get("segment")!=job.segment or answer.get("row")!=i: return false
				if not Continuity.payable(job,answer,log.get(job.attempt,{}),batch.at+int(batch.event.elapsed)>batch.limit): return false
			rows[key] = true
	for row in state.get("holds",{}).values():
		if rows.has(row.key) or not state.jobs.has(row.key): return false
		var held: Dictionary = state.jobs[row.key]
		# A late row can remain payable after the watchdog delivered its
		# failure. No other ready decision may also own an arriving row.
		if held.state!="inflight" and held.state not in Work.FINAL:
			if not row.late or held.state!="ready" or held.get("failure")!="device_timeout": return false
		if held.has("input") and (held.input.run!=row.run or held.input.branch!=row.branch): return false
		if not _allowed(held,row,row.result): return false
		if not Continuity.payable(held,row.result,log.get(held.attempt,{}),row.late): return false
		rows[row.key] = true
	for key in state.get("jobs",{}):
		var job: Dictionary = state.jobs[key]
		if job.key!=key or job.attempt=="" or job.order>state.order: return false
		if not job.has("purpose") and not Continuity.valid_input(job,rows.has(key)): return false
		for attempt in job.get("registered",{}):
			var allowed: Dictionary = job.registered[attempt]
			if allowed.get("attempt")!=attempt or allowed.get("package")!=job.q.package or allowed.get("generation")!=job.q.generation: return false
			if not job.has("purpose"):
				if allowed.get("operation")!="" or allowed.get("claim")!="": return false
				if job.state not in Work.FINAL and (allowed.get("actor")!=job.q.actor or allowed.get("version")!=job.q.version): return false
			var actual: Dictionary = used.get(attempt,{})
			if actual.get("package")!=allowed.package or actual.proof!=allowed.proof or actual.claim!=allowed.claim or actual.version!=allowed.version: return false
			if actual.actor!=allowed.actor or actual.run!=allowed.run or actual.operation!=allowed.operation or actual.generation!=allowed.generation: return false
			if origins.has(attempt) and origins[attempt]!=[allowed.run,allowed.branch]: return false
			if actual.segments!=log.get(attempt,{}): return false
			if attempt==job.attempt and actual.receipt!=job.get("input_receipt",""): return false
			used.erase(attempt)
		if job.has("purpose") and not _account(job,offered,claims): return false
		if not Continuity.valid_job(job): return false
		if job.keep and not job.has("purpose"):
			var witness := Continuity.address(job.q)
			witness.role = job.owner
			witness.entered = job.get("entered")
			if job.until!=job.scope.until or not _entry.get_ref().take("B3.decision_basis",[cut,witness,job.scope,job.grant.until]): return false
		if job.state in Work.FINAL: continue
		if job.state not in ["inflight","queued","ready"] or active.has(job.thread): return false
		if job.state=="inflight" and not rows.has(key) and key not in state.interrupted.get("keys_order",[]): return false
		active[job.thread] = key
		if not job.has("purpose") and state.latest.get(job.thread)!=key: return false
	for row in offered.values():
		if row.cursor!="": return false
	return used.is_empty() and claims.is_empty() and active==state.get("current",{})

func reconcile(inputs: Dictionary, cut: Dictionary) -> String:
	var state := _proof
	_proof = {}
	if state.get("point")!={"seq":cut.seq,"at":cut.at}: return "wrong_inference_point"
	if not _tickets(state,cut): return "inference_ticket_mismatch"
	if not _corresponds(state,inputs,cut): return "inference_owner_mismatch"
	return ""

func resume() -> void:
	var entry = _entry.get_ref()
	if _frozen.is_empty() or _resuming or not entry.authorized(): return
	_resuming = true
	var data := _frozen
	_frozen = {}
	if not data.has("origin"):
		_rebind(entry,data)
	_resuming = false
	for job in entry._work.jobs.values():
		if not job.noticed: entry._work.notify(job)

func _rebind(entry, data: Dictionary) -> void:
	var work = entry._work
	var timing = entry._timeline
	work.jobs = data.jobs
	work.sequence = data.order
	work.current = data.current
	work._latest = data.latest
	work.now = data.point.at
	timing._past = data.past
	timing.records = data.records
	timing._receipt = data.receipt
	timing._holds = data.holds
	timing._pending = data.pending
	timing._late = data.late
	timing._interrupted = data.interrupted
	timing._capacity.restore(data.capacity)
	timing.faults = data.faults
	# Physical admission belongs to the newly prepared instance. Only an
	# unresolved old boundary is still owed by the restored simulation.
	if data.effective=="":
		timing._fault = data.fault
		if data.fault!="": timing._fault_run = data.fault_run
		timing._fault_reported = data.reported
		timing._pressure = data.pressure
	for id in data.tickets:
		var edge: Dictionary = data.tickets[id]
		edge.ticket = {"run":entry.run,"owner":"X3","generation":edge.generation,"id":id}
		timing._outstanding[id] = edge
	for batch in timing._pending:
		batch.event.arrival = 0
		batch.event.memory = {"shortfall":true} if batch.event.shortfall else {}
	var interrupted: Dictionary = data.active
	if not interrupted.is_empty() and timing._fault!="":
		# A known failure on a paused device closes its original rows at the
		# pending fault boundary. Never replace those rows with another try.
		timing._interrupted = interrupted
		interrupted = {}
	if not interrupted.is_empty():
		timing._cancel(interrupted.timeout)
		for key in interrupted.keys_order:
			timing._failure(work.jobs[key],"instance_replaced",true,work.now,false,interrupted)
	for key in data.current.values():
		var job: Dictionary = work.jobs[key]
		var q: Dictionary = job.q
		var was_running: bool = key in interrupted.get("keys_order",[])
		var unsent: bool = job.state=="queued" and job.has("input") and key not in data.interrupted.get("keys_order",[])
		if unsent: timing._failure(job,"instance_replaced",false,work.now)
		if job.has("purpose"): work._optional[q.operation] = key
		if job.get("purpose")=="process":
			entry.take("B1.finish_processing",[q.operation,job.cursor,job.identity])
			job.revoked = true
		if job.get("purpose")=="organize":
			var renewed: Dictionary = work.materials.memory(job,"claim_state",{"prior_run":job.claim_run,"at":job.claimed_at})
			if renewed.get("status")=="claimed":
				job.claim_history.append({"claim":job.claim,"run":job.claim_run})
				job.claim_run = entry.run
				job.claim = renewed.claim
				job.scope.claim = renewed.claim
			else:
				var closed: Dictionary = entry.take("B3.finish_processing",[{"actor":q.actor,"operation":q.operation,"claim":job.claim,
					"package":q.package,"reason":"expired","prior_run":job.claim_run}])
				job.conclusion = closed.get("status","")
				job.revoked = true
		job.branch = entry.branch
		job.run = entry.run
		job.noticed = false
		if job.get("revoked",false) or not job.keep or work._context(job,"resume").is_empty():
			work.close_job(job,"lost")
			continue
		if was_running or unsent:
			work.restart_attempt(job)
		elif job.state=="inflight":
			# The saved row still owes effective time. Only a later demand
			# for another segment can require rebuilding a private cache.
			job.rebuild = true

