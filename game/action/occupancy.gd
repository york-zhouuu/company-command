extends "../runtime/work.gd"
var material
var building_contact: Callable
var constraint: Callable
const Track = preload("../world/trajectory.gd")
const Feedback = preload("personal_feedback.gd")
var feedback = Feedback.new("E3")
var _methods := {}
var _progress := {}
var permits
var passage
var _queries := {}
var _suspended := {}
var _serial := 0

static func declaration() -> Dictionary:
	return {"version": 3, "fields": {
		"placement": {"writers": ["E3", "E5", "H2", "H3"], "type": TYPE_DICTIONARY, "accept": _placement},
		"pose": {"type": TYPE_STRING}},
		"relations": {"occupant": {"writer": "E3", "fits": _fits, "capacity": _capacity, "requires": _redeemed}}}

# The approved method defines what can actually be felt during a joint
# movement. An action request cannot declare another character helped it.
func configure(methods: Dictionary) -> String:
	for name in methods:
		var profile = methods[name]
		if not profile is Dictionary or not profile.get("assisted", false) is bool:
			return "invalid_motion_feedback"
		for field in ["effort", "arrival_force"]:
			if profile.has(field) and (not (profile[field] is float or profile[field] is int) or profile[field] < 0):
				return "invalid_motion_effort"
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

func start(id: String, actor: String, slot: String, token: String, entering: bool, samples: Array, target: Dictionary, pose: String, choice: Dictionary, revision := 0) -> Dictionary:
	if choice.has("passive") or choice.has("suspended"):
		return {"status":"invalid_permission"}
	if not Track.valid(samples) or samples.front().at != facts.cursor().at or not _placement(target) or pose.is_empty():
		return {"status": "invalid_motion"}
	if entering and (target.get("host") != slot or target.get("relation") != "occupant"):
		return {"status": "invalid_target"}
	if not entering and target.has("host"):
		return {"status": "invalid_exit"}
	var row: Dictionary = facts.read(actor, ["placement", "identity", "pose"]).get("facts", {})
	if not row.has("identity") or row.get("placement") != Track.placement(samples.front()):
		return {"status": "displaced"}
	if not entering and (row.placement.get("host") != slot or row.placement.get("relation") != "occupant"):
		return {"status": "not_occupant"}
	var payload := {"actor": actor, "slot": slot, "token": token, "enter": entering, "choice": choice,
		"samples": samples, "target": target, "pose": pose}
	var grant: Dictionary = permits.motion_permission(id,revision+1,payload,samples.front().at)
	if grant.status != "permitted":
		return grant
	if grant.until <= samples.front().at:
		return {"status":"expired"}
	return _register(id, payload, revision)

func _register(id: String, task: Dictionary, revision: int) -> Dictionary:
	var result_data := submit(id, task.samples.back().at, task, revision, true)
	if result_data.status == "scheduled":
		permits.release_motion(id,revision)
		_stop(id, facts.cursor(), false)
		_suspended.erase(id)
		_discard(id)
	return result_data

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
		if waiting.has("progress"):
			_progress[ticket.id] = waiting.progress
			_stop(ticket.id, facts.cursor(), false)
		_suspended.erase(ticket.id)
		return "cancelled"
	var status := super.cancel(ticket)
	if status == "cancelled":
		permits.release_motion(ticket.id,ticket.generation)
		_stop(ticket.id, facts.cursor(), false)
		_discard(ticket.id)
	return status

func resume_motion(ticket: Dictionary) -> Dictionary:
	if not facts.accepting_input():
		return {"status": "unavailable"}
	var waiting: Dictionary = _suspended.get(ticket.get("id"), {})
	var point: Dictionary = facts.cursor()
	if waiting.is_empty() or ticket.get("generation") != waiting.generation or ticket.get("run") != point.get("run"):
		return {"status": "obsolete"}
	var task: Dictionary = waiting.task.duplicate(true)
	var elapsed: int = point.at - task.samples.front().at
	var paths: Array = [task.samples] + task.choice.get("together", {}).values()
	for path in paths:
		for knot in path:
			knot.at += elapsed
	var gates := {}
	for at in task.choice.get("gates", {}):
		gates[at + elapsed] = task.choice.gates[at]
	task.choice.gates = gates
	var resumed := start(ticket.id, task.actor, task.slot, task.token, task.enter, task.samples, task.target, task.pose, task.choice, waiting.generation)
	if resumed.status == "scheduled" and waiting.has("progress"):
		var progress: Dictionary = waiting.progress.duplicate(true)
		progress.generation = resumed.generation
		_progress[ticket.id] = progress
	return resumed

func _motion(job: Dictionary, start_at: int, through: int) -> Dictionary:
	var task: Dictionary = job.data
	var motion: Dictionary = task.choice.duplicate(true)
	var authority: Dictionary = permits.motion_permission(job.id,job.generation,task,start_at)
	if authority.status != "permitted":
		return {"error":authority.status}
	var end := mini(through, mini(authority.until, motion.get("until", job.due)))
	if end <= start_at:
		return {}
	if not motion.has("action"):
		motion.action = job.id
	motion.merge({"id": job.id, "generation": _serial, "version": 1,
		"actor": task.actor, "resource": task.slot, "enter": task.enter,
		"from": start_at, "to": end, "samples": Track.section(task.samples, start_at, end),
		"target": task.target if end == job.due else {}, "pose": task.pose if end == job.due else "",
		"authorization": authority.token, "until": authority.until,
		"scope": permits.movement_scope(task.actor, motion, end)}, true)
	for partner in motion.get("together", {}):
		var path: Array = motion.together[partner]
		if not Track.valid(path) or path.front().at > start_at or path.back().at < end:
			return {}
		motion.together[partner] = Track.section(path, start_at, end)
	return motion

func physical_paths(job: Dictionary) -> Dictionary:
	var paths: Dictionary = job.data.choice.get("together",{}).duplicate()
	paths[job.data.actor] = job.data.samples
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
		for normal in constraint.call(actor):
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
	var outcome: Dictionary = _queries.get(job.id, {})
	if at <= job.start or outcome.get("at") != at:
		return {"result": {"status": outcome.get("status", "missing_basis"), "reason": outcome.get("reason", []),
			"source": outcome.get("source", "E4"), "at": job.start}}
	var task: Dictionary = job.data
	var authority: Dictionary = permits.motion_permission(job.id,job.generation,task,at)
	if authority.status != "permitted":
		return reject(authority.status)
	var final: bool = job.due == at
	var point: Dictionary = facts.cursor()
	point.at = job.start
	var draft = facts.begin(job.id, task.actor, "motion", point, str(job.generation) + "/" + str(at))
	draft.cause(task.origin[0])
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
			var contribution = permits.redeem(job.id, task.actor, task.slot, task.token, point)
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

func _stop(id: String, point: Dictionary, blocked: bool) -> void:
	var record: Dictionary = _progress.get(id, {})
	if record.is_empty():
		return
	_progress.erase(id)
	for actor in record.actors:
		feedback.record(actor, record, "stopped", point.at, point, record)
	if blocked and record.enter and record.actor in record.actors:
		permits.interrupted(record, point)

func settled(job: Dictionary, reply: Dictionary) -> void:
	var outcome: Dictionary = _queries.get(job.id, {})
	if outcome.has("serial") and reply.status == "applied":
		_advanced(job, reply, outcome)
		if reply.get("physical",{}).has("stopped"):
			_stop(job.id,facts.cursor(),true)
			reply.status = "interrupted"
			_discard(job.id)
		else:
			passage.adopt(job.data.actor, job.id, outcome.serial, str(reply.seq))
		_queries.erase(job.id)
	else:
		_discard(job.id)
		if reply.status in ["blocked", "acquisition_lost", "obsolete_permit", "consent_required", "displaced", "displaced_target"]:
			_stop(job.id, facts.cursor(), reply.status == "blocked" and outcome.get("status") == "blocked")
	if reply.status in ["pending", "missing_basis", "partial", "missing_geometry", "uncertain_geometry", "obsolete_geometry"]:
		var task: Dictionary = job.data.duplicate(true)
		task.samples = Track.section(task.samples, job.start, job.due)
		for id in task.choice.get("together", {}):
			task.choice.together[id] = Track.section(task.choice.together[id], job.start, job.due)
		_suspended[job.id] = {"generation": job.generation, "task": task}
		if _progress.has(job.id):
			_suspended[job.id].progress = _progress[job.id].duplicate(true)
		reply.waiting = true
		reply.at = job.start
	if reply.status != "applied" or reply.at >= job.due:
		permits.release_motion(job.id,job.generation)
	if reply.status != "applied":
		_progress.erase(job.id)

func capture() -> Dictionary:
	return {"serial": _serial, "suspended": _suspended.duplicate(true),
		"progress": _progress.duplicate(true), "feedback": feedback.capture()}

func restore(saved: Dictionary) -> bool:
	if not saved.get("serial") is int or not saved.get("suspended") is Dictionary:
		return false
	for item in saved.suspended.values():
		if not item is Dictionary or not item.get("generation") is int or not item.get("task") is Dictionary or not item.task.get("samples") is Array or not Track.valid(item.task.samples):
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
		if not record is Dictionary or record.get("id") != id or active.status != "pending" or active.generation != record.get("generation"):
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
	passage = null
	permits = null
