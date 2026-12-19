extends RefCounted
## Minimal consumers for in-flight messages, actions and external work.
## Each owner keeps its own instance. All deadlines use active game time.
var _run: String
var _pending := {}

func _init(instance: String) -> void:
	_run = instance

func schedule(key: String, now: int, duration: int, data: Dictionary) -> void:
	_pending[key] = {"start":now, "due":now + duration, "data":data.duplicate(true)}

# The owner issues increasing attempts for one logical job. A backend has
# to echo the captured attempt, even when a newer job has the same key.
var _versions := {}
var rejected := []

func request(key: String, now: int, data: Dictionary, attempt: int) -> bool:
	if attempt <= _versions.get(key,0):
		return false
	_versions[key] = attempt
	_pending[key] = {"queued":now, "attempt":attempt, "data":data.duplicate(true)}
	return true

func start_work(key: String, now: int, attempt: int) -> bool:
	var work: Dictionary = _pending.get(key, {})
	if work.get("attempt") != attempt or not work.has("queued") or work.has("start") or now < work.queued:
		return false
	work.start = now
	work.waited = now - work.queued - work.get("spent",0)
	return true

# A backend may complete while the session is paused. Cache, never dispatch.
func returned(instance: String, key: String, now: int, elapsed: int, answer: Variant, attempt: int) -> bool:
	var work: Dictionary = _pending.get(key, {})
	if instance != _run or work.get("attempt") != attempt:
		rejected.append({"key":key,"attempt":attempt,"at":now,"old_run":instance!=_run})
		return false
	if not work.has("start") or work.has("due") or elapsed < 0:
		return false
	work.compute = elapsed
	work.due = maxi(now, work.start + elapsed)
	work.answer = answer.duplicate(true) if answer is Dictionary or answer is Array else answer
	return true

func left(key: String, now: int) -> int:
	var work: Dictionary = _pending.get(key, {})
	return maxi(0, work.due - now) if work.has("due") else -1

func take_through(now: int) -> Array:
	var results := []
	for key in _pending.keys():
		var work: Dictionary = _pending[key]
		if work.has("due") and work.due <= now:
			_pending.erase(key)
			results.append(work.merged({"key": key}))
	results.sort_custom(func(a,b): return a.due < b.due or (a.due == b.due and a.key < b.key))
	return results

func pending(key: String) -> bool:
	return _pending.has(key)

func next_due(end: int) -> int:
	for work in _pending.values():
		end=mini(end,work.get("due",end))
	return end

func computing(key: String) -> bool:
	var work: Dictionary=_pending.get(key,{})
	return work.has("start") and not work.has("due")

func save() -> Dictionary:
	if _versions.is_empty():
		return _pending.duplicate(true)
	return {"pending":_pending.duplicate(true),"versions":_versions.duplicate(),"rejected":rejected.duplicate(true)}

func restore(saved: Dictionary, now := 0) -> void:
	var versioned:=saved.has_all(["pending","versions","rejected"])
	_pending = (saved.pending if versioned else saved).duplicate(true)
	_versions = saved.versions.duplicate() if versioned else {}
	rejected = saved.rejected.duplicate(true) if versioned else []
	for key in _pending:
		var work: Dictionary = _pending[key]
		if not work.has("queued"):
			continue
		work.attempt = work.get("attempt",1)
		_versions[key] = work.attempt
		if work.has("start") and not work.has("due"):
			# Only unfinished external work needs reissuing in the new run.
			work.spent = work.get("spent",0) + now - work.start
			work.erase("start")
