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
var _fault := ""
var _fault_run := ""
var _effective_fault := ""
var _interrupted := {}
var _late := {}
var _pressure := false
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
	if not entry.can_dispatch() or _pressure or _fault != "" or not _late.is_empty() or not entry.active_batch().is_empty(): return false
	if bytes <= 0 or bytes > entry.space() or worst_us <= 0 or worst_us > _limits.segment_us: return false
	for key in _work.current.values():
		if _work.jobs[key].state in ["queued","inflight"]: return false
	return true

func admit(job: Dictionary) -> String:
	if not _fault.is_empty() or _pressure: return "backend_unavailable"
	var edge := Capacity.deadline(job)
	job.end = _ticket("expiry",job.key,edge.at)
	return "" if job.end != "" else "deadline_unavailable"

func dropped(job: Dictionary) -> void:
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

func _failure(job: Dictionary, reason: String, sent: bool, at: int, inbound := false, origin := {}) -> void:
	var failure := {"attempt":job.attempt,"segment":job.segment,"model":job.kind,
		"run":origin.get("run",job.get("input",{}).get("run",job.run)),
		"branch":origin.get("branch",job.get("input",{}).get("branch",job.branch)),"status":reason,"entered":job.entered,"at":at,
		"input_status":"unknown" if sent else "not_sent","sent":job.get("dispatched",-1) if sent else -1,
		"release":_owner.get_ref().release_id()}
	if inbound: failure.input_status = "pending_evidence"
	elif not _work.materials.record(job,{},failure): failure.gap = "receipt_conflict"
	records.append(failure)

func prepare(_job: Dictionary, at: int) -> Dictionary:
	return {"result":{"status":"due","at":at}}

func settled(job: Dictionary, _reply: Dictionary) -> void:
	if not _outstanding.has(job.id): return
	_past[job.id] = {"generation":job.generation,"at":job.due,"status":"due"}
	_due.append(_outstanding[job.id])
	_outstanding.erase(job.id)

func _fail_batch(batch: Dictionary, reason: String, at: int) -> void:
	if batch.is_empty(): return
	for key in batch.keys_order:
		var job: Dictionary = _work.jobs[key]
		_failure(job,reason,batch.sent,at,batch.get("arrived",false),batch)
		if job.state in ["queued","inflight"]:
			job.failure = reason

func _send_failed(keys: Array, reason: String) -> void:
	for key in keys:
		var job: Dictionary = _work.jobs[key]
		if job.state != "queued": continue
		_failure(job,reason,false,_work.now)
		if reason == "transfer_timeout" and job.segment == 0 and job.get("retries",0) < _limits.unsent_retries:
			job.retries = job.get("retries",0)+1
			_work.restart_attempt(job)
			continue
		job.state = "inflight"
		_work.deliver(job,{"status":"failed","reason":reason,"attempt":job.attempt,"segment":job.segment})

func caught_up(instance: String, at: int, sample: int) -> void:
	var entry = _owner.get_ref()
	if instance != entry.run or not entry.authorized() or _work.now != at: return
	if not _late.is_empty() or not _fault.is_empty() or not entry.can_dispatch(): return
	var batch: Dictionary = entry.active_batch()
	if batch.get("sent",false): return
	var keys: Array
	if not batch.is_empty():
		keys = batch.keys_order
		if Time.get_ticks_usec() - batch.start >= int(_limits.device_timeout_us):
			entry.cancel_transfer()
			_send_failed(keys,"transfer_timeout")
			return
	else:
		keys = _capacity.select(_work,at,entry.space())
		if not _capacity.refused.is_empty():
			_send_failed(_capacity.refused,"segment_limit")
			return
	if keys.is_empty(): return
	var status: String = entry.dispatch(keys,sample)
	if status in ["writing","busy","lost","obsolete","elapsed"]: return
	if status != "sent":
		_send_failed(keys,status)
		return
	batch = entry.active_batch()
	batch.at = at + maxi(0,batch.written-sample)
	batch.run = entry.run
	batch.branch = entry.branch
	batch.charges = []
	for key in keys:
		var job: Dictionary = _work.jobs[key]
		batch.charges.append({"actor":job.q.actor,"side":job.grant.side,"bytes":job.bytes,"continued":job.segment>0,"queued_at":job.get("queued_at",job.entered)})
		job.dispatched = batch.at
	batch.limit = batch.at+int(_limits.device_timeout_us)
	batch.timeout = _ticket("timeout",batch.id,batch.limit)
	if batch.timeout == "": _fault = "missing_watchdog"

func _stage(event: Dictionary) -> void:
	var entry = _owner.get_ref()
	var batch: Dictionary = entry.receive(event)
	if batch.has("error"):
		_ignored += 1
		return
	for i in batch.keys_order.size():
		if _work.jobs[batch.keys_order[i]].state != "inflight":
			batch.rows[i].erase("input")
			_redact(batch.event.rows[i])
	batch.paused = batch.get("paused",false) or entry.stage=="paused"
	_pending.append(batch)

func collect() -> void:
	var entry = _owner.get_ref()
	var input: Dictionary = entry.read_device()
	_ignored += input.get("ignored",0)
	for event in input.events: _stage(event)
	if input.has("error") and _fault == "": _fault = input.error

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
		_capacity.account(batch,elapsed,arrived)
		var late: bool = eligible > batch.at + int(_limits.device_timeout_us)
		if late: _late[batch.id] = {"run":batch.run,"branch":batch.branch,"id":batch.id,"timeout":batch.timeout,"limit":batch.limit,"sent":true,"arrived":true,"keys_order":batch.keys_order}
		else: _cancel(batch.timeout)
		if event.get("memory",{}).has("shortfall"):
			if batch.run==instance:
				_pressure = true
				_fault = "memory_shortfall"
				_fault_run = instance
			else:
				# The saved rows already carry the device rejection.
				faults.append({"run":batch.run,"at":arrived,"reason":"memory_shortfall"})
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
				"result":result,"consumed":consumed,"late":late,"width":batch.rows.size(),"paused":batch.get("paused",false)}
			if job.state == "inflight" and batch.rows[i].has("input"): row.input = batch.rows[i].input
			_holds[id] = row
			if consumed: _supply(id,"consumed",eligible)
			_supply(id,"returned",eligible)
	if _fault != "" and not _fault_reported:
		# Stop physical dispatch now. Gameplay learns of a fault only at its
		# own cut, after any earlier expiry, timeout or valid reply.
		if _fault_run=="": _fault_run = instance
		if _fault_run==instance:
			var failed: Dictionary = entry.active_batch()
			if not failed.is_empty():
				_interrupted = {"id":failed.id,"sent":failed.sent,"keys_order":failed.keys_order,"run":instance,"branch":entry.branch,
					"timeout":failed.get("timeout",""),"limit":failed.get("limit",-1)}
			entry.isolate(_fault)
		_fault_reported = _ticket("fault",_fault,end) != ""

var _fault_reported := false

func _disable(batch: Dictionary, reason: String, at: int) -> void:
	var instance: String = _owner.get_ref().run
	var origin: String = batch.get("run",_fault_run if _fault_run!="" else instance)
	if origin!=instance:
		faults.append({"run":origin,"at":at,"reason":reason})
		if not batch.is_empty():
			_cancel(batch.get("timeout",""))
			_fail_batch(batch,reason,at)
		if reason=="device_timeout":
			if _interrupted.get("id")==batch.get("id"): _interrupted = {}
			return
		if _fault_run==origin:
			_interrupted = {}
			_fault_run = ""
			_fault = ""
			_fault_reported = false
			_pressure = false
		return
	if _effective_fault != "": return
	_fault_reported = true
	_fault_run = instance
	_effective_fault = reason
	faults.append({"run":instance,"at":at,"reason":reason})
	_fault = reason
	if not batch.is_empty():
		_cancel(batch.get("timeout",""))
		_fail_batch(batch,reason,at)
	_interrupted = {}
	_owner.get_ref().isolate(reason)

func _supply(id: String, kind: String, at: int) -> void:
	var key := _ticket(kind,id)
	if key == "":
		_fault = "missing_result_ticket"
		return
	var status: String = _channel.supply(_outstanding[key].ticket,kind,key,at)
	_outstanding[key].at = at
	if status not in ["accepted","duplicate"]:
		_cancel(key)
		_fault = "unavailable_result_ticket"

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
	if result.status == "segment" and not _effective_fault.is_empty():
		result.status = "failed"
		result.reason = _effective_fault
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
			"timeout":
				var batch: Dictionary = entry.active_batch()
				if _late.has(edge.subject):
					_disable(_late[edge.subject],"device_timeout",cut.at)
					_late.erase(edge.subject)
				elif batch.get("id") == edge.subject:
					_disable(batch,"device_timeout",cut.at)
				elif _interrupted.get("id") == edge.subject:
					_disable(_interrupted,"device_timeout",cut.at)
	_work.review_active()
	for edge in due:
		if edge.kind == "fault": _disable(_interrupted,edge.subject,cut.at)
	for key in _work.current.values():
		var job: Dictionary = _work.jobs[key]
		if job.has("failure") or (_effective_fault!="" and job.state=="queued"):
			if job.state not in ["queued","inflight"]: continue
			job.state = "inflight"
			_work.deliver(job,{"status":"failed","reason":job.get("failure",_effective_fault),"attempt":job.attempt,"segment":job.segment})
	for edge in due:
		if edge.kind == "returned": _finish(edge.subject,cut.at)
	for key in _ending.keys():
		var job: Dictionary = _work.jobs[key]
		if job.state == "ready" and _ending[key] == serial and job.noticed:
			entry.queue.request_round()
		else:
			_work.close_job(job,"expired")
	return ""
