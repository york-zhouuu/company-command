extends RefCounted
## H4 owns physical capacity. C5 can contribute restrictions but not diagnoses.
static func valid(condition) -> bool:
	if not condition is Dictionary or not condition.get("gain", {}) is Dictionary:
		return false
	if not condition.get("conscious", true) is bool or not condition.get("dead", false) is bool:
		return false
	for factor in condition.get("gain", {}).values() + [condition.get("load", 0)]:
		if not (factor is float or factor is int) or not is_finite(factor) or factor < 0:
			return false
	return true

static func resolve(row: Dictionary) -> Dictionary:
	var result := {"awake": true, "dead": false, "load": 0.0, "gain": {}}
	for field in ["body_limits", "stress_limits"]:
		for entry in row.get(field, {}).values():
			var condition: Dictionary = entry.get("sensory", {})
			if field == "body_limits":
				result.dead = result.dead or condition.get("dead", false)
				result.awake = result.awake and condition.get("conscious", true)
			result.load += maxf(0, condition.get("load", 0))
			for sense in condition.get("gain", {}):
				result.gain[sense] = result.gain.get(sense, 1.0) * clampf(condition.gain[sense], 0, 1)
	result.awake = result.awake and not result.dead
	return result
