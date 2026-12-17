extends RefCounted
## X1. All stamps are integer microseconds. Running spans are (start, end].
var run: String
var now := 0
var paused := true
var _last := -1
var _progress

func _init(instance: String, progress) -> void:
	run = instance
	_progress = progress

func resume(instance: String, device: int) -> bool:
	if instance != run or not paused or device < _last:
		return false
	paused = false
	_last = device
	_progress.anchor(now, device)
	return true

func sample(instance: String, device: int, stop_at: int = -1) -> Dictionary:
	if instance != run or paused or device <= _last:
		return {}
	_last = device
	var previous := now
	now = _progress.read(device)
	if stop_at >= previous and now >= stop_at:
		now = stop_at
		paused = true
	return {"start": previous, "end": now}

# Caller has already consumed the final span. No implicit extra frame.
func freeze() -> void:
	paused = true

func save() -> Dictionary:
	return {"now": now, "paused": paused}

func restore(state: Dictionary, device: int) -> bool:
	if typeof(state.get("now")) != TYPE_INT or state.now < 0 or typeof(state.get("paused")) != TYPE_BOOL:
		return false
	now = state.now
	_last = device
	paused = state.paused
	_progress.anchor(now, device)
	return true
