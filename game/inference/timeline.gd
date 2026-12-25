extends RefCounted
## J03–J05. The agenda carries opaque ticket IDs, never prompts or intent.
const Work = preload("work.gd")
const Capacity = preload("capacity.gd")
const Id = preload("../runtime/vault.gd")
var _owner: WeakRef
var _channel
var _work
var _limits: Dictionary
var _capacity
var _due := []
var _outstanding := {}
var _past := {}
var _holds := {}
var _pending := []
var _receipt := {}
var _ending := {}
var _devices := {}
var _fatal := ""
var _interrupted := {}
var _late := {}
var _ignored := 0
var records := []
var faults := []

func _init(entry, work, bundle: Dictionary) -> void:
	_owner = weakref(entry)
	_work = work
	_limits = bundle.limits
	_capacity = Capacity.new(bundle)
	_channel = entry.queue.bind("X3",self)

func _ticket(kind: String, subject: String, at := -1) -> String:
	var id := Id.identity()
	var task := {"kind":kind}
	var result: Dictionary
	if at < 0: result = _channel.await_result(id,0,kind,task)
	else: result = _channel.plan(id,0,at,task)
	if result.get("status") != "scheduled": return ""
	_outstanding[id] = {"ticket":result,"kind":kind,"subject":subject,"at":at}
	return id

func _cancel(id: String) -> void:
	if not _outstanding.has(id): return
	var token: Dictionary = _outstanding[id].ticket
	if _channel.cancel(token)!="cancelled": return
	_past[id] = {"generation":token.generation,"at":_work.now,"status":"cancelled"}
	_outstanding.erase(id)

func spare_capacity(bytes: int, worst_us: int) -> bool:
	var entry = _owner.get_ref()
	if not entry.can_dispatch() or _fatal!="" or not _late.is_empty() or not entry._batches.is_empty() or not entry.optional_room(): return false
	if bytes <= 0 or bytes > entry.space() or worst_us <= 0 or worst_us > _limits.segment_us: return false
	for key in _work.current.values():
		if _work.jobs[key].state in ["queued","inflight"]: return false
	return true

func admit(job: Dictionary) -> String:
	if _fatal!="": return "backend_unavailable"
	var edge := Capacity.deadline(job)
	job.end = _ticket("expiry",job.key,edge.at)
	return "" if job.end != "" else "deadline_unavailable"

func dropped(job: Dictionary) -> void:
	if job.has("terminal"):
		_cancel(job.terminal.ticket)
		job.erase("terminal")
	if job.state=="queued" and job.has("input") and job.get("segment_sent",-1)!=job.segment and not job.get("unissued_closed",false):
		_failure(job,"cancelled",false,_work.now)
	_cancel(job.get("end",""))
	_ending.erase(job.key)
	for batch in _pending:
		var index: int = batch.keys_order.find(job.key)
		if index >= 0:
			batch.rows[index].erase("input")
			_redact(batch.event.rows[index])
	for row in _holds.values():
		if row.key == job.key:
			row.erase("input")
			_redact(row.result)

static func _redact(result: Dictionary) -> void:
	result.count = result.get("count",result.get("consumed",[]).size())
	for field in ["raw","parsed","consumed","generated","sealed"]:
		result.erase(field)

func restrict(job: Dictionary) -> void:
	for item in records:
		if item.attempt!=job.attempt and not job.get("registered",{}).has(item.attempt): continue
		for k in ["input","tokens","generated","parsed","raw","options","answer"]: item.erase(k)
		item.gap="no_retention_grant"

func _failure(job: Dictionary, reason: String, sent: bool, at: int, inbound := false, origin := {}) -> void:
	var failure := {"attempt":job.attempt,"segment":job.segment,"model":job.kind,
		"run":origin.get("run",job.get("input",{}).get("run",job.run)),
		"branch":origin.get("branch",job.get("input",{}).get("branch",job.branch)),"status":reason,"entered":job.entered,"at":at,
		"input_status":"unknown" if sent else "not_sent","sent":job.get("dispatched",-1) if sent else -1,
		"release":_owner.get_ref().release_id()}
	if inbound: failure.input_status = "pending_evidence"
	elif not _work.materials.record(job,{},failure): failure.gap = "receipt_conflict"
	if sent:
		failure.batch=origin.get("id","")
		failure.row=origin.get("keys_order",[]).find(job.key)
		failure.length=job.get("length",0)
		failure.elapsed=-1
		failure.allocation=job.get("allocation","unknown")
	for field in ["lane","precision","graph","parallel"]:
		if origin.has(field): failure[field]=origin[field]
	if not sent: job.unissued_closed=true
	records.append(failure)

func prepare(_job: Dictionary, at: int) -> Dictionary:
	return {"result":{"status":"due","at":at}}

func settled(job: Dictionary, _reply: Dictionary) -> void:
	if not _outstanding.has(job.id): return
	_past[job.id] = {"generation":job.generation,"at":job.due,"status":"due"}
	_outstanding[job.id].ticket_id=job.id
	_due.append(_outstanding[job.id])
	_outstanding.erase(job.id)

func _fail_batch(batch: Dictionary, reason: String, at: int) -> void:
	if batch.is_empty(): return
	for key in batch.keys_order:
		var job: Dictionary = _work.jobs[key]
		_failure(job,reason,batch.sent,at,batch.get("arrived",false),batch)
		if job.state in ["queued","inflight"]:
			job.failure = reason

func caught_up(instance: String, at: int, sample: int) -> void:
	var entry = _owner.get_ref()
	if _fatal!="" or instance!=entry.run or not entry.authorized() or _work.now!=at or not entry.can_dispatch(): return
	entry.allocate(_capacity,sample)

func watch(batch: Dictionary) -> void:
	batch.limit=batch.at+int(_limits.device_timeout_us)
	batch.timeout=_ticket("timeout",batch.id,batch.limit)
	if batch.timeout=="": _fatal="missing_watchdog"

func terminal(job: Dictionary, reason: String, sample := -1) -> void:
	if job.has("terminal") or job.state in Work.FINAL or (job.state=="ready" and not job.get("lost_on_resume",false)): return
	var at: int=_work.now+(maxi(0,Time.get_ticks_usec()-sample) if sample>=0 else 0)
	var id := _supply(job.key,"terminal",at)
	if id=="": return
	job.terminal={"ticket":id,"reason":reason,"at":at,"attempt":job.attempt,"segment":job.segment}

func send_failed(keys: Array, reason: String, sample: int) -> void:
	for key in keys:
		var job: Dictionary=_work.jobs[key]
		if job.state!="queued" or job.has("terminal"): continue
		if reason=="transfer_timeout" and job.segment==0 and job.get("retries",0)<_limits.unsent_retries and not _work._context(job,"recheck").is_empty():
			_failure(job,reason,false,_work.now)
			job.retries=job.get("retries",0)+1
			_work.restart_attempt(job)
		else: terminal(job,reason,sample)

func _stage(event: Dictionary) -> void:
	var entry=_owner.get_ref()
	if event.kind!="inferred":
		var status: String=entry._prep.accept(event)
		if status!="obsolete" and event.has("elapsed"):
			_capacity.prepared(int(event.elapsed),entry._prep.slot.parallel)
		if status not in ["","obsolete"]: entry._prep.slot.failure=status
		return
	var batch: Dictionary=entry.receive(event)
	if batch.has("error"):
		if batch.error=="obsolete": _ignored+=1
		else: _note(event.lane,batch.error)
		return
	for i in batch.keys_order.size():
		if _work.jobs[batch.keys_order[i]].state!="inflight":
			batch.rows[i].erase("input")
			_redact(batch.event.rows[i])
	batch.paused=batch.get("paused",false) or entry.stage=="paused"
	_pending.append(batch)

func _note(path: String, reason: String) -> void:
	var entry=_owner.get_ref()
	var id := JSON.stringify([entry.run,path])
	if not _devices.has(id):
		_devices[id]={"run":entry.run,"lane":path,"source":entry._host.generation(path),"reason":reason,"ticket":"","effective":false}

func collect() -> void:
	var entry = _owner.get_ref()
	var input: Dictionary = entry.read_device()
	_ignored += input.get("ignored",0)
	for event in input.events: _stage(event)
	for path in input.faults: _note(path,input.faults[path])

func ingress() -> Callable:
	return _accept

func _accept(instance: String, start: int, end: int, cutoff: int) -> void:
	collect()
	var sealed := _pending
	_pending = []
	var entry = _owner.get_ref()
	if instance != entry.run or not entry.authorized(): return
	for batch in sealed:
		var event: Dictionary = batch.event
		var arrived := maxi(start,end-maxi(0,cutoff-int(event.arrival)))
		var elapsed := maxi(0,int(event.elapsed))
		var eligible := maxi(arrived,batch.at+elapsed)
		_capacity.account(batch,elapsed,arrived,batch.run==instance)
		var late: bool = eligible > batch.at + int(_limits.device_timeout_us)
		if late: _late[batch.id] = {"precision":batch.precision,"graph":batch.graph,"parallel":batch.parallel,"lane":batch.lane,"generation":batch.generation,"run":batch.run,"branch":batch.branch,"id":batch.id,"timeout":batch.timeout,"limit":batch.limit,"sent":true,"arrived":true,"keys_order":batch.keys_order}
		else: _cancel(batch.timeout)
		if event.get("memory",{}).has("shortfall"):
			faults.append({"run":batch.run,"lane":batch.lane,"at":arrived,"reason":"memory_shortfall"})
		for i in batch.rows.size():
			var job: Dictionary = _work.jobs[batch.keys_order[i]]
			var result: Dictionary = event.rows[i]
			var id := JSON.stringify([result.attempt,int(result.segment),i])
			if _holds.has(id) or _receipt.has(id): continue
			result.count = result.get("count",result.get("consumed",[]).size())
			var consumed: bool = result.count > 0
			var row := {"key":job.key,"id":id,"entered":job.entered,"sent":batch.at,
				"run":batch.run,"branch":batch.branch,"queued_at":batch.charges[i].queued_at,
				"arrival":arrived,"eligible":eligible,"elapsed":elapsed,"batch":batch.id,"index":i,
				"lane":batch.lane,"precision":batch.precision,"graph":batch.graph,"parallel":batch.parallel,
				"allocation":job.get("allocation","unknown"),"length":int(result.get("length",job.get("length",0))),"result":result,"consumed":consumed,"late":late,"width":batch.rows.size(),"paused":batch.get("paused",false)}
			if job.state == "inflight" and batch.rows[i].has("input"): row.input = batch.rows[i].input
			_holds[id] = row
			if consumed: _supply(id,"consumed",eligible)
			_supply(id,"returned",eligible)
	for id in _devices:
		var loss: Dictionary=_devices[id]
		if loss.effective or loss.ticket!="": continue
		if loss.run==instance: _interrupt(loss)
		loss.ticket=_ticket("fault",loss.reason,end)
		if loss.ticket=="": _fatal="missing_fault_ticket"

func _interrupt(loss: Dictionary) -> void:
	var entry=_owner.get_ref()
	for path in entry._batches.keys():
		if loss.lane!="gpu" and path!=loss.lane: continue
		var batch: Dictionary=entry._batches[path]
		if batch.sent:
			var failed := {"loss":JSON.stringify([loss.run,loss.lane]),"sent":true}
			for field in ["id","lane","generation","keys_order","run","branch","timeout","limit","at","graph","precision","parallel"]:
				failed[field]=batch[field]
			_interrupted[batch.id]=failed
			entry._batches.erase(path)
		else: entry.abort(path)
	entry.isolate(loss.lane,loss.reason,loss.source)

func _disable(id: String, at: int) -> void:
	var loss: Dictionary=_devices[id]
	if loss.effective: return
	loss.effective=true
	faults.append({"run":loss.run,"lane":loss.lane,"at":at,"reason":loss.reason})
	for key in _interrupted.keys():
		var batch: Dictionary=_interrupted[key]
		if batch.loss!=id: continue
		_cancel(batch.timeout)
		_fail_batch(batch,loss.reason,at)
		_interrupted.erase(key)
	if loss.run!=_owner.get_ref().run: return
	for key in _work.current.values():
		var job: Dictionary=_work.jobs[key]
		if job.state=="queued" and not job.has("terminal") and (loss.lane=="gpu" or job.get("route")==loss.lane):
			terminal(job,loss.reason)

func _timeout(id: String, at: int) -> void:
	var entry=_owner.get_ref()
	var batch: Dictionary=_late.get(id,_interrupted.get(id,{}))
	for path in entry._batches:
		if entry._batches[path].id==id: batch=entry._batches[path]
	if batch.is_empty(): return
	_late.erase(id)
	_interrupted.erase(id)
	if entry._batches.get(batch.lane,{}).get("id")==id: entry._batches.erase(batch.lane)
	_fail_batch(batch,"device_timeout",at)
	if batch.run!=entry.run or entry._host.generation(batch.lane)!=batch.generation: return
	_note(batch.lane,"device_timeout")
	var device := JSON.stringify([batch.run,batch.lane])
	var loss: Dictionary=_devices[device]
	_cancel(loss.ticket)
	_interrupt(loss)
	_disable(device,at)

func _supply(id: String, kind: String, at: int) -> String:
	var key := _ticket(kind,id)
	if key == "":
		_fatal = "missing_result_ticket"
		return ""
	var status: String = _channel.supply(_outstanding[key].ticket,kind,key,at)
	_outstanding[key].at = at
	if status not in ["accepted","duplicate"]:
		_cancel(key)
		_fatal = "unavailable_result_ticket"
		return ""
	return key

func _finish(id: String, at: int) -> void:
	if not _holds.has(id): return
	var row: Dictionary = _holds[id]
	var job: Dictionary = _work.jobs[row.key]
	var result: Dictionary = row.result
	var evidence := {"attempt":result.attempt,"segment":int(result.segment),"row":row.index,
		"batch":row.batch,"entered":row.entered,"sent":row.sent,"arrived":row.arrival,
		"elapsed":row.elapsed,"eligible":row.eligible,"at":at,"status":result.status,
		"consumed":row.get("proved",false),"count":result.count,
		"input_status":"unknown" if result.get("unknown",false) else ("proved" if row.get("proved",false) else "not_consumed"),
		"offset":int(result.get("offset",0)),"run":row.run,"branch":row.branch,
		"model":job.kind,"release":_owner.get_ref().release_id(),"reuse":false,
		"prior_attempt":job.get("prior_attempt","")}
	for field in ["lane","graph","precision","parallel","length"]: evidence[field]=row[field]
	evidence.allocation=row.get("allocation","unknown")
	if result.has("reason"): evidence.reason = result.reason
	evidence.queued = maxi(0,row.sent-row.queued_at)
	evidence.batch_size = row.width
	evidence.remaining = maxi(0,row.eligible-at)
	evidence.paused_overlap = row.get("paused",false)
	if Work.detail(job) and job.state not in _work.FINAL:
		evidence.tokens = result.get("consumed",[]).duplicate()
		evidence.input = row.get("input",{}).duplicate(true)
		evidence.options = job.q.get("options",[]).duplicate(true)
		if result.has("generated"): evidence.generated = result.generated
		if result.has("raw"): evidence.raw = result.raw
		if result.has("parsed"): evidence.parsed = result.parsed
	else: evidence.gap = "no_retention_grant"
	if not _work.materials.record(job,result,evidence):
		evidence.gap = "receipt_conflict"
		result.status = "failed"
		result.reason = "receipt_conflict"
	_receipt[id] = records.size()
	records.append(evidence)
	_holds.erase(id)
	if job.state != "inflight" or row.late: return
	if result.status=="segment" and not _owner.get_ref().can_dispatch():
		result.status="failed"
		result.reason="required_models_unavailable"
	_work.deliver(job,result)
	if Work.detail(job) and job.state=="ready": evidence.answer = job.answer.duplicate(true)
	if job.get("rebuild",false) and job.state=="queued": _work.restart_attempt(job)
	if job.has("purpose"):
		evidence.purpose = job.purpose
		evidence.adopted = job.get("adopted",false)
		evidence.output = job.get("output_ref","")

func after_settlement(cut: Dictionary, serial: int) -> String:
	var entry = _owner.get_ref()
	if not entry.authorized(): return ""
	var due := _due
	_due = []
	for edge in due:
		match edge.kind:
			"expiry":
				var job: Dictionary = _work.jobs[edge.subject]
				if job.state in _work.FINAL: continue
				if Capacity.deadline(job).inclusive: _ending[job.key] = serial
				else: _work.close_job(job,"expired")
			"consumed":
				if _holds.has(edge.subject): _holds[edge.subject].proved = true
			"timeout": _timeout(edge.subject,cut.at)
	_work.review_active()
	for edge in due:
		if edge.kind=="fault":
			for id in _devices:
				if _devices[id].ticket==edge.ticket_id: _disable(id,cut.at)
		if edge.kind=="terminal":
			var job: Dictionary=_work.jobs[edge.subject]
			var cause: Dictionary=job.get("terminal",{})
			if cause.get("ticket")!=edge.ticket_id or cause.attempt!=job.attempt or cause.segment!=job.segment: continue
			job.erase("terminal")
			if job.get("lost_on_resume",false):
				_work.close_job(job,"lost")
				continue
			_failure(job,cause.reason,false,cut.at)
			job.failure=cause.reason
	for key in _work.current.values():
		var job: Dictionary = _work.jobs[key]
		if job.has("failure"):
			if job.state not in ["queued","inflight"]: continue
			job.state = "inflight"
			_work.deliver(job,{"status":"failed","reason":job.failure,"attempt":job.attempt,"segment":job.segment})
	for edge in due:
		if edge.kind == "returned": _finish(edge.subject,cut.at)
	for key in _ending.keys():
		var job: Dictionary = _work.jobs[key]
		if job.state == "ready" and _ending[key] == serial and job.noticed:
			entry.queue.request_round()
		else:
			_work.close_job(job,"expired")
	return _fatal
