extends "../runtime/work.gd"
## D2. Physical use and tickets have independent histories.
var authority

static func declaration() -> Dictionary:
	return {"version": 2, "fields": {
		"reservation": {"type": TYPE_DICTIONARY, "authorize": _authorized},
		"capacity": {"type": TYPE_INT, "minimum": 1}}}

static func _authorized(_role: String, row: Dictionary, value: Dictionary, contributors: Array) -> bool:
	var current: Dictionary = row.get("reservation", {})
	if not row.has("capacity"):
		return false
	if value.is_empty() or current.is_empty() or value.holder == current.holder:
		return true
	return contributors.has("D1")

func reserve(id: String, actor: String, slot: String, until: int, order := "", personal := true) -> Dictionary:
	return submit(id, facts.cursor().at, {"op": "reserve", "slot": slot, "actor": actor,
		"until": until, "order": order, "personal": personal})

func transfer(id: String, slot: String, token: String, recipient: String) -> Dictionary:
	return submit(id, facts.cursor().at, {"op": "transfer", "slot": slot, "actor": recipient, "token": token})

func withdraw(id: String, slot: String, token: String, actor: String) -> Dictionary:
	return submit(id, facts.cursor().at, {"op": "withdraw", "slot": slot, "actor": actor, "token": token})

func prepare(job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	var point: Dictionary = facts.cursor() if task.op == "expire" else basis(job)
	var draft = facts.begin(job.id, task.slot, task.op, point)
	var row: Dictionary = draft.read(task.slot, ["reservation", "capacity", "members"])
	if not row.has("capacity"):
		return reject("not_a_resource")
	var grant: Dictionary = row.get("reservation", {})
	if task.op != "reserve" and grant.get("token") != task.token:
		return reject("obsolete")
	if task.op in ["expire", "withdraw"]:
		if task.op == "withdraw" and grant.holder != task.actor:
			return reject("not_authorized")
		if task.op == "expire" and grant.until >= at:
			return reject("not_due")
		draft.set_fact(task.slot, "reservation", {})
		return {"group": draft}
	if row.get("members", []).size() >= row.capacity:
		return reject("occupied")
	var actor: Dictionary = draft.read(task.actor, ["identity", "duties"])
	if not actor.has("identity"):
		return reject("missing_actor")
	if task.op == "transfer":
		if grant.until < at:
			return reject("expired")
		var proof = authority.contribute(job, grant, point)
		if proof == null:
			return reject("consent_required")
		draft.include(proof)
		draft.require("D1")
		grant.holder = task.actor
	else:
		if not grant.is_empty() and grant.until >= at:
			return reject("reserved")
		if task.until < at:
			return reject("expired")
		grant = {"holder": task.actor, "until": task.until, "order": task.order, "personal": task.personal}
	grant.token = draft.key
	draft.set_fact(task.slot, "reservation", grant)
	return {"group": draft}

func settled(job: Dictionary, reply: Dictionary) -> void:
	if reply.status != "applied" or not job.data.op in ["transfer", "reserve"]:
		return
	var slot: String = job.data.slot
	var grant: Dictionary = facts.read(slot, ["reservation"]).facts.reservation
	reply.token = grant.token
	# Inclusive validity. Only this generation can expire itself.
	if grant.until < 9223372036854775807:
		submit("expiry/" + grant.token, grant.until + 1, {"op": "expire", "slot": slot, "token": grant.token})

func redeem(id: String, actor: String, slot: String, token: String, point: Dictionary):
	var draft = facts.begin(id, slot, "redeem", point)
	var row: Dictionary = draft.read(slot, ["reservation", "capacity", "members"])
	var permit: Dictionary = row.get("reservation", {})
	if permit.get("token") != token or permit.get("holder") != actor:
		return null
	draft.valid_until = permit.until
	draft.beneficiary = actor
	draft.require("E3")
	draft.set_fact(slot, "reservation", {})
	return draft
