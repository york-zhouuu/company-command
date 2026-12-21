extends "../runtime/work.gd"
## D2. Physical use and tickets have independent histories.
const Feedback = preload("personal_feedback.gd")
var feedback = Feedback.new("D2")
var media = preload("resource_use.gd").new()
var _stops := {}
var authority
var passage

static func declaration() -> Dictionary:
	return {"version": 3, "fields": {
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

# A rejected reservation has no sensory meaning. Only E3's interruption
# of an actual, authorized approach can establish this opportunity to wait.
func interrupted(progress: Dictionary, point: Dictionary) -> bool:
	var actor: String = progress.actor
	var permit: Dictionary = facts.read(progress.slot, ["reservation"]).get("facts", {}).get("reservation", {})
	if permit.get("token") != progress.token or permit.get("holder") != actor or point.at > permit.until:
		return false
	if not facts.confirmed(actor, progress):
		return false
	feedback.record(actor, progress, "blocked", point.at, point, progress)
	_stops[actor] = {"effect": progress.effect.duplicate(), "root": progress.root.duplicate(),
		"seq": point.seq, "to": point.at, "slot": progress.slot, "token": progress.token, "until": permit.until}
	return true

# Waiting is a chosen use of an unredeemed permit. It lasts only while
# the person stays there. No permission failure schedules it automatically.
func wait_here(id: String, actor: String, token: String, until: int) -> Dictionary:
	if not facts.accepting_input():
		return {"status": "unavailable"}
	var stop: Dictionary = _stops.get(actor, {})
	var point: Dictionary = facts.cursor()
	if stop.get("token") != token or until > stop.until or until <= point.at or not _holding(actor, stop):
		return {"status": "obsolete"}
	if stop.has("waiting") and result(stop.waiting).status == "pending":
		return {"status": "already_waiting"}
	var ticket := submit(id, until, {"op": "wait", "actor": actor, "stop": stop}, 0, true)
	if ticket.status == "scheduled":
		stop.waiting = id
	return ticket

func _holding(actor: String, stop: Dictionary) -> bool:
	var point: Dictionary = facts.cursor()
	var initial := {"run": point.run, "seq": stop.seq, "at": stop.to}
	var permit: Dictionary = facts.read(stop.slot, ["reservation"]).get("facts", {}).get("reservation", {})
	if permit.get("token") != stop.token or permit.get("holder") != actor or point.at > permit.until:
		return false
	var moved: Dictionary = facts.changes(actor, ["placement", "present"], initial, point, 1)
	return moved.status == "ok" and moved.changes.is_empty()

func limit(_job: Dictionary, _start: int, through: int, _plans: Array) -> int:
	return through

func prepare(job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	if task.op == "wait":
		if not _holding(task.actor, task.stop):
			return reject("obsolete")
		return {"result": {"status": "applied", "at": at}, "continue": at < job.due, "after_physics": true}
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
		if request.has("passive") or request.has("suspended"):
			return reject("invalid_approach")
		if not request.get("participants",[]).is_empty() and request.has("action"):
			var agreement: Dictionary = authority.agreement(request.action)
			if agreement.is_empty() or agreement.until < grant.until or agreement.intent.actor != task.actor or agreement.intent.slot != task.slot:
				return reject("consent_required")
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
	if job.data.op == "wait":
		var stop: Dictionary = job.data.stop
		var actor: String = job.data.actor
		if reply.status == "applied":
			var point: Dictionary = facts.cursor()
			var start := {"run": point.run, "seq": stop.seq, "at": stop.to}
			var changes: Dictionary = facts.changes(actor, ["placement", "present"], start, point, 1)
			if changes.status != "ok" or not changes.changes.is_empty():
				reply.status = "interrupted"
			else:
				feedback.record(actor, job, "waiting", job.start, point, stop)
		return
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

func motion_permission(id: String, task: Dictionary, at: int, risk: float) -> Dictionary:
	if task.choice.has("passive") or task.choice.has("suspended") or not task.choice.get("participants",[]) is Array:
		return {"status":"invalid_permission"}
	for actor in [task.actor]+task.choice.get("participants",[]):
		if not actor is String or actor.is_empty():
			return {"status":"invalid_permission"}
		if media.busy(actor,"move"):
			return {"status":"busy"}
		var row: Dictionary = facts.read(actor,["identity","body_limits","stress_limits"]).get("facts",{})
		if not row.has("identity") or not preload("../people/sensory_limits.gd").resolve(row).awake:
			return {"status":"interrupted"}
	var grant := {"token":id,"until":task.samples.back().at}
	if task.enter:
		grant = _permission(task.actor,task.slot,task.token,task.choice,at)
		if grant.is_empty():
			return {"status":"obsolete_permit"}
	var frame := Transform3D.IDENTITY
	if not task.enter and not task.choice.get("participants",[]).is_empty():
		var location: Dictionary = facts.position(task.slot,facts.cursor())
		if location.status != "ok":
			return {"status":"missing_basis"}
		frame = Transform3D(location.pose.basis,location.pose.point)
	var limit: int = authority.joint_until(id,task,risk,grant.until,frame)
	if limit < at:
		return {"status":"consent_required"}
	return {"status":"permitted","token":grant.token,"until":limit}

func release_motion(id: String) -> void:
	authority.release_motion(id)

func _permission(actor: String, slot: String, token: String, choice: Dictionary, at: int) -> Dictionary:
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

func capture() -> Dictionary:
	return {"feedback": feedback.capture(), "stops": _stops.duplicate(true)}

func restore(saved: Dictionary) -> bool:
	if not saved.get("stops") is Dictionary or not feedback.restore(saved.get("feedback", {}), facts):
		return false
	for actor in saved.stops:
		var stop = saved.stops[actor]
		if not stop is Dictionary or not stop.get("slot") is String or not stop.get("token") is String or not stop.get("until") is int:
			return false
		if not facts.confirmed(actor, stop):
			return false
	_stops = saved.stops.duplicate(true)
	return true

func close() -> void:
	feedback.close()
	_stops.clear()
	authority = null
	passage = null

func assistance() -> Dictionary:
	return {"claim":media.claim,"release":media.release.bind(""),"redeem":redeem,"scope":movement_scope}
