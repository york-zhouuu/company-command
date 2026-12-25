extends RefCounted
## Ephemeral authorization of one encoder slot. Only the worker keeps token IDs.
const Id = preload("../runtime/vault.gd")
const Capacity = preload("capacity.gd")
var slot := {}
var _work
var _host

func _init(work, host) -> void:
	_work = work
	_host = host

func clear() -> void:
	if slot.is_empty(): return
	if slot.state=="writing": _host.meter().undo(slot.id)
	_host.discard(slot.id)
	slot = {}

func drop(key: String) -> void:
	if slot.get("key")==key: clear()

func begin(job: Dictionary, id: String, parallel: bool) -> void:
	job.prepared_attempt = job.attempt
	job.preparations=job.get("preparations",0)+1
	slot = {"key":job.key,"id":id,"attempt":job.attempt,"state":"writing","parallel":parallel,
		"until":Time.get_ticks_usec()+int(_work._bundle.limits.prepare_us)}

func current() -> bool:
	if slot.is_empty(): return false
	var job: Dictionary = _work.jobs[slot.key]
	return job.state=="queued" and not job.has("terminal") and job.attempt==slot.attempt

func write(sample: int, quota: int) -> Dictionary:
	var progress := {"used":0}
	if not current() or slot.state!="writing": return progress
	var job: Dictionary = _work.jobs[slot.key]
	var data: Dictionary = _work.preparation(job)
	if data.is_empty() or slot.get("binding",data.binding)!=data.binding:
		progress.failure="lost"
		return progress
	slot.binding=data.binding
	data.preparation=slot.id
	var edge := Capacity.deadline(job)
	var window := {"at":_work.now,"sample":sample,"end":edge.at,"inclusive":edge.inclusive,"used":0,"stop":mini(slot.until,sample+int(_work._bundle.limits.step_us)+1)}
	if not _host.meter().enabled():
		progress.failure="pressure"
		return progress
	var status: String = _host.send("ane",slot.id,"prepare",data,window,quota)
	progress.used=window.used
	if status=="sent":
		slot.state="encoding"
		slot.until=window.stamp+int(_work._bundle.limits.prepare_us)
	elif status not in ["busy","writing"]: progress.failure="pressure" if status=="elapsed" and not _host.meter().enabled() else "prepare_failed"
	return progress

func accept(event: Dictionary) -> String:
	if not current() or slot.state!="encoding" or event.get("preparation")!=slot.id: return "obsolete"
	var n = event.get("length")
	if event.get("binding")!=slot.binding or typeof(n) not in [TYPE_INT,TYPE_FLOAT] or int(n)!=n or n<0: return "prepare_failed"
	var expected := "context_limit" if n==0 or n>2047 else ("gpu_only" if n>352 else "prepared")
	if expected!=event.kind or event.arrival>slot.until: return "prepare_failed"
	var job: Dictionary = _work.jobs[slot.key]
	job.length=int(n)
	job.encoding=expected
	if expected!="prepared": return expected
	slot.length=int(n)
	slot.state="ready"
	slot.until=int(event.arrival)+int(_work._bundle.limits.prepare_us)
	return ""

func expired() -> bool:
	if slot.is_empty(): return false
	if slot.state=="ready" and not _host.cached(slot.id): return true
	return Time.get_ticks_usec()>=slot.until

func reference(job: Dictionary, row: Dictionary) -> Dictionary:
	if not current() or slot.state!="ready" or slot.key!=job.key or expired(): return {}
	if not row.has("input") or slot.binding!=_work.binding(job,row.input): return {}
	var identity := {"row":0,"segment":0,"attempt":job.attempt}
	return {"preparation":slot.id,"binding":slot.binding,"rows":[identity]}

func consumed() -> void:
	slot = {}
