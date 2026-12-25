extends "../runtime/participant.gd"
## X3 owns its process lease. A prepared candidate has no dispatch authority.
const Checkpoint = preload("checkpoint.gd")
var _host = preload("local_process.gd").new()
var _bundle := {}
var _work
var _prep
var _timeline
var _batches := {}
var _rotate := false
var _selected := false
var _local_ready := false
var _permission_epoch := 0
var _permissions := {}

func manifest() -> Dictionary:
	return {"id":"X3","version":3,"after":["G6","B1","B3"],"needs":[{"name":"G6.model_bundle","version":2},"B3.memory","B3.processing_events",
			"B3.decision_basis","B3.input_evidence","B3.finish_processing","B1.processing_events","B1.finish_processing",{"name":"B1.message","version":2}],
		"upgrade":{"prior":2,"call":Checkpoint.upgrade_dual,"earlier":{"prior":1,"call":Checkpoint.upgrade,"earlier":{"prior":0,"call":Checkpoint.prior}}},
		"check":[{"source":"B1","version":1,"use":"device","fields":["device"]},
			{"source":"B3","version":1,"use":"processing","fields":["processing"]}],
		"projections":{"work":{"to":["C1","C3"],"version":2,"fields":["work"],"select":Checkpoint.projection}},
		"essential":essential,"ingress":ingress,"caught_up":caught_up,"refresh":refresh,
		"authorize":authorize,"proof_for":["B3.memory","B1.message"],"committed":_commit,
		"give":{"device_status":[["G1","G2"],device_status],"organize":[["C1","C3"],organize,1,true],"remote_policy":[["G1"],remote_policy],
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
	_prep = preload("preparation.gd").new(_work,_host)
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
	for batch in _batches.values():
		if not batch.sent: continue
		for i in batch.keys_order.size():
			if _work.jobs[batch.keys_order[i]].state in _work.FINAL: held.append(batch.charges[i])
	return held

func read_device() -> Dictionary:
	return _host.poll()

func release_id() -> String:
	return _bundle.version

func essential() -> String:
	if startup_mode=="history": return ""
	return "" if _local_ready and _host.available() else "required_models_unavailable"

func ready() -> String:
	if startup_mode == "history": return ""
	var issue := essential()
	if issue!="": return issue
	if not take("B1.processing_events",[_work.device_event,_work.materials.verify]): return "device_binding"
	if not take("B3.processing_events",[_work.revoke_operation]): return "memory_binding"
	return ""

func organize(request: Dictionary, owner: String) -> Dictionary:
	return _work.organize(request,owner) if accepting() else {"status":"unavailable"}

func spare(bytes: int) -> bool:
	return _timeline.spare_capacity(bytes,int(_bundle.limits.plan_row_us))

func _commit(instance: String) -> void:
	_selected = instance == run and startup_mode != "history" and stage in ["running","paused"]
	if _selected: _host.activate()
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
	if next=="paused":
		for batch in _batches.values():
			if batch.sent: batch.paused=true
	if next!="running":
		_extra_allowed=false
		if _selected and _host.meter()!=null: _host.meter().reset()
		for path in _batches.keys(): abort(path)
		if _prep!=null: _prep.clear()
	if next in ["settling","finished","closed"]:
		_selected = false
		_permissions.clear()
		if _local_ready:
			_host.release()
			_local_ready = false

func dropped(key: String) -> void:
	_prep.drop(key)
	_timeline.dropped(_work.jobs[key])
	for path in _batches.keys():
		var batch: Dictionary=_batches[path]
		var index: int=batch.keys_order.find(key)
		if index<0: continue
		if not batch.sent: abort(path)
		else: batch.rows[index].erase("input")

func forget(attempt: String) -> void:
	_host.forget(attempt)

func device_status() -> Dictionary:
	if not _selected or stage not in ["running","paused"]: return {"status":"unavailable"}
	return _host.describe(_bundle.id,_extra_allowed)

var _extra_allowed := false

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
	_batches = {}
	if _prep != null: _prep.clear()
	_prep = null
	if _work != null: _work.close()
	_work = null
	_timeline = null
	_host.release()
	_bundle = {}
	super.close()

func abort(path: String) -> void:
	var batch: Dictionary=_batches.get(path,{})
	if batch.is_empty() or batch.sent: return
	_host.discard_partial(path,batch.id)
	_host.meter().undo(batch.id)
	_batches.erase(path)

func _expire_preparation(sample: int, reason: String) -> void:
	if _prep.slot.is_empty(): return
	var slot: Dictionary=_prep.slot
	var job: Dictionary=_work.jobs[slot.key]
	if _batches.has("ane") and not _batches.ane.sent: abort("ane")
	_prep.clear()
	if job.state!="queued" or job.attempt!=slot.attempt: return
	if reason in ["lost","context_limit"]:
		_timeline.terminal(job,reason,sample)
	elif job.get("route")=="ane":
		if reason=="expired":
			if not _extra_allowed or _host.meter().room()<_host.meter().cost("ane"): return
			job.expiries=job.get("expiries",0)+1
			if job.expiries<2: return
		if reason!="pressure": _timeline.terminal(job,"prepare_failed",sample)

func allocate(capacity, sample: int) -> void:
	var meter = _host.meter()
	_extra_allowed=meter.caught(sample) and _host.auxiliary()
	if not _prep.slot.is_empty():
		if not _prep.current(): _prep.clear()
		elif _prep.slot.has("failure"): _expire_preparation(sample,_prep.slot.failure)
		elif not _host.auxiliary(): _expire_preparation(sample,"unavailable")
		elif not _extra_allowed: _expire_preparation(sample,"pressure")
		elif _prep.expired(): _expire_preparation(sample,"expired" if _prep.slot.state=="ready" else "prepare_failed")
	for path in _batches.keys():
		var batch: Dictionary=_batches[path]
		if batch.sent: continue
		if Time.get_ticks_usec()-batch.start>=_bundle.limits.device_timeout_us:
			abort(path)
			_timeline.send_failed(batch.keys_order,"transfer_timeout",sample)
		elif path=="ane" and not _extra_allowed: abort(path)
		elif path=="gpu" and _work.jobs[batch.keys_order[0]].has("purpose") and not optional_room(true): abort(path)
	var grants: Dictionary=capacity.select(self,_work.now,_extra_allowed)
	for key in capacity.refused:
		var job: Dictionary=_work.jobs[key]
		_timeline.terminal(job,"original_route_unavailable" if job.get("route")=="ane" and not _host.auxiliary() else "segment_limit",sample)
	for key in grants.gpu: _prep.drop(key)
	for path in ["gpu","ane"]:
		if grants[path].is_empty(): continue
		var id := preload("../runtime/vault.gd").identity()
		if _host.auxiliary() or _host.awaiting_auxiliary(): meter.reserve(id,path,_host.generation(path))
		var first: Dictionary=_work.jobs[grants[path][0]]
		_batches[path]={"id":id,"model":first.kind,"lane":path,"generation":_host.generation(path),
			"run":run,"branch":branch,"keys_order":grants[path],"sent":false,"start":Time.get_ticks_usec(),
			"estimate":grants[path+"_us"],"parallel":false,"precision":"fp16" if path=="ane" else _bundle.models[first.kind].precision,
			"graph":"onejev-linked-352/1" if path=="ane" else _bundle.models[first.kind].adapter}
	if grants.prepare!="":
		var id := preload("../runtime/vault.gd").identity()
		meter.reserve(id,"prepare",_host.generation("ane"))
		_prep.begin(_work.jobs[grants.prepare],id,_batches.has("gpu"))
	_transfer(sample)

func optional_room(continuing := false) -> bool:
	if _host.awaiting_auxiliary(): return false
	if _host.auxiliary() and (not _extra_allowed or _host.meter().room()<(0 if continuing else _host.meter().cost("gpu"))): return false
	for key in _work.current.values():
		var job: Dictionary=_work.jobs[key]
		if not job.has("purpose") and job.state in ["queued","inflight"]: return false
	return true

func _transfer(sample: int) -> void:
	var left := int(_bundle.limits.transfer_per_turn)
	var paths := ["ane","gpu"] if _rotate else ["gpu","ane"]
	_rotate=not _rotate
	for index in paths.size():
		var path: String=paths[index]
		var share := left
		if index==0 and ((_batches.has(paths[1]) and not _batches[paths[1]].sent) or (paths[1]=="ane" and _prep.slot.get("state")=="writing")):
			share=left>>1
		if path=="ane" and not _host.meter().enabled():
			if not _prep.slot.is_empty(): _expire_preparation(sample,"pressure")
			_extra_allowed=false
			continue
		if path=="ane" and _prep.slot.get("state")=="writing":
			var status: Dictionary=_prep.write(sample,share)
			left-=int(status.used)
			if status.has("failure"): _expire_preparation(sample,status.failure)
			continue
		if _batches.has(path) and not _batches[path].sent: left-=_write(_batches[path],sample,share)

func _write(batch: Dictionary, sample: int, quota: int) -> int:
	var path: String=batch.lane
	var window := {"sample":sample,"at":_work.now,"end":9223372036854775807,"inclusive":true,"used":0,
		"stop":batch.start+int(_bundle.limits.device_timeout_us),"transfer":batch.start+int(_bundle.limits.device_timeout_us)}
	var rows := []
	var charges := []
	for key in batch.keys_order:
		var job: Dictionary=_work.jobs[key]
		if job.state!="queued" or job.has("terminal") or job.get("route",path)!=path or job.kind!=batch.model:
			abort(path)
			return 0
		var edge := preload("capacity.gd").deadline(job)
		if edge.at<window.end or (edge.at==window.end and not edge.inclusive):
			window.end=edge.at
			window.inclusive=edge.inclusive
		if _bundle.routes.get(job.get("purpose",job.kind))!=job.kind or not _bundle.remote.is_empty():
			abort(path)
			_timeline.terminal(job,"unapproved_route",sample)
			return 0
		var row: Dictionary=_work.material(job,rows.size())
		if row.is_empty():
			abort(path)
			_timeline.terminal(job,"lost",sample)
			return 0
		rows.append(row)
		charges.append({"actor":job.q.actor,"side":job.grant.side,"bytes":job.bytes,"length":job.get("length",0),
			"continued":job.segment>0,"queued_at":job.get("queued_at",job.entered)})
	if not _batches.has(path): return 0
	var data := {"batch":batch.id,"model":batch.model}
	if path=="ane":
		var ref: Dictionary=_prep.reference(_work.jobs[batch.keys_order[0]],rows[0])
		if ref.is_empty():
			abort(path)
			_expire_preparation(sample,"expired" if _prep.expired() else "prepare_failed")
			return 0
		window.stop=mini(window.stop,_prep.slot.until)
		data.merge(ref)
	else: data.rows=rows
	if path=="ane" or (_host.auxiliary() and _work.jobs[batch.keys_order[0]].has("purpose")):
		if not _host.meter().enabled():
			abort(path)
			return 0
		window.stop=mini(window.stop,sample+int(_bundle.limits.step_us)+1)
	var status: String=_host.send(path,batch.id,"infer",data,window,quota)
	if status=="sent":
		if path=="ane": _prep.consumed()
		batch.sent=true
		batch.rows=rows
		batch.charges=charges
		batch.at=_work.now+maxi(0,window.stamp-sample)
		var other: Dictionary=_batches.get("gpu" if path=="ane" else "ane",{})
		if other.get("sent",false):
			batch.parallel=true
			other.parallel=true
		for key in batch.keys_order:
			var job: Dictionary=_work.jobs[key]
			job.state="inflight"
			job.dispatched=batch.at
			job.segment_sent=job.segment
			job.allocation="original_path" if job.has("route") else ("earlier_completion" if path=="ane" else ("planning" if job.kind=="plan" else ("long_input" if job.get("length",0)>352 else ("gpu_preferred" if _extra_allowed else "gpu_only"))))
			job.route=path
			job.path_proof={"release":_bundle.version,"lane":path,"graph":batch.graph,"precision":batch.precision,"attempt":job.attempt}
		_timeline.watch(batch)
	elif status not in ["writing","busy"]:
		abort(path)
		if status!="elapsed": _timeline.send_failed(batch.keys_order,status,sample)
		elif window.get("transfer_elapsed",false): _timeline.send_failed(batch.keys_order,"transfer_timeout",sample)
	return window.used

func receive(event: Dictionary) -> Dictionary:
	var path: String=event.lane
	var batch: Dictionary=_batches.get(path,{})
	if not batch.get("sent",false) or event.get("run")!=run or event.get("generation")!=batch.generation or event.get("batch")!=batch.id: return {"error":"obsolete"}
	if event.get("model")!=batch.model or typeof(event.get("elapsed")) not in [TYPE_FLOAT,TYPE_INT] or event.elapsed<0 or event.elapsed!=int(event.elapsed) or event.elapsed>9223372036854775807-batch.at:
		return {"error":"invalid_batch"}
	if path=="ane" and (event.get("graph")!=352 or event.get("precision")!="fp16"): return {"error":"invalid_graph"}
	var rows: Array=event.rows if event.get("rows") is Array else []
	var replies := []
	for i in batch.rows.size():
		var original: Dictionary=batch.rows[i]
		var job: Dictionary=_work.jobs[batch.keys_order[i]]
		var row = rows[i] if i<rows.size() else null
		if not _valid_row(row,i,original,job,path):
			row={"row":i,"attempt":original.attempt,"segment":original.segment,
				"status":"failed","reason":"wrong_row","unknown":true}
		elif row.status=="failed" and row.get("reason") not in ["context_limit","unmapped_input","nonfinite_score",
				"missing_continuation","plan_capacity","wrong_continuation","output_limit","frame_limit","missing_preparation"]:
			row.reason="backend_failed"
		if row.has("length"): job.length=int(row.length)
		elif job.kind=="choose" and row.get("full",false): job.length=row.consumed.size()
		replies.append(row)
	event.rows=replies
	_batches.erase(path)
	batch.event=event
	return batch

func _valid_row(row, index: int, original: Dictionary, job: Dictionary, path: String) -> bool:
	if not row is Dictionary or row.has("sealed") or row.has("count") or row.has("unknown") or row.get("row")!=index or row.get("attempt")!=original.attempt or row.get("segment")!=original.segment: return false
	if row.get("status") not in ["complete","segment","failed"] or not row.get("consumed") is Array: return false
	var n: int=row.consumed.size()
	var max_length := 352 if path=="ane" else int(_bundle.models[job.kind].context-_bundle.models[job.kind].output)
	if row.has("length") and (typeof(row.length) not in [TYPE_INT,TYPE_FLOAT] or row.length!=int(row.length) or row.length<0 or row.length>max_length): return false
	if typeof(row.get("offset",0)) not in [TYPE_INT,TYPE_FLOAT] or int(row.get("offset",0))!=row.get("offset",0) or row.get("offset",0)<0: return false
	if n>max_length or not row.consumed.all(func(t): return typeof(t) in [TYPE_INT,TYPE_FLOAT] and int(t)==t and t>=0): return false
	if job.kind=="choose":
		if row.status=="segment" or row.get("offset",0)!=0: return false
		if n>0 and (not row.get("full",false) or row.get("length",n)!=n or job.get("length",n)!=n): return false
		if row.status=="complete" and n==0: return false
		if path=="ane" and n>0 and row.get("length")!=n: return false
	elif n>_bundle.limits.prefill: return false
	var refs = _work.materials.covered_refs(job,row)
	if refs==null or (n==0 and not refs.is_empty()): return false
	if job.kind=="choose" and n>0 and refs!=job.scope.refs: return false
	return true

func isolate(path: String, reason: String, source: String) -> void:
	if source!=_host.generation(path): return
	if path=="gpu": _local_ready=false
	_extra_allowed=false
	if path=="ane" or path=="gpu": _prep.clear()
	_host.stop(path,reason,source)
