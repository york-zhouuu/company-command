extends "../runtime/work.gd"
var _constraint: Callable
const Rules = preload("../traversal/rules.gd")
const Track = preload("../world/trajectory.gd")
const Feedback = preload("personal_feedback.gd")
var feedback = Feedback.new("E3")
var _methods := {}
var _progress := {}
var permits: Dictionary
var passage
var _queries := {}
var _suspended := {}
var _released := {}
var _claims := {}
var _agreement: Callable
var _local_basis: Callable
const WAIT := ["busy","pending","missing_basis","partial","missing_geometry","uncertain_geometry","obsolete_geometry"]
var _serial := 0

static func declaration() -> Dictionary:
	return {"version": 3, "fields": {
		"placement": {"writers": ["E3", "E5", "H2", "H3"], "type": TYPE_DICTIONARY, "accept": _placement},
		"pose": {"type": TYPE_STRING}},
		"relations": {"occupant": {"writer": "E3", "fits": _fits, "capacity": _capacity, "requires": _redeemed}}}

# The approved method defines what can actually be felt during a joint
# movement. An action request cannot declare another character helped it.
func configure(methods: Dictionary, agreement: Callable, movement: Dictionary) -> String:
	permits = movement
	_agreement = agreement
	for name in methods:
		var profile = methods[name]
		if not profile is Dictionary or not profile.get("assisted", false) is bool:
			return "invalid_motion_feedback"
		for field in ["effort", "arrival_force"]:
			if profile.has(field) and (not (profile[field] is float or profile[field] is int) or profile[field] < 0):
				return "invalid_motion_effort"
		if profile.has("risk") and Rules.span(profile.risk).is_empty():
			return "invalid_motion_risk"
		for mode in ["enter","exit"]:
			if not profile.has(mode):
				continue
			var move = profile[mode]
			if not move is Dictionary or not move.get("endpoint") is Transform3D or not preload("../resources/geometry_catalog.gd").rigid(move.endpoint.basis) or not move.endpoint.origin.is_finite():
				return "invalid_joint_endpoint"
			for key in ["formation","direction","pose"]:
				if not move.get(key) is String or move[key].is_empty():
					return "invalid_joint_method"
			if not profile.has("risk"):
				return "missing_risk"
		if not profile.get("arrival_stimuli", {}) is Dictionary:
			return "invalid_motion_stimulus"
	_methods = methods.duplicate(true)
	return ""

static func _placement(value: Dictionary) -> bool:
	if not value.get("point") is Vector3 or not value.get("basis", Basis.IDENTITY) is Basis:
		return false
	if value.has("host"):
		return value.host is String and not value.host.is_empty() and value.has("relation")
	return not value.has("relation")

static func _fits(actor: Dictionary, target: Dictionary) -> bool:
	return actor.has("identity") and target.has("capacity")

static func _capacity(target: Dictionary) -> int:
	return target.capacity

static func _redeemed(parts: Array, actor: String, host: String) -> bool:
	for part in parts:
		if part.owner == "D2" and part.subject == host and part.edits.get(host, {}).get("reservation") == {} and part.get("beneficiary") == actor:
			return true
	return false

func bind_motion(port, local_basis: Callable, constraint: Callable) -> void:
	_constraint = constraint
	passage = port
	_local_basis = local_basis

# The seat defines the frame. Roles supply a choice, never poses or paths.
func _joint_task(id: String, decision: Dictionary) -> Dictionary:
	var intent: Dictionary = decision.intent
	var profile: Dictionary = _methods.get(intent.method,{})
	var risk := Rules.span(profile.get("risk"))
	var move: Dictionary = profile.get("enter" if intent.enter else "exit",{})
	if move.is_empty() or risk.is_empty() or risk.back() > decision.risk:
		return {}
	var point: Dictionary = facts.cursor()
	var slot: Dictionary = facts.position(intent.slot,point)
	if slot.status != "ok":
		return {"error":slot.status}
	var frame := Transform3D(slot.pose.basis,slot.pose.point)
	var goal: Transform3D = frame * move.endpoint
	if not intent.area.has_point(goal.origin):
		return {}
	var paths := {}
	var delta := Vector3.ZERO
	var origin := Transform3D.IDENTITY
	var spacing := 0.0
	for actor in [intent.actor]+intent.participants:
		var source: Dictionary = facts.read(actor,["identity","placement"])
		if source.status == "missing_basis":
			return {"error":source.status}
		var row: Dictionary = source.get("facts",{})
		if not row.has("identity") or not row.has("placement"):
			return {}
		var start: Dictionary = row.placement.duplicate()
		var local := start.has("host")
		if local and (intent.enter or start.host != intent.slot or start.get("relation") != "occupant"):
			return {}
		var basis := frame if local else Transform3D.IDENTITY
		var world: Transform3D = basis * Transform3D(start.get("basis",Basis.IDENTITY),start.point)
		if actor == intent.actor:
			if local == intent.enter:
				return {}
			origin = world
			delta = goal.origin - world.origin
		else:
			spacing = maxf(spacing,origin.origin.distance_to(world.origin))
		if not intent.area.has_point(world.origin) or not intent.area.has_point(world.origin + delta):
			return {}
		var finish := start.duplicate()
		finish.point = basis.affine_inverse() * (world.origin + delta)
		if actor == intent.actor:
			finish.basis = basis.basis.inverse() * goal.basis
		start.at = point.at
		paths[actor] = [start,finish]
	var cargo := []
	for item in intent.cargo:
		var source: Dictionary = facts.read(item,["placement","kind"])
		if source.status == "missing_basis":
			return {"error":source.status}
		var row: Dictionary = source.get("facts",{})
		if row.get("kind","person") == "person" or not row.has("placement"):
			return {}
		var where: Dictionary = facts.position(item,point)
		if where.status != "ok":
			return {"error":where.status}
		var offset: Transform3D = origin.affine_inverse() * Transform3D(where.pose.basis,where.pose.point)
		if not intent.area.has_point(where.pose.point) or not intent.area.has_point(goal * offset.origin):
			return {}
		spacing = maxf(spacing,offset.origin.length())
		cargo.append({"id":item,"local":offset})
	var duration: int = passage.joint_duration(intent.method,move.formation,delta.length(),spacing)
	if duration <= 0 or decision.until - point.at < duration:
		return {}
	for path in paths.values():
		path.back().at = point.at + duration
	var main: Array = paths[intent.actor]
	paths.erase(intent.actor)
	var target := {"point":goal.origin,"basis":goal.basis}
	if intent.enter:
		target = {"point":move.endpoint.origin,"basis":move.endpoint.basis,"host":intent.slot,"relation":"occupant"}
	var choice := {"action":id,"method":intent.method,"formation":move.formation,"direction":move.direction,
		"participants":intent.participants.duplicate(),"cargo":cargo,"together":paths,"until":decision.until}
	return {"actor":intent.actor,"slot":intent.slot,"enter":intent.enter,"samples":main,"target":target,
		"pose":move.pose,"choice":choice,"token":""}

func joint_changed(id: String) -> void:
	var decision: Dictionary = _agreement.call(id)
	if _claims.has(id):
		var claim: Dictionary = _claims[id]
		if decision.is_empty() or decision.risk < claim.risk:
			permits.cancel.call(permits.result.call(claim.id))
			_claims.erase(id)
			permits.release_motion.call(id)
		return
	if _suspended.has(id):
		_resume(id,decision)
		return
	var active := result(id)
	if active.status == "pending":
		if decision.is_empty():
			cancel(active)
	elif active.status == "absent" and not decision.is_empty():
		_start_joint(id,decision,0)
	elif active.status != "absent":
		permits.release_motion.call(id)

# A pre-start wait holds only the original decision and any permit we own.
# Rebuild the route from current facts when its basis becomes available.
func _start_joint(id: String, decision: Dictionary, generation: int, owned := {}) -> void:
	var task := _joint_task(id,decision)
	var reason: String = task.get("error","")
	if task.is_empty():
		_release(id,owned)
		return
	var deadline: int = decision.until
	if reason.is_empty():
		var now: int = facts.cursor().at
		deadline -= task.samples.back().at - now - 1
		if task.enter:
			var seat: Dictionary = facts.read(task.slot,["reservation"])
			var grant: Dictionary = seat.get("facts",{}).get("reservation",{})
			if seat.status == "missing_basis":
				reason = seat.status
			elif not owned.is_empty():
				if grant.get("token") != owned.token or grant.get("holder") != task.actor:
					_release(id,owned)
					return
				deadline = mini(deadline,grant.until - (task.samples.back().at - now) + 1)
				task.token = owned.token
				task.reserved_here = true
			elif grant.is_empty() or grant.until < now:
				var approach: Dictionary = task.choice.duplicate(true)
				approach.merge({"from":now,"to":task.samples.back().at,"samples":task.samples,"enter":true,"target":task.target})
				var claim := JSON.stringify(["joint",id,generation])
				var ticket: Dictionary = permits.reserve.call(claim,task.actor,task.slot,decision.until,"",true,approach)
				if ticket.status == "scheduled":
					_claims[id] = {"id":claim,"slot":task.slot,"actor":task.actor,"until":decision.until,
						"generation":generation,"deadline":deadline,"risk":Rules.span(_methods[task.choice.method].risk).back()}
					return
				reason = ticket.status
			else:
				task.token = grant.token
				deadline = mini(deadline,grant.until - (task.samples.back().at - now) + 1)
		if reason.is_empty():
			reason = _schedule_motion(id,task,generation,false).status
			if reason == "scheduled":
				return
	if reason in WAIT and _park(id,generation,deadline,owned,reason,true):
		return
	_release(id,owned)

# Outside a publication there may be no other event before the deadline.
# During publication the usual settlement pass sees the final claims.
func movement_released(actors: Array) -> void:
	if facts.accepting_input():
		_reconsider(facts.cursor(),actors,true)
	else:
		for actor in actors:
			_released[actor] = true

func continue_joint(point: Dictionary, _round: int) -> String:
	for id in _claims.keys():
		var claim: Dictionary = _claims[id]
		var reply: Dictionary = permits.result.call(claim.id)
		if reply.status == "pending" and reply.has("due"):
			continue
		_claims.erase(id)
		var decision: Dictionary = _agreement.call(id)
		var owned := {}
		if reply.status == "applied":
			owned = {"actor":claim.actor,"slot":claim.slot,"reserved_here":true,"token":reply.token}
			if not decision.is_empty():
				_start_joint(id,decision,claim.generation,owned)
				continue
		elif reply.status in WAIT and not decision.is_empty():
			if _park(id,claim.generation,mini(claim.deadline,decision.until),{},reply.status,true):
				continue
		_release(id,owned)
	_reconsider(point,_released.keys())
	_released.clear()
	return ""

func _reconsider(point: Dictionary, released: Array, local_only := false) -> void:
	for id in _suspended.keys():
		var waiting: Dictionary = _suspended[id]
		if local_only and waiting.reason != "busy":
			continue
		var joint: bool = id.begins_with("joint/")
		var decision: Dictionary = _agreement.call(id) if joint else {}
		if joint and decision.is_empty():
			_end_wait(id)
		elif _ready(waiting,decision,point,released):
			_resume(id,decision)

func _park(id: String, generation: int, until: int, task: Dictionary, reason: String, initial := false) -> bool:
	var point: Dictionary = facts.cursor()
	if until <= point.at:
		return false
	var ticket: Dictionary = clock.plan(id,generation,until,{"wait_expiry":true})
	if ticket.status != "scheduled":
		return false
	var waiting := {"generation":ticket.generation,"task":task,"seq":point.seq,"at":point.at,
		"until":until,"initial":initial,"reason":reason}
	if id.begins_with("joint/"):
		waiting.geometry = "" if reason == "busy" else _local_basis.call(_agreement.call(id).intent.area)
	_suspended[id] = waiting
	return true

# Only a change in this party, its seat or the local geometry warrants a
# new assessment. Resource release need not produce a world publication.
func _ready(waiting: Dictionary, decision: Dictionary, point: Dictionary, released: Array) -> bool:
	var task: Dictionary = waiting.task
	var intent: Dictionary = decision.get("intent",task)
	var actors: Array = [intent.actor]+intent.get("participants",task.get("choice",{}).get("participants",[]))
	if waiting.reason == "busy":
		if not released.any(func(actor): return actor in actors):
			return false
		return permits.available.call(actors)
	if waiting.seq == point.seq:
		# A motion can park during settlement, before G3 incorporates this cut.
		return not decision.is_empty() and waiting.at == point.at and waiting.geometry != _local_basis.call(intent.area,point.seq - 1,waiting.geometry)
	var last := {"run":point.run,"seq":waiting.seq,"at":waiting.at}
	waiting.seq = point.seq
	waiting.at = point.at
	if not decision.is_empty() and waiting.get("geometry") != _local_basis.call(intent.area,last.seq,waiting.get("geometry","")):
		return true
	for member in actors + [intent.slot] + intent.get("cargo",[]):
		var delta: Dictionary = facts.changes(member,["placement","present","body_limits","stress_limits","reservation","members"],last,point,1)
		if not delta.get("changes",[]).is_empty():
			return true
	return false

func collect() -> void:
	for id in _suspended.keys():
		_resume(id,_agreement.call(id) if id.begins_with("joint/") else {})

func _release(id: String, task: Dictionary) -> void:
	if task.get("reserved_here",false):
		permits.withdraw.call(JSON.stringify(["release",id]),task.slot,task.token,task.actor)
	permits.release_motion.call(id)

func _end_wait(id: String) -> void:
	var waiting: Dictionary = _suspended[id]
	var expiry := result(id)
	if expiry.status == "pending" and expiry.generation == waiting.generation:
		clock.cancel(expiry)
	if waiting.has("progress"):
		_progress[id] = waiting.progress
		_stop(id,facts.cursor(),false)
	_suspended.erase(id)
	_release(id,waiting.task)

func start(id: String, actor: String, slot: String, token: String, entering: bool, samples: Array, target: Dictionary, pose: String, choice: Dictionary, revision := 0) -> Dictionary:
	if id.begins_with("joint/") or choice.has("passive") or choice.has("suspended") or not choice.get("participants",[]) is Array or not choice.get("together",{}) is Dictionary:
		return {"status":"invalid_permission"}
	if not choice.get("participants",[]).is_empty() or not choice.get("together",{}).is_empty():
		return {"status":"invalid_permission"}
	if not choice.get("variation",{}) is Dictionary or not choice.get("gates",{}) is Dictionary or not choice.get("until",0) is int:
		return {"status":"invalid_motion"}
	if not _placement(target) or pose.is_empty() or not choice.get("cargo",[]) is Array:
		return {"status":"invalid_motion"}
	if entering and (target.get("host") != slot or target.get("relation") != "occupant"):
		return {"status":"invalid_target"}
	if not entering and target.has("host"):
		return {"status":"invalid_exit"}
	var task := {"actor":actor,"slot":slot,"token":token,"enter":entering,"choice":choice,
		"samples":samples,"target":target,"pose":pose}
	return _schedule_motion(id,task.duplicate(true),revision,false)

func _permission(id: String, task: Dictionary, at: int) -> Dictionary:
	var slot: Dictionary = facts.read(task.slot,["hull","support","passage"]).get("facts",{})
	if task.enter and not slot.get("hull",{}).get("usable",true): return {"status":"interrupted"}
	if not task.enter and slot.get("hull",{}).get("trapped",false): return {"status":"interrupted"}
	var risk := 0.0
	if not task.choice.get("participants",[]).is_empty():
		var rating := Rules.span(_methods.get(task.choice.get("method"),{}).get("risk"))
		if rating.is_empty():
			return {"status":"missing_risk"}
		risk = rating[1]
		var variation: Dictionary = task.choice.get("variation",{})
		if not variation.is_empty():
			var change := Rules.span(variation.get("risk"))
			if change.is_empty():
				return {"status":"missing_risk"}
			risk = maxf(risk,change[1])
	return permits.motion_permission.call(id,task,at,risk)

# Keep durations and endpoints. Waiting never extends a permit or risk limit.
func _schedule_motion(id: String, task: Dictionary, revision: int, retime: bool) -> Dictionary:
	var point: Dictionary = facts.cursor()
	if not _valid_paths(id,task):
		return {"status":"invalid_motion"}
	var start_at: int = task.samples.front().at
	var shift: int = point.at - start_at
	if shift < 0 or (not retime and shift != 0):
		return {"status":"invalid_motion"}
	if shift > 0:
		var tracks: Array = [task.samples] + task.choice.get("together",{}).values()
		if task.has("carrier_samples"):
			tracks.append(task.carrier_samples)
		for path in tracks:
			for knot in path:
				knot.at += shift
		var gates := {}
		for at in task.choice.get("gates",{}):
			if not at is int:
				return {"status":"invalid_motion"}
			gates[at + shift] = task.choice.gates[at]
		task.choice.gates = gates
	var source: Dictionary = facts.read(task.actor,["placement","identity","pose"])
	if source.status == "missing_basis":
		return {"status":"missing_basis"}
	var row: Dictionary = source.get("facts",{})
	if not row.has("identity") or row.get("placement") != Track.placement(task.samples.front()):
		return {"status":"displaced"}
	for partner in task.choice.get("participants",[]):
		var peer: Dictionary = facts.read(partner,["placement"])
		if peer.status == "missing_basis":
			return {"status":"missing_basis"}
		var placement = peer.get("facts",{}).get("placement")
		if placement != Track.placement(task.choice.together[partner].front()):
			return {"status":"displaced"}
	if not task.enter and (row.placement.get("host") != task.slot or row.placement.get("relation") != "occupant"):
		return {"status":"not_occupant"}
	var grant := _permission(id,task,point.at)
	if grant.status != "permitted":
		return grant
	if mini(grant.until,task.choice.get("until",grant.until)) <= point.at:
		return {"status":"expired"}
	if not task.choice.get("participants",[]).is_empty() and task.samples.back().at > mini(grant.until,task.choice.until):
		return {"status":"expired"}
	var ticket := submit(id,task.samples.back().at,task,revision,true)
	if ticket.status == "scheduled":
		_stop(id,point,false)
		_suspended.erase(id)
		_discard(id)
	return ticket

func _discard(id: String) -> void:
	if _queries.has(id):
		var previous: Dictionary = _queries[id]
		if previous.has("serial"):
			passage.cancel(previous.actor, id, previous.serial)
		_queries.erase(id)

func cancel(ticket: Dictionary) -> String:
	if not facts.accepting_input():
		return "unavailable"
	var waiting: Dictionary = _suspended.get(ticket.get("id"), {})
	if not waiting.is_empty() and ticket.get("generation") == waiting.generation and ticket.get("run") == facts.cursor().get("run"):
		_end_wait(ticket.id)
		return "cancelled"
	var task: Dictionary = clock.pending_work().get(ticket.get("id"),{}).get("data",{})
	var status := super.cancel(ticket)
	if status == "cancelled":
		_release(ticket.id,task)
		_stop(ticket.id, facts.cursor(), false)
		_discard(ticket.id)
	return status

func _resume(id: String, decision: Dictionary) -> void:
	var waiting: Dictionary = _suspended[id]
	if id.begins_with("joint/") and decision.is_empty():
		_end_wait(id)
		return
	if waiting.get("initial",false):
		clock.cancel(result(id))
		_suspended.erase(id)
		_start_joint(id,decision,waiting.generation,waiting.task)
		return
	var resumed := _schedule_motion(id,waiting.task.duplicate(true),waiting.generation,true)
	if resumed.status == "scheduled":
		if waiting.has("progress"):
			var progress: Dictionary = waiting.progress
			progress.generation = resumed.generation
			_progress[id] = progress
	elif resumed.status not in WAIT:
		_end_wait(id)
	else:
		waiting.reason = resumed.status
		if not decision.is_empty():
			var path: Array = waiting.task.samples
			var deadline: int = decision.until - (path.back().at - path.front().at) + 1
			if deadline < waiting.until:
				if not _park(id,waiting.generation,deadline,waiting.task,resumed.status):
					_end_wait(id)
				elif waiting.has("progress"):
					_suspended[id].progress = waiting.progress
			else:
				waiting.geometry = _local_basis.call(decision.intent.area)

# Check only the interval about to be used. A host can move after a prior leg.
static func _section(task: Dictionary, start_at: int, end: int) -> Dictionary:
	var leg := task.duplicate()
	leg.samples = Track.section(task.get("carrier_samples",task.samples),start_at,end)
	leg.choice = task.choice.duplicate()
	leg.choice.together = {}
	for actor in task.choice.get("together",{}):
		leg.choice.together[actor] = Track.section(task.choice.together[actor],start_at,end)
	return leg

func _motion(job: Dictionary, start_at: int, through: int) -> Dictionary:
	var task: Dictionary = job.data
	var leg := _section(task,start_at,through)
	var authority: Dictionary = _permission(job.id,leg,start_at)
	if authority.status != "permitted":
		return {"error":authority.status}
	var end := mini(through, mini(authority.until, task.choice.get("until",job.due)))
	if end <= start_at:
		return {}
	if end < through:
		leg = _section(task,start_at,end)
	var motion: Dictionary = leg.choice
	if not motion.get("cargo",[]).is_empty():
		motion.carrier_samples = task.get("carrier_samples",task.samples)
	if not motion.has("action"):
		motion.action = job.id
	motion.merge({"id":job.id,"generation":_serial,"version":1,
		"actor":task.actor,"resource":task.slot,"enter":task.enter,
		"from":start_at,"to":end,"samples":leg.samples,
		"target":task.target if end == job.due else {},"pose":task.pose if end == job.due else "",
		"authorization":authority.token,"until":authority.until,
		"scope":permits.movement_scope.call(task.actor,motion,end)},true)
	return motion

func physical_paths(job: Dictionary) -> Dictionary:
	# limit() has already chosen and measured the exact publishable interval.
	var report: Dictionary = _queries[job.id]
	var paths: Dictionary = report.together.duplicate()
	paths[job.data.actor] = report.samples
	return paths

func limit(job: Dictionary, start_at: int, through: int, plans: Array) -> int:
	_discard(job.id)
	_serial += 1
	var motion := _motion(job, start_at, through)
	if motion.has("error"):
		_queries[job.id] = {"status":motion.error,"source":"D2"}
		return start_at
	if motion.is_empty() or passage == null:
		_queries[job.id] = {"status": "obsolete_permit" if motion.is_empty() else "missing_basis"}
		return start_at
	for actor in [job.data.actor] + motion.get("participants",[]):
		var path: Array = motion.samples if actor == job.data.actor else motion.together[actor]
		var displacement: Vector3 = path.back().point-path.front().point
		for normal in _constraint.call(actor):
			if displacement.dot(normal)>0:
				_queries[job.id] = {"status":"blocked","reason":["contact"],"source":"E3"}
				return start_at
	var peers := []
	for plan in plans:
		if plan.id != job.id:
			peers.append({"actor": plan.data.actor, "samples": plan.data.samples})
	var report: Dictionary = passage.travel(facts.cursor(), motion, peers)
	report.serial = _serial
	report.actor = motion.actor
	report.motion = motion
	_queries[job.id] = report
	if report.status in ["clear", "prefix", "boundary"] and report.has("holds") and report.holds.size() >= 2:
		return report.at
	return start_at

func _same_endpoint(task: Dictionary, last: Dictionary, point: Dictionary) -> bool:
	var location: Dictionary = facts.position(task.slot, point)
	if location.status != "ok":
		return false
	var frame := Transform3D(location.pose.basis, location.pose.point)
	var start := Transform3D(last.get("basis", Basis.IDENTITY), last.point)
	var finish := Transform3D(task.target.get("basis", Basis.IDENTITY), task.target.point)
	if task.enter:
		finish = frame * finish
	else:
		start = frame * start
	return start.is_equal_approx(finish)

func prepare(job: Dictionary, at: int) -> Dictionary:
	if job.data.get("wait_expiry",false):
		return reject("expired")
	var outcome: Dictionary = _queries.get(job.id, {})
	if at <= job.start or outcome.get("at") != at:
		return {"result": {"status": outcome.get("status", "missing_basis"), "reason": outcome.get("reason", []),
			"source": outcome.get("source", "E4"), "at": job.start}}
	var task: Dictionary = job.data
	var leg := task.duplicate()
	leg.choice = outcome.motion
	leg.samples = outcome.samples
	var authority: Dictionary = _permission(job.id,leg,at)
	if authority.status != "permitted":
		return reject(authority.status)
	var final: bool = job.due == at
	var point: Dictionary = facts.cursor()
	point.at = job.start
	var draft = facts.begin(job.id, task.actor, "motion", point, str(job.generation) + "/" + str(at))
	draft.cause(task.origin.seq)
	draft.record = {"outward":"motion","from":job.start,"to":at,"end":final,
		"active": [task.actor]+task.choice.get("participants",[])}
	if _progress.has(job.id):
		draft.derive(_progress[job.id].effect)
	var paths: Dictionary = outcome.together.duplicate(true)
	paths[task.actor] = outcome.samples
	for id in paths:
		var actor: Dictionary = draft.read(id, ["placement", "pose", "body_limits", "stress_limits"])
		if actor.get("placement") != Track.placement(paths[id].front()):
			return reject("displaced")
		if outcome.companions.has(id):
			var companion = facts.begin(job.id, id, "shared_motion", point, str(job.generation) + "/" + str(at))
			companion.movement(id, paths[id])
			for sample in outcome.get("party_feet",{}).get(id,[]):
				if sample.at==at:
					companion.support_at(sample)
			companion.spatial = {"actor": id, "from": job.start, "to": at, "samples": paths[id], "holds": [outcome.companions[id]]}
			draft.include(companion)
		else:
			draft.movement(id, paths[id])
	draft.spatial = {"actor": task.actor, "from": job.start, "to": at, "samples": outcome.samples,
		"holds": outcome.holds, "target": task.target if final else {}, "pose": task.pose if final else ""}
	for contact in outcome.get("footprints",[]):
		if contact.at == at:
			draft.support_at(contact)
	for dependency in outcome.acquire:
		draft.acquire(dependency)
	if final:
		if not _same_endpoint(task, outcome.samples.back(), point):
			return reject("displaced_target")
		if task.enter:
			var contribution = permits.redeem.call(job.id, task.actor, task.slot, task.token, point)
			if contribution == null:
				return reject("obsolete_permit")
			draft.require("D2")
			draft.include(contribution)
		draft.set_fact(task.actor, "placement", task.target)
		draft.set_fact(task.actor, "pose", task.pose)
		var profile: Dictionary = _methods.get(outcome.motion.method, {})
		draft.emit_here(profile.get("arrival_stimuli", {}), at)
		if profile.get("arrival_force", 0) > 0:
			draft.feedback({"force": profile.arrival_force}, at)
	return {"group": draft, "continue": not final}

# Record only the curve accepted by E2. Participants have their own
# witnessed paths. Carried cargo and the other simultaneous plans do not.
func _advanced(job: Dictionary, reply: Dictionary, outcome: Dictionary) -> void:
	var task: Dictionary = job.data
	var profile: Dictionary = _methods.get(outcome.motion.method, {})
	var actors := []
	var paths: Dictionary = outcome.together.duplicate()
	paths[task.actor] = outcome.samples
	for actor in [task.actor] + task.choice.get("participants", []):
		if not facts.read(actor, ["identity"], outcome.point).get("facts", {}).has("identity"):
			continue
		actors.append(actor)
		var path: Array = paths[actor]
		var distance := 0.0
		for i in range(1, path.size()):
			distance += path[i - 1].point.distance_to(path[i].point)
		var data := {"distance": distance, "finished": job.due == reply.at and not reply.get("physical",{}).has("stopped")}
		feedback.record(actor, job, "motion", job.start, reply, reply, data)
		if profile.get("effort", 0) > 0 and distance > 0:
			feedback.record(actor, job, "effort", job.start, reply, reply, {"intensity": profile.effort})
	if profile.get("assisted", false) and actors.size() > 1 and task.actor in actors:
		feedback.record(task.actor, job, "assisted", job.start, reply, reply)
	_progress.erase(job.id)
	if (reply.at < job.due or reply.get("physical",{}).has("stopped")) and not actors.is_empty():
		_progress[job.id] = {"id": job.id, "generation": job.generation, "actors": actors,
			"actor": task.actor, "slot": task.slot, "token": task.token, "enter": task.enter,
			"effect": reply.effect.duplicate(), "root": reply.root.duplicate(), "seq": reply.seq, "to": reply.at}

func _stop(id: String, point: Dictionary, blocked: bool) -> bool:
	var record: Dictionary = _progress.get(id, {})
	if record.is_empty():
		return false
	_progress.erase(id)
	for actor in record.actors:
		feedback.record(actor, record, "stopped", point.at, point, record)
	return blocked and record.enter and record.actor in record.actors and permits.interrupted.call(record, point)

# The timer replaces the motion ticket. Resuming supersedes that timer,
# so a quiet world and a busy world end the wait at the same instant.
func _suspend(job: Dictionary, reason: String) -> bool:
	var task := _section(job.data,job.start,job.due)
	if not task.choice.get("cargo",[]).is_empty():
		task.carrier_samples = job.data.get("carrier_samples",job.data.samples)
	var until: int = task.choice.get("until",job.due)
	if task.enter:
		var grant: Dictionary = facts.read(task.slot,["reservation"]).get("facts",{}).get("reservation",{})
		if grant.get("token") != task.token or grant.get("holder") != task.actor:
			return false
		until = mini(until,grant.until)
	if not task.choice.get("participants",[]).is_empty():
		var decision: Dictionary = _agreement.call(job.id)
		if decision.is_empty():
			return false
		until = mini(until,decision.until) - (job.due-job.start) + 1
	if not _park(job.id,job.generation,until,task,reason):
		return false
	if _progress.has(job.id):
		_suspended[job.id].progress = _progress[job.id].duplicate(true)
	return true

func settled(job: Dictionary, reply: Dictionary) -> void:
	if job.data.get("wait_expiry",false):
		_end_wait(job.id)
		return
	var may_wait := false
	var outcome: Dictionary = _queries.get(job.id, {})
	if outcome.has("serial") and reply.status == "applied":
		_advanced(job, reply, outcome)
		if reply.get("physical",{}).has("stopped"):
			may_wait = _stop(job.id,facts.cursor(),true)
			reply.status = "interrupted"
			_discard(job.id)
		else:
			passage.adopt(job.data.actor, job.id, outcome.serial, str(reply.seq))
		_queries.erase(job.id)
	else:
		_discard(job.id)
		if reply.status not in WAIT and reply.status != "applied":
			may_wait = _stop(job.id, facts.cursor(), reply.status == "blocked" and outcome.get("status") == "blocked")
	if reply.status in WAIT:
		if not _suspend(job,reply.status):
			_stop(job.id,facts.cursor(),false)
			_release(job.id,job.data)
			reply.status = "interrupted"
	elif reply.status != "applied" and not may_wait:
		_release(job.id,job.data)
	elif may_wait or reply.at >= job.due:
		permits.release_motion.call(job.id)
	if reply.status != "applied":
		_progress.erase(job.id)

func capture() -> Dictionary:
	return {"serial": _serial, "claims":_claims.duplicate(true), "suspended": _suspended.duplicate(true),
		"progress": _progress.duplicate(true), "feedback": feedback.capture()}

static func _valid_paths(id: String, task: Dictionary) -> bool:
	if not task.get("samples") is Array or not Track.valid(task.samples) or not task.get("choice") is Dictionary:
		return false
	var choice: Dictionary = task.choice
	if task.has("carrier_samples"):
		var source = task.carrier_samples
		if not source is Array or not Track.valid(source) or source.front().at > task.samples.front().at or source.back().at != task.samples.back().at:
			return false
		if Track.section(source,task.samples.front().at,source.back().at) != task.samples:
			return false
	if choice.has("carrier_samples") or not choice.get("together",{}) is Dictionary or not choice.get("participants",[]) is Array:
		return false
	var partners: Array = choice.get("participants",[])
	if partners.size() != choice.get("together",{}).size() or id.begins_with("joint/") != (not partners.is_empty()):
		return false
	if not partners.is_empty() and (choice.get("action") != id or not choice.get("until") is int):
		return false
	var seen := {}
	for actor in partners:
		if not actor is String or actor.is_empty() or actor == task.get("actor") or seen.has(actor):
			return false
		seen[actor] = true
		var path = choice.together.get(actor)
		if not path is Array or not Track.valid(path) or path.front().at != task.samples.front().at or path.back().at != task.samples.back().at:
			return false
	return true

func restore(saved: Dictionary) -> bool:
	if not saved.get("serial") is int or not saved.get("suspended") is Dictionary:
		return false
	if not saved.get("claims",{}) is Dictionary:
		return false
	_claims = saved.get("claims",{}).duplicate(true)
	var pending: Dictionary = permits.claims.call()
	if pending.size() != _claims.size():
		return false
	for id in _claims:
		var claim = _claims[id]
		if not claim is Dictionary or not claim.get("generation") is int or claim.get("id") != JSON.stringify(["joint",id,claim.generation]):
			return false
		if not claim.get("deadline") is int or not claim.get("until") is int or not claim.get("actor") is String or not claim.get("slot") is String or Rules.span(claim.get("risk")).is_empty():
			return false
		var decision: Dictionary = _agreement.call(id)
		if decision.is_empty() or claim.actor != decision.intent.actor or claim.slot != decision.intent.slot or not decision.intent.enter:
			return false
		if pending.get(claim.id) != {"action":id,"slot":claim.slot,"actor":claim.actor,"until":claim.until} or result(id).get("generation",0) != claim.generation:
			return false
	var jobs: Dictionary = clock.pending_work()
	for id in jobs:
		var job: Dictionary = jobs[id]
		if job.data.get("wait_expiry",false):
			if job.continuous or not saved.suspended.has(id):
				return false
		elif not job.continuous or not _valid_paths(id,job.data) or job.data.samples.back().at != job.due or job.data.samples.front().at > job.start:
			return false
	for id in saved.suspended:
		var item = saved.suspended[id]
		if not id is String or not item is Dictionary or not item.get("task") is Dictionary or _claims.has(id):
			return false
		if not item.get("until") is int or not item.get("initial") is bool:
			return false
		if id.begins_with("joint/"):
			var decision: Dictionary = _agreement.call(id)
			if decision.is_empty() or item.until > decision.until or not item.get("geometry") is String:
				return false
			if not item.task.is_empty() and (item.task.get("actor") != decision.intent.actor or item.task.get("slot") != decision.intent.slot):
				return false
		if item.get("initial",false):
			if not id.begins_with("joint/") or item.has("progress"):
				return false
			if not item.task.is_empty() and (not item.task.get("reserved_here",false) or not item.task.get("token") is String or not item.task.get("slot") is String or not item.task.get("actor") is String):
				return false
		elif not _valid_paths(id,item.task):
			return false
		if not item.get("seq") is int or item.seq > facts.cursor().seq:
			return false
		var expiry: Dictionary = jobs.get(id,{})
		if expiry.is_empty() or not expiry.data.get("wait_expiry",false) or expiry.generation != item.get("generation") or expiry.due != item.until:
			return false
		if not item.get("at") is int or item.at < expiry.start or item.at > facts.cursor().at or item.get("reason") not in WAIT:
			return false
		if item.has("progress"):
			if not item.progress is Dictionary or not item.progress.get("actors") is Array:
				return false
			for actor in item.progress.actors:
				if not facts.confirmed(actor, item.progress):
					return false
	if not saved.get("progress") is Dictionary or not feedback.restore(saved.get("feedback", {}), facts):
		return false
	for id in saved.progress:
		var record = saved.progress[id]
		var active := result(id)
		if saved.suspended.has(id) or not record is Dictionary or record.get("id") != id or active.status != "pending" or active.generation != record.get("generation"):
			return false
		if not record.get("actors") is Array or record.actors.is_empty():
			return false
		for actor in record.actors:
			if not facts.confirmed(actor, record):
				return false
	_progress = saved.progress.duplicate(true)
	_serial = saved.serial
	_suspended = saved.suspended.duplicate(true)
	return true

func close() -> void:
	feedback.close()
	_progress.clear()
	_queries.clear()
	_suspended.clear()
	_released.clear()
	_claims.clear()
	_agreement = Callable()
	_local_basis = Callable()
	_constraint = Callable()
	passage = null
	permits.clear()
