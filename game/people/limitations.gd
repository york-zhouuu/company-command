extends RefCounted
## Scoped publication of consequences already decided by the owning domain.
## H4 and C5 have separate namespaces. Neither can clear the other's restrictions.
const Sensory = preload("sensory_limits.gd")
var channel
var _name: String
var _grant: Callable
var _field: String

func _init(owner: String, grant: Callable) -> void:
	_name = owner
	_field = "body_limits" if owner == "H4" else "stress_limits"
	_grant = grant

func _reader(actor: String):
	return _grant.call({"ids": [actor], "observer": actor})

func change(id: String, actor: String, function: String, cause: int, changes: Dictionary, at: int, previous := 0, effect: Array = []) -> Dictionary:
	var port = _reader(actor)
	if port == null:
		return {"status": "obsolete"}
	var cut: Dictionary = port.cursor()
	port.revoke()
	return channel.plan(id, previous, at, {"actor": actor, "function": function, "cause": cause,
		"changes": changes, "effect": effect, "origin": [cut.seq, cut.at]})

func prepare(job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	var port = _reader(task.actor)
	if port == null:
		return {"result": {"status": "obsolete"}}
	var point: Dictionary = port.cursor()
	var draft = port.begin(job.id, task.actor, _field, point, task.function)
	draft.consequence(task.cause, task.effect)
	var key := JSON.stringify([_name, task.function, task.cause, task.effect])
	var row: Dictionary = draft.read(task.actor, [_field])
	var existing: Dictionary = row.get(_field, {})
	if task.changes.is_empty() and not existing.has(key):
		return {"result": {"status": "missing_restriction"}}
	var limits: Dictionary = task.changes.duplicate(true)
	if limits.has("sensory") and not Sensory.valid(limits.sensory):
		return {"result": {"status": "invalid_sensory_condition"}}
	if _name == "H4" and limits.has("feedback"):
		if not limits.feedback is Dictionary or limits.feedback.is_empty():
			return {"result": {"status": "invalid_stimulus"}}
		draft.feedback(limits.feedback, at)
		limits.erase("feedback")
	if not limits.is_empty() or task.changes.is_empty():
		draft.set_entry(task.actor, _field, key, null if limits.is_empty() else limits)
	return {"group": draft}

func capture() -> Dictionary:
	return {}

func restore(saved: Dictionary) -> bool:
	return saved.is_empty()
