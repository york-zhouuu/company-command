extends RefCounted
## H2/H3 publication boundary for an already determined structural effect.
## The caller supplies the responsible domain's assessment and original cause.
var _owner: String
var _issue: Callable
var channel

func _init(role: String, issue: Callable) -> void:
	_owner = role
	_issue = issue

func revise(event: String, subject: String, cause: int, at: int, changes: Dictionary, previous := 0, stimuli: Dictionary = {}, effect: Array = []) -> Dictionary:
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
	return channel.plan(event, previous, at, {"subject": subject, "changes": changes, "cause": cause,
		"stimuli": stimuli, "effect": effect, "seq": cut.seq, "at": cut.at})

# Residual effects fixed at the original site. The source is the owner's
# published structural effect, never a caller-provided world coordinate.
func radiate(id: String, subject: String, effect: Array, kind: String, profile: Dictionary, through: int) -> Dictionary:
	if effect.size() != 2 or not effect[0] is int or not effect[1] is int:
		return {"status": "invalid_cause"}
	if kind.is_empty() or not profile.get("data") is Dictionary or not (profile.get("radius") is int or profile.get("radius") is float) or profile.radius < 0:
		return {"status": "invalid_stimulus"}
	var reader = _issue.call({"ids": [subject]})
	if reader == null:
		return {"status": "obsolete"}
	var source: Dictionary = reader.cause_at(effect[0])
	if source.status != "ok":
		return {"status": source.status}
	var found := false
	for part in source.causes:
		if part.effect == effect and part.subject == subject and part.source == _owner:
			found = true
			break
	if not found or through < source.point.at:
		return {"status": "invalid_cause"}
	var place: Dictionary = reader.position(subject, source.point)
	if place.status != "ok":
		return {"status": place.status}
	var now: int = reader.cursor().at
	return channel.plan(id, 0, maxi(now, through), {"subject": subject, "effect": effect,
		"kind": kind, "profile": profile, "site": place.pose.point, "from": source.point.at,
		"through": through, "first": true}, through > now)

func limit(_job: Dictionary, _start: int, through: int, _peers: Array) -> int:
	return through

func _radiation(reader, job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	var start: int = task.from if task.first else job.start + 1
	var end := mini(at, task.through)
	var basis := {"run": reader.cursor().run, "seq": task.effect[0], "at": task.from}
	var draft = reader.begin(job.id, task.subject, "residual", basis, str(end))
	draft.derive(task.effect)
	draft.stimulate(draft.key, task.kind, task.site, task.profile.radius, task.profile.data, start, end)
	draft.pulses.back().site = task.effect[0]
	if task.has("stream"):
		draft.pulses.back().stream = task.stream
	return {"group": draft, "continue": end < task.through}

func settled(job: Dictionary, reply: Dictionary) -> void:
	if job.data.has("site") and reply.status == "applied":
		if job.data.first:
			job.data.stream = reply.effect.duplicate()
		job.data.first = false

func prepare(job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	var reader = _issue.call({"ids": [task.subject], "until": at})
	if reader == null:
		return {"result": {"status": "obsolete"}}
	if task.has("site"):
		return _radiation(reader, job, at)
	var point := {"run": reader.cursor().run, "at": task.at, "seq": task.seq}
	var draft = reader.begin(job.id, task.subject, "structure_effect", point, str(job.generation))
	var row: Dictionary = draft.read(task.subject, ["kind"] + task.changes.keys())
	if not row.has("kind") or (row.kind in ["vehicle", "component"]) != (_owner == "H3"):
		return {"result": {"status": "wrong_owner"}}
	draft.consequence(task.cause, task.effect)
	draft.emit_here(task.stimuli, at)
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
