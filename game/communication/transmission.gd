extends "../runtime/work.gd"
## B1. The emission is durable before the propagation queue can claim it.
var equipment
var _outgoing := {}

static func declaration() -> Dictionary:
	return {"version": 2}

func send(id: String, actor: String, item: String, host: String, message: Dictionary, until: int) -> Dictionary:
	var definition: Dictionary = equipment.operation(item, "transmit")
	if not definition.has("duration") or definition.duration <= 0 or message.is_empty():
		return {"status": "unavailable"}
	return submit(id, facts.cursor().at + definition.duration, {"op": "send", "actor": actor,
		"item": item, "host": host, "function": "transmit", "message": message, "until": until})

func prepare(job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	if task.op == "claim":
		var claim = facts.begin(job.id, task.item, "claim", basis(job))
		claim.acknowledge(task.letter.id)
		return {"group": claim}
	var point := basis(job)
	var draft = facts.begin(job.id, task.item, "emission", point)
	var operator: Dictionary = draft.read(task.actor, ["identity", "body_limits", "stress_limits", "placement"])
	if not operator.has("identity"):
		return reject("missing_operator")
	if task.actor != task.host and operator.placement.get("host") != task.host:
		return reject("not_operating")
	for field in ["body_limits", "stress_limits"]:
		for limitation in operator.get(field, {}).values():
			if limitation.get("blocks", []).has("transmit"):
				return reject("interrupted")
	var contributions = equipment.complete(job, point, at)
	if contributions == null:
		return reject("unavailable")
	draft.valid_until = task.until
	draft.require("E5")
	for part in contributions:
		draft.include(part)
	draft.deliver("B1", {"emission": draft.key, "message": task.message, "actor": task.actor, "item": task.item})
	return {"group": draft}

func collect() -> void:
	for letter in facts.inbox():
		var ref_key: String = "claim/" + letter.id
		var prior: Dictionary = result(ref_key)
		if prior.status != "pending":
			submit(ref_key, facts.cursor().at, {"op": "claim", "letter": letter, "item": letter.subject}, prior.get("generation", 0))

func settled(job: Dictionary, reply: Dictionary) -> void:
	if reply.status != "applied":
		return
	if job.data.op == "claim":
		var letter: Dictionary = job.data.letter
		_outgoing[letter.data.emission] = letter.duplicate(true)
	else:
		collect()

func outgoing() -> Array:
	return _outgoing.values().duplicate(true)

func capture() -> Dictionary:
	return _outgoing.duplicate(true)

func restore(state: Dictionary) -> bool:
	_outgoing = state.duplicate(true)
	return true
