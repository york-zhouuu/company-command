extends RefCounted
## Minimal consumers for in-flight messages, actions and external work.
## Each owner keeps its own instance. All deadlines use active game time.
var _run: String
var _pending := {}

func _init(instance: String) -> void:
	_run = instance

func schedule(key: String, now: int, duration: int, data: Dictionary) -> void:
	_pending[key] = {"start":now, "due":now + duration, "data":data.duplicate(true)}

func request(key: String, now: int, data: Dictionary) -> void:
	_pending[key] = {"queued":now, "data":data.duplicate(true)}

func start_work(key: String, now: int) -> bool:
	var work: Dictionary = _pending.get(key, {})
	if not work.has("queued") or work.has("start") or now < work.queued:
		return false
	work.start = now
	work.waited = now - work.queued
	return true

# A backend may complete while the session is paused. Cache, never dispatch.
func returned(instance: String, key: String, now: int, elapsed: int, answer: Variant) -> bool:
	var work: Dictionary = _pending.get(key, {})
	if instance != _run or not work.has("start") or work.has("due") or elapsed < 0:
		return false
	work.compute = elapsed
	work.due = maxi(now, work.start + elapsed)
	work.answer = answer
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

func save() -> Dictionary:
	return _pending.duplicate(true)

func restore(saved: Dictionary) -> void:
	_pending = saved.duplicate(true)
	# An unavailable external job needs a fresh request in this run.
	for work in _pending.values():
		if work.has("queued") and not work.has("due"):
			work.erase("start")
			work.erase("waited")
