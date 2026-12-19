extends RefCounted
## G3. Only geometry at the supplied stamp is eligible. The cache is disposable.
var queries := 0
var _cache := {}

func visible(frame: Dictionary, who: String, point: Vector2, local: bool) -> bool:
	var pose: Dictionary = frame.poses[who]
	var origin: Vector2 = pose.position
	var delta := point - origin
	if delta.length() > 215 or delta.normalized().dot(pose.face) < 0.4:
		return false
	var memo: Dictionary = _cache.get_or_add(who,{})
	var old: Array = memo.get(point,[])
	if local and not old.is_empty() and old[0] == origin and old[1] == frame.walls:
		return old[2]
	queries += 1
	var clear := true
	for segment in frame.walls:
		if Geometry2D.segment_intersects_segment(origin,point,segment[0],segment[1]) != null:
			clear = false
			break
	if local:
		memo[point] = [origin,frame.walls.duplicate(true),clear]
	return clear
