extends RefCounted
## Only active bearers are signers. The dependent body must still have
## a trajectory, mass, pose and clearance in the joint spatial review.
const Track = preload("../world/trajectory.gd")
var passage
var constraints: Callable
var scope: Callable
var _serial := 0
var _reports := {}

func discard(id: String, confirmed := "") -> void:
	if not _reports.has(id):
		return
	var report: Dictionary = _reports[id]
	if confirmed=="":
		passage.cancel(report.actor,id,report.serial)
	else:
		passage.adopt(report.actor,id,report.serial,confirmed)
	_reports.erase(id)

static func paths(task: Dictionary) -> Dictionary:
	return task.get("paths",{}).duplicate(true)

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
	task.paths = {}
	task.transfer = {"direction":step.direction,"formation":step.formation,"resource":""}
	for id in task.team+[task.patient]:
		var row: Dictionary = port.read(id,["placement"],cut).get("facts",{})
		if not row.has("placement"): return false
		var first: Dictionary = row.placement.duplicate(true)
		var last := first.duplicate()
		if id==task.patient:
			if first.has("host"): return false
			last = goal.duplicate()
		else:
			var helper: Dictionary = port.position(id,cut)
			if helper.status!="ok": return false
		first.at = cut.at
		last.at = due
		task.paths[id] = [first,last]
	return true

func limit(job: Dictionary, start: int, through: int, peers: Array, rule: Dictionary, cut: Dictionary) -> int:
	var action: Dictionary = job.data
	discard(job.id)
	_serial += 1
	var actor: String = action.team.front()
	var others := {}
	var leader: Array = []
	for id in action.paths:
		var segment := Track.section(action.paths[id],start,through)
		var limits: Dictionary = constraints.call(id)
		if limits.has("error"): return start
		for normal in limits.normals:
			for i in range(1,segment.size()):
				if (segment[i].point-segment[i-1].point).dot(normal)>0:
					return start
		if id==actor:
			leader = segment
		else:
			others[id] = segment
	var plan: Dictionary = action.transfer if action.has("transfer") else action.plan
	var motion := {"version":1,"actor":actor,"id":job.id,"generation":_serial,"authorization":action.id,
		"resource":plan.get("resource",""),"formation":plan.formation,"method":rule.movement,
		"direction":plan.direction,"samples":leader,"participants":others.keys(),"together":others,
		"from":start,"to":through,"until":job.due,"action":action.id,"scope":scope.call(actor,plan,through)}
	if action.patient not in action.team:
		motion.passive = action.patient
		motion.assistance = {"helpers":action.team,"patient":action.patient,"reach":rule.reach,
			"origin":rule.get("origin",Vector3.ZERO),"contact":rule.get("contact",Vector3.ZERO)}
		if action.has("transfer") or rule.get("carry",false):
			motion.suspended = action.patient
	var concurrent := []
	for peer in peers:
		if peer.id!=job.id:
			for id in peer.data.get("paths",{}):
				concurrent.append({"actor":id,"samples":peer.data.paths[id]})
	var report: Dictionary = passage.travel(cut,motion,concurrent)
	report.actor = actor
	report.serial = _serial
	_reports[job.id] = report
	if report.get("status") not in ["clear","prefix","boundary"] or not report.has("holds"):
		return start
	return report.at

func contribute(job: Dictionary, at: int, port, draft, landing := {}) -> bool:
	var report: Dictionary = _reports.get(job.id,{})
	if at<=job.start or report.get("at")!=at or not report.has("samples"):
		return false
	var routes: Dictionary = report.together.duplicate(true)
	routes[report.actor] = report.samples
	for actor in routes:
		var part = draft if actor==draft.subject else port.begin(draft.key,actor,"assisted_motion",draft.point)
		var row: Dictionary = part.read(actor,["placement","pose"])
		var path: Array = routes[actor]
		if row.get("placement")!=Track.placement(path.front()):
			return false
		part.movement(actor,path)
		var holds: Array = report.holds if actor==report.actor else []
		if report.companions.has(actor):
			holds = [report.companions[actor]]
		part.spatial = {"actor":actor,"samples":path,"from":job.start,"to":at,"holds":holds}
		if actor==job.data.patient and not landing.is_empty():
			part.set_fact(actor,"placement",landing)
			part.spatial.target = landing
			part.spatial.pose = row.pose
		var feet: Array = report.get("footprints",[]) if actor==report.actor else report.get("party_feet",{}).get(actor,[])
		for foot in feet:
			if foot.at==at:
				part.support_at(foot)
		if part!=draft:
			draft.include(part)
	for dependency in report.acquire:
		draft.acquire(dependency)
	return true

func capture() -> int:
	return _serial

func restore(serial: int) -> void:
	_serial = serial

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
