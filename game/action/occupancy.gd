extends "../runtime/work.gd"
const Track = preload("../world/trajectory.gd")
var permits
var passage
var _contact := {}

static func declaration() -> Dictionary:
	return {"version": 2, "fields": {
		"placement": {"writers": ["E3", "E5", "H2", "H3"], "type": TYPE_DICTIONARY, "accept": _placement},
		"pose": {"type": TYPE_STRING}},
		"relations": {"occupant": {"writer": "E3", "fits": _fits, "capacity": _capacity, "requires": _redeemed}}}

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

func start(id: String, actor: String, slot: String, token: String, entering: bool, samples: Array, target: Dictionary, pose: String, revision := 0) -> Dictionary:
	if passage == null:
		return {"status": "missing_geometry"}
	if not Track.valid(samples) or samples.front().at != facts.cursor().at or not _placement(target):
		return {"status": "invalid_motion"}
	if entering and (target.get("host") != slot or target.get("relation") != "occupant"):
		return {"status": "invalid_target"}
	if not entering and target.has("host"):
		return {"status": "invalid_exit"}
	var current: Dictionary = facts.read(actor, ["placement", "identity", "pose"]).get("facts", {})
	if not current.has("identity") or not current.has("placement"):
		return {"status": "unavailable"}
	if current.placement != Track.placement(samples.front()) or (not entering and current.placement.get("host") != slot):
		return {"status": "wrong_origin"}
	return submit(id, samples.back().at, {"actor": actor, "slot": slot, "token": token, "enter": entering,
		"samples": samples, "target": target, "pose": pose}, revision, true)

func limit(job: Dictionary, start_at: int, through: int, plans: Array) -> int:
	_contact.erase(job.id)
	if passage == null:
		_contact[job.id] = start_at
		return start_at
	var cut: Dictionary = facts.cursor()
	var motion := _motion(job, start_at, through)
	var report: Dictionary = passage.travel(cut, motion, plans)
	if report.get("status") == "clear":
		return through
	var halt: int = report.get("at", start_at)
	if halt < start_at or halt > through:
		halt = start_at
	_contact[job.id] = halt
	return halt

func _motion(job: Dictionary, start_at: int, through: int) -> Dictionary:
	var task: Dictionary = job.data
	return {"actor": task.actor, "resource": task.slot, "enter": task.enter,
		"from": start_at, "to": through, "samples": Track.section(task.samples, start_at, through),
		"target": task.target if through == job.due else {}, "pose": task.pose if through == job.due else ""}

func prepare(job: Dictionary, at: int) -> Dictionary:
	if at <= job.start:
		return reject("obstructed")
	var task: Dictionary = job.data
	var stop: bool = _contact.get(job.id) == at
	var final: bool = job.due == at and not stop
	var point: Dictionary = facts.cursor()
	point.at = job.start
	var draft = facts.begin(job.id, task.actor, "motion", point, str(job.generation) + "/" + str(at))
	draft.cause(job.data.origin[0])
	var actor: Dictionary = draft.read(task.actor, ["placement", "pose", "body_limits", "stress_limits"])
	var motion := _motion(job, job.start, at)
	if actor.get("placement") != Track.placement(motion.samples.front()):
		return reject("displaced")
	for field in ["body_limits", "stress_limits"]:
		for restriction in actor.get(field, {}).values():
			if restriction.get("blocks", []).has("move"):
				return reject("unable_to_move")
	draft.movement(task.actor, motion.samples)
	draft.spatial = motion
	if final:
		if task.enter:
			var contribution = permits.redeem(job.id, task.actor, task.slot, task.token, point)
			if contribution == null:
				return reject("obsolete_permit")
			draft.require("D2")
			draft.include(contribution)
		draft.set_fact(task.actor, "placement", task.target)
		draft.set_fact(task.actor, "pose", task.pose)
	return {"group": draft, "continue": not final and not stop, "interrupted": stop}

func settled(job: Dictionary, reply: Dictionary) -> void:
	if _contact.get(job.id) == facts.cursor().at and reply.status == "applied":
		reply.status = "interrupted"
	_contact.erase(job.id)
