extends "foot_motion.gd"
## Handling and the independent physical body of the patient belong to rescue.
static func establish(plan: Dictionary, action: Dictionary, rule: Dictionary, start: int, end: int, port) -> bool:
	var goal := target(plan,port,port.cursor())
	var origin: Dictionary = port.position(action.patient,port.cursor())
	if goal.is_empty() or origin.status!="ok" or end<=start: return false
	var starts := {}
	for id in action.team+[action.patient]:
		var readout: Dictionary = port.read(id,["placement"],port.cursor())
		starts[id] = readout.get("facts",{}).get("placement",{})
	var result := translated(plan,starts,origin.pose.point,goal.point,rule.reach,start,end)
	if result.is_empty(): return false
	action.paths = result
	return true

# A transfer starts only after the patient is physically supported. The
# chosen target is not an authority to change the path after it has begun.
static func target(plan: Dictionary,port,cut: Dictionary) -> Dictionary:
	var end: Dictionary = plan.get("target",{}).duplicate(true)
	if not end.get("point") is Vector3 or not end.get("basis",Basis.IDENTITY) is Basis: return {}
	if not end.has("host"): return end
	var seat: Dictionary = port.position(plan.slot,cut)
	if seat.status!="ok" or end.host!=plan.slot or end.get("relation")!="occupant": return {}
	return {"point":seat.pose.point+seat.pose.basis*end.point,"basis":seat.pose.basis*end.get("basis",Basis.IDENTITY)}

static func handling(task: Dictionary,step: Dictionary,port,cut: Dictionary,due: int) -> bool:
	var goal := target(task.plan,port,cut)
	if goal.is_empty() or task.patient in task.team: return false
	task.origin_seq = cut.seq
	task.paths = {}
	task.transfer = {"direction":step.direction,"formation":step.formation,"resource":""}
	for id in task.team+[task.patient]:
		var row: Dictionary = port.read(id,["placement"],cut).get("facts",{})
		if not row.has("placement"): return false
		var first: Dictionary = row.placement.duplicate(true)
		var last := first.duplicate()
		if id==task.patient:
			if first.has("host"):
				if step.op!="unload" or first.host!=task.plan.slot: return false
				var prior: Dictionary = port.position(task.patient,cut)
				if prior.status!="ok": return false
				first = {"point":prior.pose.point,"basis":prior.pose.basis}
			last = goal.duplicate()
		else:
			var helper: Dictionary = port.position(id,cut)
			if helper.status!="ok": return false
		first.at = cut.at
		last.at = due
		task.paths[id] = [first,last]
	return true

static func translated(plan: Dictionary, starts: Dictionary, origin: Vector3, goal: Vector3, reach: float, start: int, end: int) -> Dictionary:
	var area: AABB = plan.get("area",AABB())
	if not area.has_volume() or not plan.get("formation") is String or not plan.get("direction") is String: return {}
	var paths := {}
	for id in starts:
		var first: Dictionary = starts[id].duplicate(true)
		if not first.has("point") or first.has("host") or first.point.distance_to(origin)>reach: return {}
		var last := first.duplicate(true)
		last.point += goal-origin
		if not area.has_point(first.point) or not area.has_point(last.point): return {}
		first.at = start
		last.at = end
		paths[id] = [first,last]
	return paths
