extends RefCounted
## H2/H3 publication boundary for an already determined structural effect.
## The caller supplies the responsible domain's assessment and original cause.
var _owner: String
var _issue: Callable
var channel

func _init(role: String, issue: Callable) -> void:
	_owner = role
	_issue = issue

func revise(event: String, subject: String, cause: int, at: int, changes: Dictionary, previous := 0) -> Dictionary:
	if changes.is_empty():
		return {"status": "missing_effect"}
	for key in changes:
		if not key in ["support", "passage"]:
			return {"status": "wrong_field"}
	var reader = _issue.call({"ids": [subject]})
	if reader == null:
		return {"status": "obsolete"}
	var cut: Dictionary = reader.cursor()
	reader.revoke()
	if cause <= 0 or cause > cut.seq:
		return {"status": "invalid_cause"}
	return channel.plan(event, previous, at, {"subject": subject, "changes": changes, "cause": cause, "seq": cut.seq, "at": cut.at})

func prepare(job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	var reader = _issue.call({"ids": [task.subject], "until": at})
	if reader == null:
		return {"result": {"status": "obsolete"}}
	var point := {"run": reader.cursor().run, "at": task.at, "seq": task.seq}
	var draft = reader.begin(job.id, task.subject, "structure_effect", point, str(job.generation))
	var row: Dictionary = draft.read(task.subject, ["kind"] + task.changes.keys())
	if not row.has("kind") or (row.kind in ["vehicle", "component"]) != (_owner == "H3"):
		return {"result": {"status": "wrong_owner"}}
	draft.cause(task.cause)
	for field in task.changes:
		if not row.has(field):
			return {"result": {"status": "missing_definition"}}
		draft.set_fact(task.subject, field, task.changes[field])
	return {"group": draft}

func result(id: String) -> Dictionary:
	return channel.result(id)

func cancel(ticket: Dictionary) -> String:
	return channel.cancel(ticket)

func capture() -> Dictionary:
	return {"role": _owner}

func restore(saved: Dictionary) -> bool:
	return saved.get("role") == _owner
