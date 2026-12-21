extends RefCounted
## E2. Only physical samples leave this projection. No list of potential enemies.
const Limits = preload("../people/sensory_limits.gd")
var reader

func alive(actor: String) -> bool:
	var row: Dictionary = reader.read(actor, ["identity","body_limits"]).get("facts", {})
	return row.has("identity") and not Limits.resolve(row).dead

func position(subject: String):
	var point: Dictionary = reader.position(subject,reader.cursor())
	return point.pose.point if point.status == "ok" else null

func operating(actor: String, op: String) -> bool:
	var row: Dictionary = reader.read(actor, ["identity","body_limits","stress_limits"]).get("facts", {})
	if not row.has("identity") or not Limits.resolve(row).awake:
		return false
	for field in ["body_limits","stress_limits"]:
		for item in row.get(field, {}).values():
			var blocked: Array = item.get("blocks", [])
			if op in blocked or "communicate" in blocked or (op == "send" and "transmit" in blocked):
				return false
	return true

func link(rule: Dictionary, start, end: String) -> Dictionary:
	var a = start if start is Vector3 else position(start)
	var b = position(end)
	if a == null or b == null:
		return {}
	var distance: float = a.distance_to(b)
	var loss := 0.0
	var slow := 1.0
	var capacity: int = rule.capacity
	for site in rule.get("environment", []):
		var row: Dictionary = reader.read(site,["environment"]).get("facts", {})
		var center = position(site)
		if center == null or not row.has("environment"):
			return {}
		var climate: Dictionary = row.environment
		var near: Vector3 = a if a == b else Geometry3D.get_closest_point_to_segment(center,a,b)
		if near.distance_to(center) > climate.get("radius", INF):
			continue
		var medium: Dictionary = climate.get("communication", {}).get(rule.get("band",rule.mode), {})
		loss += medium.get("interference",0.0)
		slow *= maxf(1.0,medium.get("delay_factor",1.0))
		capacity = mini(capacity, medium.get("capacity",capacity))
	if distance > rule.get("range",INF) or loss > rule.get("interference",INF) or capacity <= 0:
		return {}
	return {"capacity":capacity,"delay":ceili(slow * rule.get("delay",0))}

func sample(actor: String, field: String, rule: Dictionary):
	match field:
		"position":
			var p = position(actor)
			return null if p == null else p.snapped(Vector3.ONE * rule.get("precision",0.0))
		"floor":
			return reader.read(actor,["placement"]).get("facts",{}).get("placement",{}).get("floor")
		"condition":
			var row: Dictionary = reader.read(actor,["body_limits"]).get("facts",{})
			if not row.has("body_limits"):
				return null
			return "limited" if not row.body_limits.is_empty() else "available"
	return null

func stimulus(draft, profile: Dictionary, action: Dictionary, at: int) -> void:
	var data: Dictionary = profile.get("data",{}).duplicate(true)
	data.intensity = profile.intensity
	var start: int = action.start
	if action.has("speech"):
		if action.get("sentence_version")==1:
			data.sentence = {"from":start,"to":at,"text":action.speech,"version":1,
				"receipt":action.utterance,"recording":action.get("recording",false)}
	if action.has("contact"):
		data.contact = action.contact
		data.skill = profile.get("skill","")
	draft.emit_interval(action.id,profile.kind,profile.radius,data,start,at)
	if profile.get("private",false) or action.op == "display":
		draft.pulses.back().recipient = action.actor
