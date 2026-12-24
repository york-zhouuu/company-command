extends RefCounted
## A leg is measured in elapsed movement time. Neither a load nor a wait
## re-interpolates the rest of the path from an already rounded pose.
const Zone = preload("../world/zone.gd")
const Track = preload("../world/trajectory.gd")

static func next(path: Dictionary, index: int, start: Dictionary, zone, passage) -> Dictionary:
	if start.has("host") or not start.get("point") is Vector3 or index<0 or index>path.usable:
		return {"error":"displaced"}
	if zone is AABB and Zone.contains(zone,start.point): return {"arrived":true}
	var node: Dictionary = path.nodes[index]
	var tolerance = node.get("error",0.0)
	if not (tolerance is float or tolerance is int) or not is_finite(tolerance) or tolerance<0:
		return {"error":"unknown_start"}
	if start.point.distance_to(node.point)>tolerance: return {"error":"displaced"}
	while index<path.usable:
		var goal: Vector3 = path.nodes[index+1].point
		var delta: Vector3 = goal-start.point
		if goal==start.point:
			index += 1
			continue
		var rule: Dictionary = passage.walking(path.method,path.formation,delta.length())
		if rule.is_empty() or rule.revision!=path.legs[index].revision: return {"error":"method_changed"}
		var first := start.duplicate(true)
		first.at = 0
		var last := first.duplicate()
		last.point = goal
		# A floor label is not a coordinate. Never infer the new storey
		# from a remembered destination.
		if goal.y!=first.point.y: last.erase("floor")
		last.at = rule.duration
		var line := [first,last]
		var crossing := Zone.first_common(zone,{"walker":line}) if zone is AABB else -1
		return {"line":line,"index":index,"through":crossing if crossing>=0 else rule.duration,
			"arrival":crossing>=0,"span":rule.span,"radius":rule.radius,
			"direction":delta.normalized()}
	return {"error":"not_in_zone"} if zone is AABB else {"finished":true}

static func pose(leg: Dictionary, elapsed: int) -> Dictionary:
	var place := Track.placement(Track.interpolate(leg.line,elapsed))
	if place.point.y!=leg.line.front().point.y: place.erase("floor")
	return place

static func sample(leg: Dictionary, began: int, elapsed: int, at: int) -> Dictionary:
	var result := pose(leg,elapsed+(at-began))
	result.at = at
	return result

static func horizon(leg: Dictionary, elapsed: int) -> int:
	return mini(leg.through-elapsed,leg.span)
