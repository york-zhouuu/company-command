extends RefCounted
## Candidate paths are restricted to identified convex cells and named joins.
## Each interior gate lists the points the actor can actually locate.
const Rules = preload("rules.gd")
const Track = preload("../world/trajectory.gd")

static func _inside(cell: Dictionary, a: Vector3, b: Vector3) -> bool:
	return cell.get("bounds") is AABB and cell.bounds.has_point(a) and cell.bounds.has_point(b)

static func candidates(motion: Dictionary) -> Dictionary:
	var result := {"paths": [], "decision": ""}
	var limits: Dictionary = motion.get("scope", {})
	var change: Dictionary = motion.get("variation", {})
	if not change.is_empty():
		result.decision = Rules.adjustment(limits, change)
		if result.decision != "allowed":
			return result
		if change.method != motion.method or change.party != [motion.actor] + motion.get("participants", []):
			result.decision = "decision_required"
			return result
	var paths: Array = [motion.samples]
	var cells: Array = motion.get("cells", [])
	if cells.is_empty():
		if not change.is_empty():
			result.decision = "location_required"
			return result
		result.paths = paths
		return result
	var rooms: Array = change.get("rooms", limits.get("rooms", []))
	for cell in cells:
		if not cell.get("room") in rooms:
			result.decision = "decision_required"
			return result
	var choices: Array = [[motion.samples.front()]]
	var host = motion.samples.front().get("host")
	for i in range(1, motion.samples.size()):
		var knot: Dictionary = motion.samples[i]
		var points := [knot.point]
		if i < motion.samples.size() - 1 and motion.get("together", {}).is_empty():
			points.append_array(motion.get("gates", {}).get(knot.at, []))
		var following := []
		for chain in choices:
			for point in points:
				for cell in cells:
					if cell.get("host") != host or not cell.get("room") in rooms or not cell.get("located", false):
						continue
					if not _inside(cell, chain.back().point, point):
						continue
					var next := knot.duplicate(true)
					next.point = point
					following.append(chain + [next])
					break
		choices = following
	result.paths = choices
	if choices.is_empty():
		result.decision = "location_required"
	return result

static func segment(motion: Dictionary, end: int) -> Dictionary:
	var short := motion.duplicate(true)
	if not motion.get("cargo",[]).is_empty() and not short.has("carrier_samples"):
		short.carrier_samples = motion.samples
	short.to = end
	short.samples = Track.section(motion.samples, motion.from, end)
	for key in ["together", "others"]:
		for id in motion.get(key, {}):
			short[key][id] = Track.section(motion[key][id], motion.from, end)
	if end < motion.to:
		short.target = {}
		short.pose = ""
	return short
