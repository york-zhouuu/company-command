extends "../runtime/work.gd"
const Deadlines = preload("../core/deadlines.gd")
## D2. Physical use and tickets have independent histories.
const Feedback = preload("personal_feedback.gd")
var feedback = Feedback.new("D2")
var _media = preload("resource_use.gd").new()
var _stops := {}
const Seat = preload("../vehicles/seat.gd")
var authority: Dictionary
var passage

func _init(grant: Dictionary) -> void:
	authority = grant

func configure_batch(wake: Callable, budgets: Callable, terms: Callable) -> void:
	_media.request_round = wake
	_media.budgets = budgets
	_methods = terms

var _methods: Callable

func withdrawal(key: String, ids: Array, point: Dictionary) -> bool:
	var parts := []
	for slot in facts.reserved_slots():
		var grant: Dictionary = facts.read(slot,["reservation"],point).facts.reservation
		var users: Array = [slot,grant.holder]+grant.get("assistance",{}).get("team",[])
		users.append_array(grant.get("approach",{}).get("constraints",{}).get("participants",[]))
		if not users.any(func(id): return id in ids): continue
		var part = facts.begin(key,slot,"withdraw_reservation",point)
		part.set_fact(slot,"reservation",{})
		part.record = {"token":grant.token}
		parts.append(part)
	return facts.deposit_exit(key,parts)

func _departed(data: Dictionary) -> bool:
	var names: Array = [data.get("actor",""),data.get("slot",data.get("stop",{}).get("slot",""))]
	names.append_array(data.get("approach",{}).get("participants",[]))
	names.append_array(data.get("assistance",{}).get("plan",{}).get("team",[]))
	return names.any(func(id): return id!="" and facts.read(id,[]).status=="retired")

func _obsolete(data: Dictionary) -> bool:
	if data.op=="wait": return not _holding(data.actor,data.stop)
	if data.op=="expire":
		return facts.read(data.slot,["reservation"]).get("facts",{}).get("reservation",{}).get("token")!=data.token
	return _departed(data)

func adjudicate(point: Dictionary, serial: int) -> String:
	for actor in _stops.keys():
		if not _holding(actor,_stops[actor]): _stops.erase(actor)
	for job in clock.pending_work().values():
		if _obsolete(job.data) and cancel(result(job.id))=="cancelled" and job.data.has("lease"):
			_media.release(job.id,job.data.lease,"reservation")
	for id in _offers.keys():
		var input: Dictionary = _offers[id]
		var row: Dictionary = facts.read(input.slot,["kind","capacity","reservation","members","hull"],point)
		var fields: Dictionary = row.get("facts",{})
		if row.status=="missing_basis": continue
		if not _departed(input) and row.status=="present" and Seat.admission(fields,true)=="ok" and fields.get("reservation",{}).get("until",-1)<point.at and fields.get("members",[]).size()<fields.get("capacity",0): continue
		_offers.erase(id)
		_media.cancel(id,"reservation")
		_declined[id] = {"status":"unavailable"}
		_media.request_round.call()
	return _media.settle(point,serial)

func bind_assessment(port) -> void:
	passage = port

func movement(released: Callable, notify: Callable) -> Dictionary:
	_media.movement_released = released
	_media.bind_movement(notify)
	var uses := resources("movement")
	uses.merge({"watch":_media.watch,"transfer":transfer,"reserve":reserve,"withdraw":withdraw,"result":reservation_result,"cancel":cancel_reservation,
		"admission":admission,"motion_permission":motion_permission,"movement_scope":movement_scope,
		"redeem":redeem,"interrupted":interrupted,"release_motion":authority.release_motion,
		"available":_available,"claims":_joint_claims})
	return uses

func _available(actors: Array) -> bool:
	return not actors.any(func(actor): return _media.busy(actor,"move"))

func _joint_claims() -> Dictionary:
	var pending := {}
	for id in _offers:
		var task: Dictionary = _offers[id]
		if not task.has("assistance"):
			pending[id] = {"action":task.approach.action,"slot":task.slot,"actor":task.actor,"until":task.until}
	for job in clock.pending_work().values():
		var task: Dictionary = job.data
		if task.get("op") == "reserve" and not task.has("assistance") and task.get("approach",{}).has("action"):
			var id = task.approach.get("action")
			pending[job.id] = {"action":id,"slot":task.slot,"actor":task.actor,"until":task.until}
	return pending

var importing := false
var _restored := {}

func _media_restore(saved: Dictionary, actions: Dictionary, channels: Dictionary, owner: String) -> bool:
	if not importing or _restored.has(owner): return false
	_restored[owner] = true
	return _media.restore(saved,actions,channels,owner)

func media_for(owner: String) -> Dictionary:
	return {"observe":_media.observe_media.bind(owner),"reserve":_media.media.bind(owner),"cancel":_media.cancel.bind(owner),"release":_media.release.bind(owner),
		"capture":_media.capture.bind(owner),"restore":_media_restore.bind(owner)}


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

func reserve(id: String, actor: String, slot: String, until: int, order := "", personal := true, approach: Dictionary = {}, budget := {}) -> Dictionary:
	return _apply_for(id, {"op": "reserve", "slot": slot, "actor": actor,
		"until": until, "order": order, "personal": personal, "approach": approach},budget)

func transfer(id: String, slot: String, token: String, recipient: String, approach: Dictionary = {}, previous := 0) -> Dictionary:
	return submit(id, facts.cursor().at, {"op": "transfer", "slot": slot, "actor": recipient, "token": token, "approach": approach},previous)

func withdraw(id: String, slot: String, token: String, actor: String) -> Dictionary:
	return submit(id, facts.cursor().at, {"op": "withdraw", "slot": slot, "actor": actor, "token": token})

# A rejected reservation has no sensory meaning. Only E3's interruption
# of an actual, authorized approach can establish this opportunity to wait.
func interrupted(progress: Dictionary, point: Dictionary) -> bool:
	var actor: String = progress.actor
	var permit: Dictionary = facts.read(progress.slot, ["reservation"]).get("facts", {}).get("reservation", {})
	if permit.get("token") != progress.token or permit.get("holder") != actor or not Deadlines.through(point.at,permit.until):
		return false
	if not facts.confirmed(actor, progress):
		return false
	if progress.get("trace",{}).has(actor): progress.trace[actor].outcome = "blocked"
	feedback.record(actor, progress, "blocked", point.at, point, progress)
	var term: int = authority.term.call(actor)
	if term <= 0:
		return false
	var previous := result(JSON.stringify(["wait",actor]))
	if previous.status == "pending":
		cancel(previous)
	_stops[actor] = {"trace":progress.get("trace",{}).duplicate(true),"action":progress.id.trim_prefix("joint/"),"term":term,"effect": progress.effect.duplicate(), "root": progress.root.duplicate(),
		"seq": point.seq, "to": point.at, "slot": progress.slot, "token": progress.token, "until": permit.until}
	return true

# Waiting is a chosen use of an unredeemed permit. It lasts only while
# the person stays there. No permission failure schedules it automatically.
func wait_here(actor: String, action: String, vote: Dictionary) -> String:
	var stop: Dictionary = _stops.get(actor, {})
	if stop.get("action") != action or stop.term != vote.term:
		return "obsolete"
	var id := JSON.stringify(["wait",actor])
	var prior := result(id)
	if vote.until == 0:
		# A withdrawal can arrive before the original decision.
		return cancel(prior) if prior.status == "pending" else "cancelled"
	if vote.until > stop.until or vote.until <= facts.cursor().at or not _holding(actor, stop):
		return "obsolete"
	var ticket := submit(id,vote.until,{"op":"wait","actor":actor,"stop":stop,"vote":vote},prior.get("generation",0),true)
	return ticket.status

func _holding(actor: String, stop: Dictionary) -> bool:
	if authority.term.call(actor) != stop.term:
		return false
	var point: Dictionary = facts.cursor()
	var initial := {"run": point.run, "seq": stop.seq, "at": stop.to}
	var permit: Dictionary = facts.read(stop.slot, ["reservation"]).get("facts", {}).get("reservation", {})
	if permit.get("token") != stop.token or permit.get("holder") != actor or not Deadlines.through(point.at,permit.until):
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
	var row: Dictionary = draft.read(task.slot, ["kind","reservation", "capacity", "members", "passage","hull"])
	if not row.has("capacity"):
		return reject("missing_basis" if draft.error == "missing_basis" else "not_a_resource")
	var grant: Dictionary = row.get("reservation", {})
	if task.op != "reserve" and grant.get("token") != task.token:
		return reject("obsolete")
	if task.op in ["expire", "withdraw"]:
		if task.op == "withdraw" and grant.holder != task.actor:
			return reject("not_authorized")
		if task.op == "expire" and Deadlines.through(at,grant.until):
			return reject("not_due")
		draft.set_fact(task.slot, "reservation", {})
		return {"group": draft}
	var admitted := Seat.admission(row,true)
	if admitted!="ok": return reject(admitted)
	if row.get("members", []).size() >= row.capacity:
		return reject("occupied")
	var actor: Dictionary = draft.read(task.actor, ["identity", "duties"])
	if not actor.has("identity"):
		return reject("missing_basis" if draft.error == "missing_basis" else "missing_actor")
	if task.op == "transfer":
		if not Deadlines.through(at,grant.until):
			return reject("expired")
		var proof = authority.contribute.call(job, grant, point)
		if proof == null:
			return reject("consent_required")
		draft.include(proof)
		draft.require("D1")
		grant.holder = task.actor
	else:
		if not grant.is_empty() and Deadlines.through(at,grant.until):
			return reject("reserved")
		if not Deadlines.through(at,task.until):
			return reject("expired")
		grant = {"holder": task.actor, "until": task.until, "order": task.order, "personal": task.personal}
	grant.erase("approach")
	if task.has("assistance"):
		var source: Dictionary = task.assistance
		var decision: Dictionary = authority.step.call(source.action,source.plan,source.index,at)
		if decision.is_empty() or source.plan.patient!=task.actor or source.plan.slot!=task.slot: return reject("consent_required")
		grant.until = mini(grant.until,decision.until)
		grant.assistance = {"id":source.action,"version":source.plan.get("revision",1),"step":source.index,"team":source.plan.team.duplicate()}
	if row.has("passage") or task.op=="transfer" or not task.approach.is_empty():
		if task.approach.is_empty() or passage == null:
			return reject("approach_required")
		var request: Dictionary = task.approach.duplicate(true)
		if not task.has("assistance") and (request.has("passive") or request.has("suspended")):
			return reject("invalid_approach")
		if not task.has("assistance") and request.has("action"):
			var agreement: Dictionary = authority.agreement.call(request.action)
			if agreement.is_empty() or agreement.intent.actor != task.actor or agreement.intent.slot != task.slot:
				return reject("consent_required")
			if agreement.intent.has("reservation"):
				grant.reference = agreement.intent.reservation
				grant.term = agreement.appointments[task.actor]
			elif task.op=="transfer": return reject("consent_required")
			grant.until = mini(grant.until,agreement.until)
			if not request.get("to") is int or grant.until < request.to:
				return reject("expired")
		var operator: String = task.assistance.plan.team.front() if task.has("assistance") else task.actor
		var scope := movement_scope(operator, request, grant.until)
		request.merge({"id": job.id, "actor": operator, "resource": task.slot, "version": 1,
			"generation": job.generation, "until": grant.until, "authorization": draft.key, "scope": scope}, true)
		var answer: Dictionary = passage.assess(facts.cursor(), request)
		if answer.status != "clear":
			passage.cancel(operator, job.id, job.generation)
			return reject(answer.status)
		grant.approach = {"at": at, "seq": answer.point.seq, "constraints": answer.constraints,
			"revision": answer.revision, "capacity": answer.capacity}
	grant.token = draft.key
	if grant.has("assistance"):
		draft.record.issued_seat = {"holder":grant.holder,"token":grant.token,"until":grant.until,"assistance":grant.assistance.duplicate(true)}
	draft.set_fact(task.slot, "reservation", grant)
	return {"group": draft}

func settled(job: Dictionary, reply: Dictionary) -> void:
	if job.data.has("lease"): _media.release(job.id,job.data.lease,"reservation")
	if job.data.op == "wait":
		var stop: Dictionary = job.data.stop
		var actor: String = job.data.actor
		if reply.status == "applied":
			var point: Dictionary = facts.cursor()
			if not _holding(actor,stop):
				reply.status = "interrupted"
			else:
				job.trace = stop.get("trace",{})
				if job.trace.has(actor): job.trace[actor].outcome = "waiting"
				feedback.record(actor, job, "waiting", job.start, point, stop)
		return
	if job.data.op in ["transfer", "reserve"] and not job.data.approach.is_empty() and passage != null:
		var operator: String = job.data.assistance.plan.team.front() if job.data.has("assistance") else job.data.actor
		if reply.status == "applied":
			passage.adopt(operator, job.id, job.generation, str(reply.seq))
		else:
			passage.cancel(operator, job.id, job.generation)
	if reply.status != "applied" or not job.data.op in ["transfer", "reserve"]:
		return
	var slot: String = job.data.slot
	var grant: Dictionary = facts.read(slot, ["reservation"]).facts.reservation
	reply.token = grant.token
	reply.granted_until = grant.until
	# Inclusive validity. Only this generation can expire itself.
	if grant.until < 9223372036854775807:
		submit("expiry/" + grant.token, grant.until + 1, {"op": "expire", "slot": slot, "token": grant.token})

static func _redemption(row: Dictionary, actor: String, token: String, through: int, care: Dictionary) -> String:
	var reason := Seat.admission(row,true)
	if reason!="ok": return reason
	var permit: Dictionary = row.get("reservation",{})
	if permit.get("assistance",{})!=care or permit.get("token")!=token or permit.get("holder")!=actor:
		return "obsolete_permit"
	return "ok" if Deadlines.through(through,permit.until) else "expired"

func loading(actor: String, slot: String, token: String, point: Dictionary, through: int, care: Dictionary) -> String:
	var basis: Dictionary = facts.read(slot,["kind","reservation","capacity","hull"],point)
	if basis.status!="present": return basis.status
	return _redemption(basis.facts,actor,token,through,care)

func redeem(id: String, actor: String, slot: String, token: String, point: Dictionary, care := {}):
	var draft = facts.begin(id, slot, "redeem", point)
	var row: Dictionary = draft.read(slot, ["kind","reservation", "capacity", "members","hull"])
	if draft.error!="": return {"status":draft.error}
	var reason := _redemption(row,actor,token,point.at,care)
	if reason!="ok": return {"status":reason}
	var permit: Dictionary = row.reservation
	draft.valid_until = permit.until
	draft.beneficiary = actor
	draft.require("E3")
	draft.set_fact(slot, "reservation", {})
	return {"status":"ok","part":draft}

func admission(slot: String, entering: bool, cut: Dictionary) -> String:
	var basis: Dictionary = facts.read(slot,["kind","capacity","hull"],cut)
	if basis.status!="present": return basis.status
	return Seat.admission(basis.facts,entering)

func movement_scope(actor: String, choice: Dictionary, through: int) -> Dictionary:
	return authority.authorized_scope.call(actor, choice.get("action", ""), choice, through)

func motion_permission(id: String, task: Dictionary, at: int, risk: float) -> Dictionary:
	if task.choice.has("passive") or task.choice.has("suspended") or not task.choice.get("participants",[]) is Array:
		return {"status":"invalid_permission"}
	for actor in [task.actor]+task.choice.get("participants",[]):
		if not actor is String or actor.is_empty():
			return {"status":"invalid_permission"}
		var witness: Dictionary = facts.read(actor,["identity","body_limits","stress_limits"])
		if witness.status == "missing_basis":
			return {"status":"missing_basis"}
		var row: Dictionary = witness.get("facts",{})
		if not row.has("identity") or not preload("../people/sensory_limits.gd").resolve(row).awake:
			return {"status":"interrupted"}
	var state := admission(task.slot,task.enter,facts.cursor())
	if state!="ok": return {"status":state}
	if ([task.actor]+task.choice.get("participants",[])).any(func(actor):return _media.busy(actor,"move",id)):
		return {"status":"busy"}
	var grant := {"token":id,"until":task.samples.back().at}
	if task.enter:
		grant = _permission(task.actor,task.slot,task.token,task.choice,at)
		if grant.is_empty():
			return {"status":"obsolete_permit"}
	var frame := Transform3D.IDENTITY
	if not task.enter:
		var location: Dictionary = facts.position(task.slot,facts.cursor())
		if location.status != "ok":
			return {"status":"missing_basis"}
		frame = Transform3D(location.pose.basis,location.pose.point)
	var limit: int = authority.joint_until.call(id,task,risk,grant.until,frame)
	if limit < at:
		return {"status":"consent_required"}
	return {"status":"permitted","token":grant.token,"until":limit}

func _permission(actor: String, slot: String, token: String, choice: Dictionary, at: int) -> Dictionary:
	var grant: Dictionary = facts.read(slot, ["reservation"]).get("facts", {}).get("reservation", {})
	if grant.get("token") != token or grant.get("holder") != actor or not Deadlines.through(at,grant.until):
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
	return {"feedback": feedback.capture(), "stops": _stops.duplicate(true),"offers":_offers.duplicate(true)}

func restore(saved: Dictionary) -> bool:
	if not saved.get("stops") is Dictionary or not feedback.restore(saved.get("feedback", {}), facts):
		return false
	for actor in saved.stops:
		var stop = saved.stops[actor]
		if not stop is Dictionary or not stop.get("action") is String or not stop.get("slot") is String or not stop.get("token") is String or not stop.get("until") is int:
			return false
		if not stop.get("term") is int or stop.term < 1 or not facts.confirmed(actor, stop) or not _holding(actor,stop):
			return false
	for job in clock.pending_work().values():
		var data: Dictionary = job.data
		if _departed(data): return false
		if data.get("op") != "wait":
			continue
		var actor = data.get("actor")
		if not actor is String or not data.get("vote") is Dictionary or not saved.stops.has(actor) or saved.stops[actor] != data.get("stop"):
			return false
		if job.id != JSON.stringify(["wait",actor]) or not job.continuous or job.due != data.vote.get("until") or job.due > data.stop.until:
			return false
		if data.vote.get("term") != data.stop.term or not authority.wait_version.call(actor,data.stop.action,data.vote):
			return false
	for id in saved.get("offers",{}):
		var row: Dictionary = saved.offers[id]
		if _departed(row) or not importing or row.get("op")!="reserve" or row.has("lease") or row.get("until",-1)<facts.cursor().at: return false
		if clock.pending_work().has(id) or _apply_for(id,row).status!="scheduled": return false
	_stops = saved.stops.duplicate(true)
	return true

func close() -> void:
	_media.close()
	_offers.clear()
	_declined.clear()
	feedback.close()
	_stops.clear()
	authority.clear()
	passage = null

func resources(use: String) -> Dictionary:
	var operations := {"listen":_media.listen.bind(use),"request":_media.request.bind(use),"cancel_claim":_media.cancel.bind(use),
		"recover":_media.recover.bind(use),"release":_media.release.bind(use)}
	if use=="E3.equipment":
		operations.narrow = _media.narrow.bind(use)
		operations.retained = _media.retained.bind(use)
	return operations

func assistance() -> Dictionary:
	var uses := resources("assistance")
	uses.merge({"narrow":_media.narrow.bind("assistance"),"reserve":assist,"cancel":cancel_reservation,"result":reservation_result,"withdraw":withdraw,"admission":admission,"loading":loading,"redeem":redeem,"scope":movement_scope})
	return uses

# An invalidated claim never clears the E3 occupant relation.
func invalidate(key: String,slot: String,cut: Dictionary):
	var part = facts.begin(key,slot,"support_withdrawn",cut)
	var grant: Dictionary = part.read(slot,["reservation"]).get("reservation",{})
	if grant.is_empty(): return null
	part.set_fact(slot,"reservation",{})
	part.record = {"token":grant.token,"reason":"support"}
	return part

func assist(id: String, action: String, plan: Dictionary, index: int, approach: Dictionary, budget: Dictionary, paid: Array) -> Dictionary:
	if plan.patient in plan.team or approach.get("passive")!=plan.patient: return {"status":"invalid_approach"}
	return _apply_for(id,{"op":"reserve","slot":plan.slot,"actor":plan.patient,"until":plan.until,
		"personal":false,"order":"","approach":approach,"assistance":{"action":action,"plan":plan,"index":index,"paid":paid.duplicate()}},budget)

var _offers := {}
var _declined := {}

func _apply_for(id: String, input: Dictionary, budget := {}) -> Dictionary:
	if _offers.has(id): return {"status":"scheduled"}
	var now: int = facts.cursor().at
	var basis_row: Dictionary = facts.read(input.slot,["capacity","members","reservation","kind","hull"])
	if basis_row.status!="present": return {"status":basis_row.status}
	var checked := Seat.admission(basis_row.facts,true)
	if checked!="ok": return {"status":checked}
	var grant: Dictionary = basis_row.facts.get("reservation",{})
	if not grant.is_empty() and grant.until>=now: return {"status":"reserved"}
	if basis_row.facts.get("members",[]).size()>=basis_row.facts.capacity: return {"status":"occupied"}
	_offers[id] = input.duplicate(true)
	var source: Dictionary = input.get("assistance",{})
	var eligible := func():
		if not _offers.has(id) or input.until<facts.cursor().at: return false
		if source.is_empty():
			var decision: Dictionary = authority.agreement.call(input.approach.action)
			return not decision.is_empty() and decision.intent.actor==input.actor and decision.intent.slot==input.slot
		return not authority.step.call(source.action,source.plan,source.index,facts.cursor().at).is_empty()
	var ref := budget.duplicate()
	var original := eligible
	eligible = func():
		if not original.call(): return false
		var plan: Dictionary
		var name: String
		var index := 0
		var facts_needed := {}
		if source.is_empty():
			name = input.approach.action
			plan = authority.agreement.call(name).get("intent",{})
			if plan.is_empty(): return false
		else:
			name = source.action
			plan = source.plan
			index = source.index
			var rule: Dictionary = _methods.call("rescue","",plan.method)
			if rule.get("version")!=plan.version or index>=rule.steps.size(): return false
			facts_needed = rule.steps[index]
			if not source.get("paid",[]).is_empty():
				facts_needed = facts_needed.duplicate()
				facts_needed.erase("cost")
		var duration: int = input.approach.to-input.approach.from+facts_needed.get("hold",0)
		var refreshed: Dictionary = authority.seat_budget.call(id,name,plan,index,duration,facts_needed)
		ref.clear()
		ref.merge(refreshed)
		return not ref.is_empty()
	if importing:
		if not _media.restore_dispute(id,[["reservation",input.slot]],eligible,_accept.bind(id),"reservation",ref): return {"status":"obsolete"}
	else:
		_media.request(id,[["reservation",input.slot]],eligible,_accept.bind(id),ref,"reservation")
	return {"status":"scheduled"}

func _accept(granted: bool, generation: int, id: String) -> String:
	if not _offers.has(id): return "returned"
	var input: Dictionary = _offers[id]
	if not granted and input.until>=facts.cursor().at:
		return "waiting"
	_offers.erase(id)
	if granted and input.approach.get("from")!=facts.cursor().at:
		_declined[id] = {"status":"reconsider"}
		_media.request_round.call()
		return "returned"
	if granted:
		input.lease = generation
		var ticket := submit(id,facts.cursor().at,input,result(id).get("generation",0))
		if ticket.status=="scheduled": return "accepted"
		_declined[id] = ticket
	else: _declined[id] = {"status":"disputed"}
	_media.request_round.call()
	return "returned"

func reservation_result(id: String) -> Dictionary:
	if _offers.has(id): return {"status":"pending","id":id,"due":facts.cursor().at}
	if _declined.has(id):
		var failure: Dictionary = _declined[id]
		_declined.erase(id)
		return failure
	return result(id)

func cancel_reservation(ticket: Dictionary) -> String:
	var id: String = ticket.get("id","")
	if _offers.erase(id):
		_media.cancel(id,"reservation")
		return "cancelled"
	return cancel(ticket)

func end_import() -> void:
	importing = false
	_media.retire()

func media_claims(owner: String) -> Dictionary:
	return _media.capture(owner)
