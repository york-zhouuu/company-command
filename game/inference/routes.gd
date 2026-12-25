extends RefCounted
## K2. Executed path evidence is part of the original attempt. No worker lookup.
const LEGACY := "mac-mlx-text-v1"
const DUAL := "mac-mlx-coreml-text-v2"
const GRAPH := "onejev-linked-352/1"

static func _gpu(kind: String) -> Dictionary:
	return {"lane":"gpu","precision":"bf16" if kind=="choose" else "mlx-4bit",
		"graph":"onejev-labels-v2/1" if kind=="choose" else "gemma-command/1"}

static func _legacy_line(row: Dictionary, kind: String) -> void:
	row.merge(_gpu(kind))
	row.parallel=false
	row.allocation="legacy_gpu"
	row.length=0

static func from_single(s: Dictionary) -> bool:
	if not s.has_all(["protocol","bundle","fault","fault_run","reported","effective","pressure"]): return false
	if s.protocol!=1 or not s.bundle is Dictionary or s.bundle.get("id")!=LEGACY: return false
	for key in ["active","interrupted","late","holds","tickets","capacity","jobs"]:
		if not s.get(key) is Dictionary: return false
	if not s.get("pending") is Array or not s.get("records") is Array: return false
	if not s.capacity.get("recent") is Dictionary: return false
	var recent := {}
	for key in s.capacity.recent:
		var old = JSON.parse_string(key)
		if not old is Array or old.size()!=4: return false
		# R2 buckets were byte estimates, not measured token lengths.
		var bucket := JSON.stringify(["gpu",old[0],0,int(old[2]),old[3],false])
		recent[bucket]=maxi(recent.get(bucket,0),s.capacity.recent[key])
	s.capacity.recent=recent
	s.devices={}
	var loss := JSON.stringify([s.fault_run,"gpu"])
	if s.fault!="":
		var ticket := ""
		for id in s.tickets:
			if s.tickets[id].kind=="fault": ticket=id
		if (s.reported and s.effective=="")!=(ticket!=""): return false
		s.devices[loss]={"run":s.fault_run,"lane":"gpu","source":"","reason":s.fault,"ticket":ticket,"effective":s.effective!=""}
	for field in ["fault","fault_run","reported","effective","pressure"]: s.erase(field)
	if not s.interrupted.is_empty():
		if not s.devices.has(loss) or not s.interrupted.has("id"): return false
		s.interrupted.loss=loss
		s.interrupted.lane="gpu"
		s.interrupted.generation=""
		s.interrupted={s.interrupted.id:s.interrupted}
	if not s.active.is_empty(): s.active={"gpu":s.active}
	for batch in s.pending+s.active.values():
		if not batch is Dictionary or not batch.has("model"): return false
		_legacy_line(batch,batch.model)
		batch.generation=""
	for batch in s.late.values():
		batch.lane="gpu"
		batch.generation=""
	for row in s.holds.values():
		if not s.jobs.has(row.get("key")): return false
		_legacy_line(row,s.jobs[row.key].kind)
	for event in s.records:
		if not event is Dictionary: return false
		if event.get("sent",-1)>=0: _legacy_line(event,event.model)
	var sent := {}
	for event in s.records:
		if event.get("sent",-1)>=0: sent[event.attempt]=true
	for job in s.jobs.values():
		var source := ""
		for attempt in job.get("registered",{}):
			if sent.has(attempt): source=attempt
		if job.has("dispatched") or job.get("segment",0)>0: source=job.attempt
		if source!="":
			job.route="gpu"
			job.path_proof=_gpu(job.kind)
			job.path_proof.release=s.bundle.version
			job.path_proof.attempt=source
	return true

static func version(state: Dictionary) -> bool:
	var bundle = state.get("bundle")
	if not bundle is Dictionary or bundle.size()!=2 or bundle.get("id") not in [LEGACY,DUAL]: return false
	if state.get("protocol")!=(1 if bundle.id==LEGACY else 2): return false
	var lock := "res://inference/"+str(bundle.id)+".json"
	return FileAccess.file_exists(lock) and bundle.get("version")==FileAccess.get_sha256(lock)

static func valid(state: Dictionary, job: Dictionary, row := {}) -> bool:
	var proof: Dictionary=job.get("path_proof",{})
	if proof.is_empty():
		return row.is_empty() and not job.has("route") and not job.has("dispatched") and job.get("segment",0)==0
	var path: String=job.get("route","")
	var expected := _gpu(job.kind)
	if path=="ane":
		if job.kind!="choose" or state.protocol!=2: return false
		expected={"lane":"ane","precision":"fp16","graph":GRAPH}
	elif path!="gpu": return false
	if not row.is_empty():
		for k in expected:
			if expected[k]!=row.get(k): return false
		if not row.get("parallel") is bool or (path=="ane" and (job.get("length",0)<1 or job.length>352)): return false
		if row.has("length") and path=="ane" and row.length!=job.length: return false
	expected.release=state.bundle.version
	expected.attempt=proof.get("attempt","")
	if expected!=proof or expected.attempt=="": return false
	if job.has("dispatched"): return expected.attempt==job.attempt
	if not job.has("prior_attempt"): return false
	for event in state.records:
		if event.attempt==expected.attempt and event.sent>=0 and event.get("lane")==path and event.release==expected.release and event.model==job.kind:
			return job.get("registered",{}).has(expected.attempt) or job.has("purpose")
	return false
