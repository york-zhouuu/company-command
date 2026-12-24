extends "../runtime/work.gd"
## E3. A gaze is an actual timed change, not a target lock or an AI choice.
var _profile: Callable

func configure(profile: Callable) -> void:
	_profile = profile

func direct(actor: String, id: String, intention: Dictionary, previous := 0) -> Dictionary:
	var p: Dictionary = _profile.call(actor)
	if p.is_empty():
		return {"status": "forbidden"}
	for key in intention:
		if not key in ["direction", "sense", "ignore", "duration", "scan"]:
			return {"status": "invalid_request"}
	var direction = intention.get("direction", Vector3.FORWARD)
	if not direction is Vector3 or not direction.is_normalized() or not intention.get("ignore", []) is Array:
		return {"status": "invalid_request"}
	for sense in intention.get("ignore", []) + [intention.get("sense", "light")]:
		if not p.channels.has(sense):
			return {"status": "invalid_channel"}
	if not intention.get("duration") is int or intention.duration <= 0 or not intention.get("scan", false) is bool:
		return {"status": "invalid_duration"}
	var load_value = p.get("scan_load", 0) if intention.get("scan", false) else 0
	var focus := intention.duplicate(true)
	focus.load = load_value
	return submit(JSON.stringify([actor, id]), facts.cursor().at + p.turn, {"actor": actor, "intent": focus}, previous)

func withdraw_absent() -> void:
	for job in clock.pending_work().values():
		if facts.read(job.data.actor,[]).status=="retired": cancel(result(job.id))

func restore(data: Dictionary) -> bool:
	if not super.restore(data): return false
	for job in clock.pending_work().values():
		if facts.read(job.data.actor,[]).status!="present": return false
	return true

func prepare(job: Dictionary, at: int) -> Dictionary:
	var actor: String = job.data.actor
	var change = facts.begin(job.id, actor, "attention", facts.cursor(), str(job.generation))
	var row: Dictionary = change.read(actor, ["body_limits", "stress_limits"])
	for key in ["body_limits", "stress_limits"]:
		for limit in row.get(key, {}).values():
			if "observe" in limit.get("blocks", []) or not limit.get("sensory", {}).get("conscious", true) or limit.get("sensory", {}).get("dead", false):
				return reject("incapacitated")
	var state: Dictionary = job.data.intent.duplicate(true)
	state.start = at
	state.until = at + state.duration
	change.set_fact(actor, "attention", state)
	return {"group": change}
