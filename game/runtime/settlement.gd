extends RefCounted
## D4 source for U9. Only E1 at the stopped, settled boundary can ask for
## this decision. A recorded end is not a permission to open a replay.
static func conclude(world, battle: String, branch: String, address: Dictionary, roster: Dictionary, rule: Dictionary, versions: Dictionary) -> Dictionary:
	var cut: Dictionary = world.cursor()
	if world.running or battle=="" or branch=="" or cut.at!=world.now:
		return {"error":"unsettled_battle"}
	var proof := {"version":1,"battle":battle,"branch":branch,"at":cut.at,"seq":cut.seq,
		"versions":versions.duplicate(),"address":address.duplicate(),"withdrawn":{}}
	var zones: Array = rule.get("exits",[])
	for zone in zones:
		if not zone is AABB or not zone.has_volume():
			return {"error":"invalid_exit"}
	for actor in roster:
		var row: Dictionary = world.row_at(actor,cut)
		if row.get("identity")!=roster[actor] or not row.get("present",false) or row.injuries.dead:
			continue
		var pose: Dictionary = world.location(actor,cut)
		if pose.is_empty():
			return {"error":"unresolved_custody"}
		# A scenario may end in place or require a physical extraction zone.
		if zones.is_empty() and rule.get("withdraw_present",true):
			proof.withdrawn[actor] = roster[actor]
		for zone in zones:
			if zone.has_point(pose.point):
				proof.withdrawn[actor] = roster[actor]
				break
	return proof
