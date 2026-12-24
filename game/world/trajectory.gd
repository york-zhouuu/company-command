extends RefCounted
## Metric space, Y up. Points in a segment share one parent frame.
static func valid(samples: Array) -> bool:
	if samples.size() < 2:
		return false
	var previous := -1
	for sample in samples:
		if not sample is Dictionary or not sample.get("at") is int or sample.at <= previous:
			return false
		if not sample.get("point") is Vector3 or not sample.get("basis", Basis.IDENTITY) is Basis:
			return false
		if sample.get("host", "") != samples[0].get("host", ""):
			return false
		previous = sample.at
	return true

static func interpolate(samples: Array, at: int) -> Dictionary:
	if samples.is_empty() or at < samples.front().at or at > samples.back().at:
		return {}
	var left: Dictionary = samples.front()
	for right in samples:
		if at == right.at:
			return right.duplicate(true)
		if right.at > at:
			var fraction := float(at - left.at) / float(right.at - left.at)
			var pose: Dictionary = left.duplicate(true)
			pose.point = left.point.lerp(right.point, fraction)
			var turn: Basis = left.get("basis", Basis.IDENTITY)
			pose.basis = turn.slerp(right.get("basis", Basis.IDENTITY), fraction)
			pose.at = at
			return pose
		left = right
	return {}

static func section(samples: Array, start: int, end: int) -> Array:
	if end <= start:
		return []
	var segment := [interpolate(samples, start)]
	for sample in samples:
		if sample.at > start and sample.at < end:
			segment.append(sample.duplicate(true))
	segment.append(interpolate(samples, end))
	return segment

static func placement(sample: Dictionary) -> Dictionary:
	var location := sample.duplicate(true)
	location.erase("at")
	location.erase("pose")
	return location

# The reached prefix remains in its original frame, before any transfer.
static func reached(paths: Dictionary) -> Dictionary:
	var patch := {}
	for id in paths:
		var end: Dictionary = paths[id].back()
		patch[id] = {"placement":placement(end)}
		if end.has("pose"): patch[id].pose = end.pose
	return patch
