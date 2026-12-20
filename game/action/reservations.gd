extends "../runtime/work.gd"
## D2. Physical use and tickets have independent histories.
var authority
var passage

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

func reserve(id: String, actor: String, slot: String, until: int, order := "", personal := true, approach: Dictionary = {}) -> Dictionary:
	return submit(id, facts.cursor().at, {"op": "reserve", "slot": slot, "actor": actor,
		"until": until, "order": order, "personal": personal, "approach": approach})

func transfer(id: String, slot: String, token: String, recipient: String, approach: Dictionary = {}) -> Dictionary:
	return submit(id, facts.cursor().at, {"op": "transfer", "slot": slot, "actor": recipient, "token": token, "approach": approach})

func withdraw(id: String, slot: String, token: String, actor: String) -> Dictionary:
	return submit(id, facts.cursor().at, {"op": "withdraw", "slot": slot, "actor": actor, "token": token})

func prepare(job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	var point: Dictionary = facts.cursor() if task.op == "expire" else basis(job)
	var draft = facts.begin(job.id, task.slot, task.op, point)
	var row: Dictionary = draft.read(task.slot, ["reservation", "capacity", "members", "passage"])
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
	grant.erase("approach")
	if row.has("passage") or not task.approach.is_empty():
		if task.approach.is_empty() or passage == null:
			return reject("approach_required")
		var request: Dictionary = task.approach.duplicate(true)
		var scope := movement_scope(task.actor, request, grant.until)
		request.merge({"id": job.id, "actor": task.actor, "resource": task.slot, "version": 1,
			"generation": job.generation, "until": grant.until, "authorization": draft.key, "scope": scope}, true)
		var answer: Dictionary = passage.assess(facts.cursor(), request)
		if answer.status != "clear":
			passage.cancel(task.actor, job.id, job.generation)
			return reject(answer.status)
		grant.approach = {"at": at, "seq": answer.point.seq, "constraints": answer.constraints,
			"revision": answer.revision, "capacity": answer.capacity}
	grant.token = draft.key
	draft.set_fact(task.slot, "reservation", grant)
	return {"group": draft}

func settled(job: Dictionary, reply: Dictionary) -> void:
	if job.data.op in ["transfer", "reserve"] and not job.data.approach.is_empty() and passage != null:
		if reply.status == "applied":
			passage.adopt(job.data.actor, job.id, job.generation, str(reply.seq))
		else:
			passage.cancel(job.data.actor, job.id, job.generation)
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

func movement_scope(actor: String, choice: Dictionary, through: int) -> Dictionary:
	return authority.authorized_scope(actor, choice.get("action", ""), choice, through)

func permission(actor: String, slot: String, token: String, choice: Dictionary, at: int) -> Dictionary:
	var grant: Dictionary = facts.read(slot, ["reservation"]).get("facts", {}).get("reservation", {})
	if grant.get("token") != token or grant.get("holder") != actor or grant.until < at:
		return {}
	if grant.has("approach"):
		var constraints: Dictionary = grant.approach.constraints
		for name in ["formation", "direction", "method"]:
			if constraints[name] != choice.get(name):
				return {}
		if constraints.participants != choice.get("participants", []) or constraints.units != choice.get("units", 1):
			return {}
	return {"until": grant.until, "token": grant.token}
