extends RefCounted
## G3. Intersect a measured contact with the actual pose, splitting
## overlap once. Never assign an unmapped point to an arbitrary limb.
static func coverage(view, id: String, cut: Dictionary, hit: Dictionary, profile: Dictionary) -> Dictionary:
	var where: Dictionary = view.position(id,cut)
	var pose = view.read(id,["pose"],cut).get("facts",{}).get("pose")
	if where.get("status")!="ok" or not profile.poses.has(pose) or not hit.get("point") is Vector3:
		return {}
	var frame := Transform3D(where.pose.basis,where.pose.point)
	var inverse := frame.affine_inverse()
	var point: Vector3 = inverse*hit.point
	var shape: Dictionary = profile.poses[pose]
	var area := AABB(point,Vector3.ZERO)
	if hit.get("region") is AABB and hit.region.has_volume():
		area = inverse*hit.region
	var weights := {}
	var total := 0.0
	for zone in shape:
		var extent: AABB = shape[zone]
		var size := extent.intersection(area).get_volume() if area.has_volume() else 0.0
		if size>0:
			weights[zone] = size
			total += size
	if total<=0:
		var least: float = profile.tolerance
		for zone in shape:
			var extent: AABB = shape[zone]
			var distance := point.distance_to(point.clamp(extent.position,extent.end))
			if distance > least:
				continue
			if distance < least:
				weights.clear()
				least = distance
			weights[zone] = 1.0
		total = weights.size()
	for zone in weights:
		weights[zone] /= total
	return weights
