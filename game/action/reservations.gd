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
var _contact: Callable
var _tool: Callable
var _current: Callable
var _adoptions := {}

func configure_field(contact: Callable, anatomy: Callable, operation: Callable, tool: Callable, current: Callable) -> void:
	_contact = contact
	_media.anatomy = anatomy
	_media.ticket = eligible_ticket
	_media.original_ticket = _original_ticket
	_media.conflict = operation
	_tool = tool
	_current = current

func prior_selections(data: Dictionary, legacy: bool) -> void:
	_media.prior(data,legacy,facts.cursor())

func _first_use(id: String, people: Dictionary, commit := true) -> bool:
	var cut: Dictionary = facts.cursor()
	var fresh := {}
	for actor in people:
		var rev: int = people[actor]
		var source: Dictionary = authority.submission.call(id,actor,rev)
		if source.is_empty(): return false
		var key := JSON.stringify([id,actor,source.term,rev])
		if source.has("adopted"):
			if _adoptions.get(key,{}).get("seq")!=source.adopted.seq: return false
			continue
		if source.until<=cut.at or source.packets.is_empty() or not source.packets.all(func(p):return _current.call(p)):
			return authority.adopt_submission.call(id,actor,rev,cut,false)
		fresh[key] = {"actor":actor,"packets":source.packets}
	if not commit: return true
	for key in fresh:
		var actor: String = fresh[key].actor
		if not authority.adopt_submission.call(id,actor,people[actor],cut,true,fresh[key].packets): return false
		_adoptions[key] = {"at":cut.at,"seq":cut.seq}
	return true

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
	for key in _decided_tools.keys():
		if _decided_tools[key]<point.at:
			_decided_tools.erase(key)
			_declined.erase(key)
	for slot in facts.reserved_slots():
		var grant: Dictionary = facts.read(slot,["reservation"],point).get("facts",{}).get("reservation",{})
		if not grant.has("tool") or grant.until<point.at: continue
		var access: Dictionary = _tool.call(grant.holder,slot,grant.tool,point)
		if authority.tool_current.call(grant) and access.status in ["ok","out_of_reach","handover_required"]: continue
		var key: String = "invalid/"+grant.token
		if result(key).status!="pending": withdraw(key,slot,grant.token,grant.holder)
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
		if input.has("tool"):
			if _can_reserve_tool(input,point): continue
		elif not _departed(input) and row.status=="present" and Seat.admission(fields,true)=="ok" and _ticket_allowed(id,input,fields.get("reservation",{}),point) and fields.get("members",[]).size()<fields.get("capacity",0): continue
		_offers.erase(id)
		_media.cancel(id,"reservation")
		_declined[id] = {"status":"unavailable","generation":input.get("previous",0)+1}
		_media.request_round.call()
	return _media.settle(point,serial)

func bind_assessment(port) -> void:
	passage = port

func next_at() -> int:
	return _media.next_at()

func collect_due(point: Dictionary) -> Dictionary:
	return _media.collect_due(point)

func movement(released: Callable, notify: Callable) -> Dictionary:
	_media.movement_released = released
	_media.bind_movement(notify)
	var uses := resources("movement")
	uses.merge({"tool":tool_request,"watch":_media.watch,"transfer":transfer,"reserve":reserve,"withdraw":withdraw,"result":reservation_result,"cancel":cancel_reservation,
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
		if not task.has("assistance") and not task.has("tool") and task.op=="reserve":
			pending[id] = {"action":task.approach.action,"slot":task.slot,"actor":task.actor,"until":task.until}
	for job in clock.pending_work().values():
		var task: Dictionary = job.data
		if task.get("op") == "reserve" and not task.has("tool") and not task.has("assistance") and task.get("approach",{}).has("action"):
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
	return {"version": 4, "fields": {
		"reservation": {"type": TYPE_DICTIONARY, "authorize": _authorized},
		"capacity": {"type": TYPE_INT, "minimum": 1}}}

static func _authorized(_role: String, row: Dictionary, value: Dictionary, contributors: Array) -> bool:
	var current: Dictionary = row.get("reservation", {})
	if row.get("kind")=="device":
		if value.is_empty(): return current.has("tool")
		if not value.has("tool") or value.tool.get("model")!=row.model or row.placement.get("relation")=="mounted": return false
	elif not row.has("capacity"): return false
	if value.is_empty() or current.is_empty() or value.holder == current.holder:
		return true
	return contributors.has("D1")

func reserve(id: String, actor: String, slot: String, until: int, order := "", personal := true, approach: Dictionary = {}, budget := {}) -> Dictionary:
	return _apply_for(id, {"op": "reserve", "slot": slot, "actor": actor,
		"until": until, "order": order, "personal": personal, "approach": approach},budget)

func transfer(id: String, slot: String, token: String, recipient: String, approach: Dictionary = {}, previous := 0) -> Dictionary:
	var scope: Dictionary = authority.agreement.call(id)
	if scope.get("transfer_token")!=token: return {"status":"obsolete"}
	return _apply_for(id,{"op":"transfer","slot":slot,"actor":recipient,"token":token,"approach":approach,
		"until":scope.until,"previous":previous})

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
	if not row.has("capacity") and row.get("kind")!="device":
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
	if task.has("tool"):
		if not _can_reserve_tool(task,point): return reject("obsolete_tool")
	elif row.get("kind")=="device": return reject("not_a_seat")
	else:
		var admitted := Seat.admission(row,true)
		if admitted!="ok": return reject(admitted)
		if row.get("members", []).size() >= row.capacity: return reject("occupied")
	var actor: Dictionary = draft.read(task.actor, ["identity"])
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
	if task.has("tool"):
		grant.tool = task.tool.duplicate(true)
		grant.term = authority.term.call(task.actor)
		grant.reference = task.reference
		grant.until = mini(grant.until,task.until)
		grant.source = task.source
		grant.revision = task.revision
	elif row.has("passage") or task.op=="transfer" or not task.approach.is_empty():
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
	if job.data.op in ["expire","withdraw"] and reply.status=="applied": _media.freed(job.data.slot)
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
	return {"disputes":_media.disputes(),"waiting":_media.subscriptions(),"generation":_media.sequence(),"adoptions":_adoptions.duplicate(true),"decided_tools":_decided_tools.duplicate(),"selections":_media.selections(),"feedback": feedback.capture(), "stops": _stops.duplicate(true),"offers":_offers.duplicate(true)}

func restore(saved: Dictionary) -> bool:
	_adoptions = saved.get("adoptions",{}).duplicate(true)
	_decided_tools = saved.get("decided_tools",{}).duplicate()
	var expiry := {}
	for slot in facts.reserved_slots():
		var grant: Dictionary = facts.read(slot,["reservation"]).get("facts",{}).get("reservation",{})
		if grant.is_empty() or grant.until<facts.cursor().at: return false
		if grant.until<9223372036854775807:
			expiry["expiry/"+grant.token] = {"slot":slot,"token":grant.token,"due":grant.until+1}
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
		if data.get("op")=="expire":
			if expiry.get(job.id)!={"slot":data.slot,"token":data.token,"due":job.due} or job.continuous: return false
			expiry.erase(job.id)
			continue
		if data.get("op") != "wait":
			continue
		var actor = data.get("actor")
		if not actor is String or not data.get("vote") is Dictionary or not saved.stops.has(actor) or saved.stops[actor] != data.get("stop"):
			return false
		if job.id != JSON.stringify(["wait",actor]) or not job.continuous or job.due != data.vote.get("until") or job.due > data.stop.until:
			return false
		if data.vote.get("term") != data.stop.term or not authority.wait_version.call(actor,data.stop.action,data.vote):
			return false
	if not expiry.is_empty(): return false
	for id in saved.get("offers",{}):
		var row: Dictionary = saved.offers[id]
		if row.has("tool"):
			if _departed(row) or not importing or not _offer_tool(id,row): return false
			continue
		if _departed(row) or not importing or row.get("op") not in ["reserve","transfer"] or row.has("lease") or row.get("until",-1)<facts.cursor().at: return false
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
	var operations := {"apply_for":_media.apply_for.bind(use),"assigned":_media.assigned.bind(use),"listen":_media.listen.bind(use),"request":_media.request.bind(use),"cancel_claim":_media.cancel.bind(use),
		"recover_window":_media.recover_window.bind(use),"recover":_media.recover.bind(use),"release":_media.release.bind(use)}
	if use in ["assistance","E3.equipment","E3.vehicle"]: operations.stationary = _media.stationary.bind(use)
	if use=="E3.interact":
		operations.erase("request")
		operations.erase("apply_for")
		operations.cancel_claim = _media.cancel_attempt.bind(use)
		operations.operate = operate
		operations.listen_field = listen_field
		operations.erase("recover_window")
		operations.erase("recover")
		operations.recover_field = _recover_field
		operations.resistance = resistance
		operations.unlisten = _media.cancel.bind(use)
		operations.resolve_exchange = _media.resolve_exchange.bind(use)
	if use=="E3.walk": operations.approach = approach
	if use in ["E3.equipment","E3.interact","assistance","E3.vehicle"]: operations.redeem_tool = redeem_tool.bind(use)
	if use in ["E3.equipment","E3.interact"]:
		operations.narrow = _media.narrow.bind(use)
		operations.retained = _media.retained.bind(use)
	return operations

func assistance() -> Dictionary:
	var uses := resources("assistance")
	uses.subscribed = _media.subscribed.bind("assistance")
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

func _ticket_allowed(id: String, input: Dictionary, grant: Dictionary, cut: Dictionary) -> bool:
	if input.op=="reserve": return grant.get("until",-1)<cut.at
	return grant.get("token")!=null and grant.token==input.token and grant.until>=cut.at and authority.transferable.call(id,input,grant,cut)

func _apply_for(id: String, input: Dictionary, budget := {}) -> Dictionary:
	if _offers.has(id): return {"status":"scheduled"}
	var now: int = facts.cursor().at
	var basis_row: Dictionary = facts.read(input.slot,["capacity","members","reservation","kind","hull"])
	if basis_row.status!="present": return {"status":basis_row.status}
	var checked := Seat.admission(basis_row.facts,true)
	if checked!="ok": return {"status":checked}
	var grant: Dictionary = basis_row.facts.get("reservation",{})
	if not _ticket_allowed(id,input,grant,facts.cursor()): return {"status":"reserved"}
	if basis_row.facts.get("members",[]).size()>=basis_row.facts.capacity: return {"status":"occupied"}
	_offers[id] = input
	var source: Dictionary = input.get("assistance",{})
	var eligible := func():
		if not _offers.has(id) or input.until<facts.cursor().at: return false
		var current: Dictionary = facts.read(input.slot,["reservation"]).get("facts",{}).get("reservation",{})
		if not _ticket_allowed(id,input,current,facts.cursor()): return false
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
		if input.approach.get("from")!=facts.cursor().at:
			input.reconsider = true
			return false
		var request: Dictionary = input.approach.duplicate(true)
		var actor: String = source.plan.team.front() if not source.is_empty() else input.actor
		request.merge({"id":id,"actor":actor,"resource":input.slot,"generation":0,"version":1,"authorization":id,
			"until":input.until,"scope":movement_scope(actor,request,input.until)},true)
		if passage==null or passage.preview(facts.cursor(),request).get("status")!="clear":
			input.unavailable = true
			return false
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
	if not granted and input.get("reconsider",false):
		_offers.erase(id)
		_declined[id] = {"status":"reconsider","generation":input.get("previous",0)+1}
		_media.request_round.call()
		return "returned"
	if not granted and input.has("unavailable"):
		_declined[id] = {"status":"unavailable","generation":input.get("previous",0)+1}
		_offers.erase(id)
		_media.request_round.call()
		return "returned"
	if not granted and input.op=="transfer":
		_offers.erase(id)
		_declined[id] = {"status":"disputed","generation":input.get("previous",0)+1}
		_media.request_round.call()
		return "returned"
	if not granted and input.until>=facts.cursor().at:
		return "waiting"
	_offers.erase(id)
	if granted and not input.has("tool") and input.approach.get("from")!=facts.cursor().at:
		_declined[id] = {"status":"reconsider","generation":input.get("previous",0)+1}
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

func issued() -> Dictionary:
	var grants := {}
	for slot in facts.reserved_slots():
		grants[slot] = facts.read(slot,["reservation"]).facts.reservation
	return grants

func end_import(original: Callable) -> String:
	var issue: String = _media.finish_recovery(original)
	importing = false
	_media.retire()
	return issue

func media_claims(owner: String) -> Dictionary:
	return _media.capture(owner)

var _decided_tools := {}

func tool_request(id: String, scope: Dictionary) -> void:
	var plan: Dictionary = scope.intent
	var rev: int = scope.signatures[plan.actor][1]
	var transfer_use := scope.has("transfer_token")
	var key := JSON.stringify(["tool",id,rev])
	if _offers.has(key) or _decided_tools.has(key) or result(key).status!="absent": return
	if facts.cursor().at>=scope.start_before: return
	var request := {"op":"transfer" if transfer_use else "reserve","slot":plan.slot,"actor":plan.actor,
		"reference":plan.reservation,"tool":scope.tool,"token":scope.get("transfer_token",""),"approach":{},
		"personal":scope.allocations.is_empty(),"order":plan.get("duty",""),"source":id,"revision":rev,"until":scope.until}
	if _can_reserve_tool(request,facts.cursor()) and _offer_tool(key,request):
		_decided_tools[key] = scope.until

func _can_reserve_tool(task: Dictionary, cut: Dictionary) -> bool:
	var scope: Dictionary = authority.agreement.call(task.source)
	if scope.get("tool")!=task.tool or scope.signatures.get(task.actor,[]).back()!=task.revision: return false
	if scope.intent.slot!=task.slot or cut.at>=scope.start_before or task.until<cut.at or scope.until<task.until: return false
	var current: Dictionary = facts.read(task.slot,["reservation"],cut).get("facts",{}).get("reservation",{})
	if task.op=="transfer":
		if not _ticket_allowed(task.source,task,current,cut) or current.get("token")!=task.token or scope.get("transfer_token")!=task.token or current.until<cut.at or not current.personal or not current.order.is_empty(): return false
	elif current.get("until",-1)>=cut.at: return false
	var reservation: Dictionary = task.tool.duplicate()
	reservation.reserve = true
	var item: Dictionary = _tool.call(task.actor,task.slot,reservation,cut)
	if item.status!="ok" or item.until>=0 and item.until<=cut.at: return false
	if item.until>=0: task.until = mini(task.until,item.until)
	return _access(task.actor,task.slot,task.tool,cut)

func _access(actor: String, id: String, tool: Dictionary, cut: Dictionary) -> bool:
	var target: Dictionary = facts.position(id,cut)
	if target.status!="ok": return false
	var reach := {"surface":id,"point":target.pose.point,"distance":tool.reach}
	var query := {"actor":actor,"roots":[actor],"paths":{},"from":cut.at,"to":cut.at,"pickup":true,"reach":reach}
	return _media.conflict.call(cut,query).get("reachable",false)

func _original_ticket(lease: Dictionary, rule: Dictionary) -> bool:
	var issued := {}
	var picked := {}
	var origin := {"run":facts.cursor().run,"seq":lease.at[0],"at":lease.at[1]}
	for tag in lease.declared:
		var key: Array = JSON.parse_string(tag)
		if key[0]!="device": continue
		var item: Dictionary = facts.read(key[1],["reservation","placement"],origin).get("facts",{})
		var grant: Dictionary = item.get("reservation",{})
		if not grant.has("tool") or grant.until<origin.at: continue
		if rule.get("release")==key[1] and item.placement.get("relation")=="carried" and item.placement.host==rule.operator: continue
		if grant.holder!=rule.operator: return false
		if rule.get("pickup")==key[1]: picked[key[1]] = grant.tool
		elif grant.tool.work!=rule.work or grant.tool.step!=rule.step: return false
		issued[key[1]] = grant.token
	return issued==lease.tickets and picked==lease.get("pickups",{})

func eligible_ticket(row: Dictionary) -> bool:
	if row.owner=="reservation": return true
	var rule: Dictionary = row.get("rule",{})
	for encoded in row.units:
		var key: Array = JSON.parse_string(encoded)
		if key[0]!="device": continue
		var grant: Dictionary = facts.read(key[1],["reservation"],facts.cursor()).get("facts",{}).get("reservation",{})
		if not grant.has("tool") or grant.until<facts.cursor().at: continue
		if row.owner=="E3.equipment" and rule.get("release")==key[1]:
			var placement: Dictionary = facts.read(key[1],["placement"],facts.cursor()).get("facts",{}).get("placement",{})
			if placement.get("relation")=="carried" and placement.get("host")==rule.operator: continue
		if grant.holder!=rule.get("operator") or grant.term!=authority.term.call(grant.holder): return false
		if row.owner=="E3.equipment" and rule.get("pickup")==key[1]:
			if not authority.tool_current.call(grant): return false
			row.get_or_add("pickups",{})[key[1]] = grant.tool
		elif grant.tool.work!=rule.get("work") or grant.tool.step!=rule.get("step"): return false
		row.get_or_add("tickets",{})[key[1]] = grant.token
	return true

func _offer_tool(id: String, task: Dictionary) -> bool:
	_offers[id] = task
	var keys := [["reservation",task.slot],["device",task.slot]]
	var eligible := func():return _offers.has(id) and _can_reserve_tool(task,facts.cursor())
	if importing: return _media.restore_dispute(id,keys,eligible,_accept.bind(id),"reservation",{})
	return _media.request(id,keys,eligible,_accept.bind(id),{},"reservation")=="pending"

func redeem_tool(key: String, actor: String, tool: String, work: String, step: int, point: Dictionary, generation: int, claim: String, owner: String) -> Dictionary:
	var draft = facts.begin(key,tool,"use_reserved_tool",point)
	var grant: Dictionary = draft.read(tool,["reservation"]).get("reservation",{})
	if draft.error!="": return {"status":draft.error}
	var lease: Dictionary = _media.lease_ticket(claim,generation,owner,tool)
	if lease.is_empty(): return {"status":"obsolete"}
	if grant.is_empty() or grant.until<point.at: return {"status":"free"} if lease.token=="" else {"status":"obsolete"}
	if grant.token!=lease.token or lease.work!=work or lease.step!=step: return {"status":"obsolete"}
	if lease.get("pickup")==grant.tool:
		work = grant.tool.work
		step = grant.tool.step
	if grant.holder!=actor or grant.term!=authority.term.call(actor) or grant.get("tool",{}).get("work")!=work or grant.tool.step!=step: return {"status":"reserved"}
	draft.valid_until = grant.until
	draft.record = {"token":grant.token,"work":work,"step":step}
	draft.require("E3")
	draft.require("E5")
	draft.set_fact(tool,"reservation",{})
	return {"status":"ok","part":draft}

# Physical identity, permitted reach, hands and share counts come from
# the owners. The executor supplies only the attempt and its actual contacts.
func _requirements(request: Dictionary, point: Dictionary) -> Dictionary:
	var plan: Dictionary = request.plan
	var index: int = request.index
	var terms := preload("interaction_choice.gd").terms(_methods,"interaction",plan,index)
	if terms.is_empty(): return {}
	var phase: Dictionary = terms.steps[index]
	var people := {}
	var physical := {}
	var revisions := {}
	var stations := {}
	var tools := {}
	for actor in plan.team:
		var local: Dictionary = request.contacts.get(actor,{})
		if local.get("actor")!=actor or local.get("face")!=phase.face or local.get("use")!="operate": return {}
		var revision: int = request.limits[actor].revision
		var signed: Dictionary = authority.field_terms.call(request.id,actor,revision)
		if signed.get("status")!="ok" or local.get("sides")!=signed.sides or local.get("model")!=plan.model or local.get("version")!=plan.version: return {}
		revisions[actor] = revision
		var actual: Dictionary = _contact.call(local,point)
		if actual.get("status")!="ok": return {}
		if physical.is_empty():
			physical = actual
		elif physical.group!=actual.group: return {}
		stations[actor] = actual
		var required: Array = terms.resources+phase.resources
		var limits: Dictionary = signed
		people[actor] = {"required":required,"parts":limits.parts,"switch":limits.get("switch",false)}
		var use: Dictionary = authority.allocation.call(request.id,plan,index,actual,point)
		if use.is_empty() or use.until<request.window.to: return {}
		if use.signatures[actor][1]!=revision: return {}
	var operator: String = plan.get("operators",{}).get(index,plan.get("operator",plan.team.front()))
	var tickets := []
	for item in phase.inputs:
		var target: String = plan[item.kind+"s"][item.name]
		if item.kind=="material":
			var material: Dictionary = _tool.call(operator,target,{"kind":"material","model":item.name,"quantity":item.quantity},point)
			if material.status!="ok": return {}
			continue
		var ask := {"model":item.name,"reach":phase.reach,"function":phase.function,"cost":preload("interaction_choice.gd").remaining(phase,item,request.completed)}
		var availability: Dictionary = _tool.call(operator,target,ask,point)
		if availability.get("status")!="ok" or not _access(operator,target,ask,point): return {}
		if availability.until>=0 and availability.until<request.window.to: return {}
		var grant: Dictionary = facts.read(target,["reservation"],point).get("facts",{}).get("reservation",{})
		if grant.get("until",-1)>=point.at:
			if grant.holder!=operator or grant.tool.work!=request.id or grant.tool.step!=index or grant.tool.revision!=request.limits[operator].revision: return {}
			tickets.append(target)
		tools[target] = availability
	var uses := _field_keys(plan,terms,phase,stations,tickets)
	if request.completed<0 or request.completed+request.window.to-point.at!=phase.duration: return {}
	var needs := preload("interaction_choice.gd").demand(plan,phase,index,request.completed)
	return {"keys":uses,"people":people,"stations":stations,"tools":tools,"revisions":revisions,"operator":operator,"needs":needs}

func approach(id: String, actor: String, revision: int, window: Dictionary, keys: Array, eligible: Callable, receive: Callable, charge: Dictionary) -> String:
	var selected := {actor:revision}
	var check := func():return eligible.call() and _first_use(id,selected,false)
	return _media.apply_for(id,keys,check,receive,charge,{"window":window,"adopt":_first_use.bind(id,selected)},"E3.walk")

func resistance(work: String, person: String, ticket: Dictionary, receipt: Dictionary, revision: int, step: int, attempt: int) -> void:
	if receipt.get("physical",{}).get("stopped") not in ["blocked","stopped","unpowered"]: return
	var proof := {"root":receipt.root,"effect":receipt.effect,"seq":receipt.seq,"to":receipt.at,
		"trace":{"action":work,"version":revision,"step":step,"attempt":attempt,"outcome":"blocked"}}
	if not facts.confirmed(person,proof): return
	var event := {"id":ticket.id,"generation":ticket.generation,"trace":{person:proof.trace}}
	feedback.record(person,event,"blocked",receipt.at,receipt,proof)

static func _field_keys(plan: Dictionary,terms: Dictionary,phase: Dictionary,stations: Dictionary,tickets: Array) -> Array:
	var keys := [["drive",stations[plan.team.front()].group]]
	var shares := []
	for actor in plan.team:
		var actual: Dictionary = stations[actor]
		keys.append({"key":["station",actual.station],"capacity":actual.capacity,"source":actor})
		for name in terms.resources+phase.resources: shares.append([actor,name])
	for item in phase.inputs:
		var target: String = plan[item.kind+"s"][item.name]
		keys.append(["device",target])
		if target in tickets: keys.append(["reservation",target])
	keys.append_array(preload("../resources/action_methods.gd").demands(shares,terms,phase))
	return keys

func listen_field(job: Dictionary, step: Dictionary, resume: Callable) -> bool:
	var evidence: Dictionary = job.blocked
	var terms := preload("interaction_choice.gd").terms(_methods,"interaction",job.plan,job.index)
	if terms.is_empty() or not evidence.stations.has_all(job.plan.team): return false
	var roots: Array = job.plan.team.duplicate()
	var due: int = evidence.basis[1]+step.duration-job.elapsed
	var instant := {"run":facts.cursor().run,"at":evidence.basis[1],"seq":evidence.basis[0]}
	var reserved := []
	for item in step.inputs:
		if item.kind!="tool": continue
		var tool: String = job.plan.tools[item.name]
		roots.append(tool)
		var grant: Dictionary = facts.read(tool,["reservation"],instant).get("facts",{}).get("reservation",{})
		if grant.get("until",-1)>=instant.at: reserved.append(tool)
	var keys := _field_keys(job.plan,terms,step,evidence.stations,reserved)
	var span := {"actor":step.operator,"from":instant.at,"to":due,"paths":{},"roots":roots}
	return _media.listen_field(job.id,keys,span,resume)

func _recover_field(id: String, row: Dictionary) -> bool:
	var terms := preload("interaction_choice.gd").terms(_methods,"interaction",row.plan,row.index)
	if terms.is_empty() or not row.stations.has_all(row.plan.team): return false
	var roots: Array = row.plan.team.duplicate()
	var tickets := []
	var saved: Dictionary = _media.restored.get(JSON.stringify(["E3.interact",id]),{})
	if saved.is_empty(): return false
	var origin := {"seq":saved.at[0],"at":saved.at[1],"run":facts.cursor().run}
	for item in row.step.inputs:
		if item.kind!="tool": continue
		var target: String = row.plan.tools[item.name]
		roots.append(target)
		var ticket: Dictionary = facts.read(target,["reservation"],origin).get("facts",{}).get("reservation",{})
		if ticket.get("until",-1)<row.at: continue
		if ticket.holder!=row.step.operator or ticket.token!=saved.tickets.get(target) or ticket.tool.work!=id or ticket.tool.step!=row.index: return false
		tickets.append(target)
	var window := {"actor":row.step.operator,"from":row.at,"to":row.due,"paths":{},"roots":roots}
	return tickets.size()==saved.tickets.size() and _media.recover_field(id,row,_field_keys(row.plan,terms,row.step,row.stations,tickets),window)

func operate(request: Dictionary, eligible: Callable, receive: Callable, cost: Dictionary) -> String:
	var point: Dictionary = facts.cursor()
	var required := _requirements(request,point)
	if required.is_empty() or request.window.from!=point.at or request.window.to<point.at: return "unavailable"
	if request.window.actor!=required.operator or not request.window.roots.all(func(k):return k in request.plan.team or k in required.tools) or not request.plan.team.all(func(k):return k in request.window.roots): return "unavailable"
	if not required.tools.keys().all(func(k):return k in request.window.roots) or not request.window.get("paths",{}).keys().all(func(k):return k in request.window.roots): return "unavailable"
	if not authority.field_cost.call(request.id,request.index,request.plan,cost,required.needs,required.stations): return "unavailable"
	if not _media.current_generation(request.id,"E3.interact",request.previous): return "obsolete"
	var valid := func():
		if not eligible.call() or point!=facts.cursor(): return false
		return _requirements(request,point)==required and _first_use(request.id,required.revisions,false)
	var rule := {"people":required.people,"window":request.window,"work":request.id,"step":request.index,"operator":required.operator,
		"adopt":_first_use.bind(request.id,required.revisions)}
	var ack := func(ok: bool, generation: int):
		var result: String = receive.call(ok,generation)
		return "returned" if result=="waiting" else result
	return _media.apply_for(request.id,required["keys"],valid,ack,cost,rule,"E3.interact")
