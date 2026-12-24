extends "../runtime/participant.gd"
## X3 owns its process lease. A prepared candidate has no dispatch authority.
const Checkpoint = preload("checkpoint.gd")
var _host = preload("local_process.gd").new()
var _bundle := {}
var _work
var _timeline
var _batch := {}
var _selected := false
var _local_ready := false
var _permission_epoch := 0
var _permissions := {}

func manifest() -> Dictionary:
	return {"id":"X3","version":2,"after":["G6","B1","B3"],"needs":["G6.model_bundle","B3.memory","B3.processing_events",
			"B3.decision_basis","B3.input_evidence","B3.finish_processing","B1.processing_events","B1.finish_processing",{"name":"B1.message","version":2}],
		"upgrade":{"prior":1,"call":Checkpoint.upgrade,"earlier":{"prior":0,"call":Checkpoint.prior}},
		"check":[{"source":"B1","version":1,"use":"device","fields":["device"]},
			{"source":"B3","version":1,"use":"processing","fields":["processing"]}],
		"projections":{"work":{"to":["C1","C3"],"version":2,"fields":["work"],"select":Checkpoint.projection}},
		"ingress":ingress,"caught_up":caught_up,"refresh":refresh,
		"authorize":authorize,"proof_for":["B3.memory","B1.message"],"committed":_commit,
		"give":{"organize":[["C1","C3"],organize,1,true],"remote_policy":[["G1","G2"],remote_policy],
			"choose":[["C3"],choose,2,true],"plan":[["C1"],plan,2,true],
			"withdraw":[["C1","C3"],withdraw,2,true],"reply":[["C1","C3"],reply,2,true]}}

func accepting() -> bool:
	return authorized() and parts.X3.open_for_requests()

func begin(_content: Dictionary, _storage) -> String:
	if restoring and previous.get("X3",{}).get("origin")=="no_prior_inference" and _import_origin!="absent": return "unproved_empty_inference"
	if startup_mode == "history": return ""
	var reference := {}
	if restoring:
		var fragment = previous.get("X3")
		if not fragment is Dictionary: return "missing_inference_checkpoint"
		if fragment.get("origin")!="no_prior_inference":
			if not fragment.get("bundle") is Dictionary or not fragment.bundle.has_all(["id","version"]): return "missing_original_bundle"
			reference = fragment.bundle
	_bundle = take("G6.model_bundle",[reference])
	if _bundle.has("error"): return _bundle.error
	return _host.acquire(run,_bundle)

func progress(_amount: int) -> String:
	if startup_mode == "history": return ""
	var outcome: String = _host.progress()
	_local_ready = outcome == ""
	return outcome

func mount(_content: Dictionary) -> String:
	if startup_mode=="history": _bundle = {"models":{},"limits":{}}
	_work = preload("work.gd").new(self,_bundle)
	queue.on_boundary(_work.clock)
	_timeline = preload("timeline.gd").new(self,_work,_bundle)
	parts.X3 = Checkpoint.new(self)
	# The common product switch moves the goals observer behind this barrier.
	queue.after_settlement(_settle,"results","D2.assign",true)
	return ""

func admission(job: Dictionary) -> String:
	return _timeline.admit(job)

func ingress() -> Callable:
	parts.X3.resume()
	_host.seal()
	return _timeline.ingress()

func caught_up(instance: String, at: int, sample: int) -> void:
	_timeline.caught_up(instance,at,sample)

func space() -> int:
	return _host.space()

func refresh() -> String:
	if _selected and stage == "paused": _timeline.collect()
	return ""

func _settle(cut: Dictionary, serial: int) -> String:
	return _timeline.after_settlement(cut,serial) if authorized() else ""

func draining() -> Array:
	var held := []
	if _batch.get("sent",false):
		for i in _batch.keys_order.size():
			if _work.jobs[_batch.keys_order[i]].state in _work.FINAL:
				held.append(_batch.charges[i])
	return held

func active_batch() -> Dictionary:
	return _batch

func read_device() -> Dictionary:
	return _host.poll()

func release_id() -> String:
	return _bundle.version

func cancel_transfer() -> void:
	_abort_partial()

func isolate(reason: String) -> void:
	if not _local_ready: return
	_local_ready = false
	_host.stop(reason)
	_host.release()
	_batch = {}

func ready() -> String:
	if startup_mode == "history": return ""
	if not _local_ready or not _host.available(): return "required_models_unavailable"
	if not take("B1.processing_events",[_work.device_event,_work.materials.verify]): return "device_binding"
	if not take("B3.processing_events",[_work.revoke_operation]): return "memory_binding"
	return ""

func organize(request: Dictionary, owner: String) -> Dictionary:
	return _work.organize(request,owner) if accepting() else {"status":"unavailable"}

func spare(bytes: int) -> bool:
	return _timeline.spare_capacity(bytes,int(_bundle.limits.plan_row_us))

func _commit(instance: String) -> void:
	_selected = instance == run and startup_mode != "history" and stage in ["running","paused"]
	if _selected and running():
		parts.X3.resume()
		if _work.deferred_device: queue.request_round(true)

func proof(saved: Dictionary) -> Dictionary:
	return parts.X3.proof(saved.X3)

func reconcile(inputs: Dictionary, cut: Dictionary) -> String:
	return parts.X3.reconcile(inputs,cut)

func authorized() -> bool:
	return _selected and running() and _work != null

func can_dispatch() -> bool:
	return authorized() and _local_ready and _host.available()

func authorize(proof: Dictionary) -> Dictionary:
	return _work.authorize(proof) if authorized() else {}

func choose(request: Dictionary, owner: String) -> Dictionary:
	return _work.submit("choose",request,owner) if accepting() else {"status":"unavailable"}

func plan(request: Dictionary, owner: String) -> Dictionary:
	return _work.submit("plan",request,owner) if accepting() else {"status":"unavailable"}

func reply(action: String, data: Dictionary, owner: String) -> Dictionary:
	return _work.reply(action,data,owner) if accepting() else {"status":"unavailable"}

func withdraw(request: Dictionary, owner: String) -> Dictionary:
	return _work.withdraw(request,owner) if accepting() else {"status":"unavailable"}

func phase(next: String) -> void:
	super.phase(next)
	# Pause follows the sealed running cut. A sent segment that has not
	# crossed it spans the pause even if no snapshot is requested.
	if next=="paused" and _batch.get("sent",false): _batch.paused = true
	if next != "running": _abort_partial()
	if next in ["settling","finished","closed"]:
		_selected = false
		_permissions.clear()
		if _local_ready:
			_host.release()
			_local_ready = false

func dropped(key: String) -> void:
	_timeline.dropped(_work.jobs[key])
	if key not in _batch.get("keys_order",[]): return
	if not _batch.sent:
		_abort_partial()
		return
	# Preserve the physical attempt and row tag until the device replies.
	_batch.rows[_batch.keys_order.find(key)].erase("input")

func forget(attempt: String) -> void:
	_host.forget(attempt)

func dispatch(selected: Array, sample: int) -> String:
	if not can_dispatch() or selected.is_empty(): return "unavailable"
	var unique := {}
	for key in selected:
		if unique.has(key): return "duplicate_row"
		unique[key] = true
	if not _batch.is_empty() and (_batch.sent or _batch.keys_order != selected): return "busy"
	var rows := []
	var window := {"sample":sample,"at":_work.now,"end":9223372036854775807,"inclusive":true}
	var kind := ""
	for key in selected:
		var job: Dictionary = _work.jobs.get(key,{})
		if job.get("state") != "queued" or (kind != "" and kind != job.kind):
			_abort_partial()
			return "obsolete"
		var deadline := preload("capacity.gd").deadline(job)
		if deadline.at < window.end or (deadline.at == window.end and not deadline.inclusive):
			window.end = deadline.at
			window.inclusive = deadline.inclusive
		kind = job.kind
		# This release has no remote destination. A setting cannot widen it.
		if _bundle.routes.get(job.get("purpose",kind)) != kind or not _bundle.remote.is_empty():
			_abort_partial()
			return "unapproved_route"
		var row: Dictionary = _work.material(job,rows.size())
		if row.is_empty():
			_abort_partial()
			_work.close_job(job,"lost")
			return "lost"
		rows.append(row)
	if rows.size() > _bundle.models[kind].batch: return "batch_limit"
	if _batch.is_empty():
		_batch = {"id":preload("../runtime/vault.gd").identity(),"model":kind,
			"keys_order":selected.duplicate(),"sent":false,"start":Time.get_ticks_usec()}
	var status: String = _host.send(_batch.id,kind,rows,window)
	if status == "sent":
		_batch.sent = true
		_batch.rows = rows
		_batch.written = window.stamp
		for key in selected: _work.jobs[key].state = "inflight"
	elif status != "writing": _abort_partial()
	return status

func _abort_partial() -> void:
	if _batch.get("sent",false): return
	_host.discard_partial()
	_batch = {}

func receive(event: Dictionary) -> Dictionary:
	if not _batch.get("sent",false) or event.get("run") != run or event.get("batch") != _batch.id or event.get("model") != _batch.model:
		return {"error":"obsolete_batch"}
	var rows: Array = event.get("rows",[]) if event.get("rows") is Array else []
	var replies := []
	for i in _batch.rows.size():
		var original: Dictionary = _batch.rows[i]
		var row = rows[i] if rows.size()==_batch.rows.size() else null
		if not row is Dictionary or row.has("sealed") or row.get("row") != i or row.get("attempt") != original.attempt or row.get("segment") != original.segment or row.get("status") not in ["complete","segment","failed"]:
			row = {"row":i,"attempt":original.attempt,"segment":original.segment,
				"status":"failed","reason":"wrong_row","unknown":true}
		if row.has("reason") and row.reason not in ["context_limit","unmapped_input","nonfinite_score","missing_continuation",
				"plan_capacity","wrong_continuation","output_limit","frame_limit","wrong_row"]:
			row.reason = "backend_failed"
		replies.append(row)
	event.rows = replies
	var result := _batch
	_batch = {}
	result.event = event
	return result

func remote_policy(user: String, backend: String, purpose: String, enable: bool) -> Dictionary:
	if not _selected or stage not in ["running","paused"]: return {"status":"unavailable"}
	if user.is_empty() or backend.is_empty() or not _bundle.routes.has(purpose): return {"status":"unknown_use"}
	if enable and (not running() or purpose not in _bundle.remote.get(backend,[])):
		return {"status":"not_approved","version":_permission_epoch}
	var key := JSON.stringify([user,backend,purpose])
	if enable != _permissions.has(key):
		_permission_epoch += 1
		if enable: _permissions[key] = _permission_epoch
		else: _permissions.erase(key)
	return {"status":"enabled" if enable else "disabled","version":_permission_epoch}

func close() -> void:
	_selected = false
	_permissions.clear()
	_local_ready = false
	_batch = {}
	if _work != null: _work.close()
	_work = null
	_timeline = null
	_host.release()
	_bundle = {}
	super.close()
