extends RefCounted
## Scoped publication of consequences already decided by the owning domain.
## H4 and C5 have separate namespaces. Neither can clear the other's restrictions.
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

func change(id: String, actor: String, function: String, cause: int, changes: Dictionary, at: int, previous := 0) -> Dictionary:
	var port = _reader(actor)
	if port == null:
		return {"status": "obsolete"}
	var cut: Dictionary = port.cursor()
	port.revoke()
	return channel.plan(id, previous, at, {"actor": actor, "function": function, "cause": cause,
		"changes": changes, "origin": [cut.seq, cut.at]})

func prepare(job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	var port = _reader(task.actor)
	var point: Dictionary = port.cursor()
	var draft = port.begin(job.id, task.actor, _field, point, task.function)
	draft.cause(task.cause)
	var key := JSON.stringify([_name, task.function, task.cause])
	var row: Dictionary = draft.read(task.actor, [_field])
	var existing: Dictionary = row.get(_field, {})
	if task.changes.is_empty() and not existing.has(key):
		return {"result": {"status": "missing_restriction"}}
	draft.set_entry(task.actor, _field, key, null if task.changes.is_empty() else task.changes)
	if _name == "H4" and task.changes.has("feedback"):
		var location: Dictionary = port.position(task.actor, point)
		if location.status != "ok":
			return {"result": {"status": location.status}}
		draft.feedback(job.id, task.actor, location.pose.point, task.changes.feedback, at)
	return {"group": draft}

func capture() -> Dictionary:
	return {}

func restore(saved: Dictionary) -> bool:
	return saved.is_empty()
