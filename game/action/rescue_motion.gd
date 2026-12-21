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

static func establish(plan: Dictionary, action: Dictionary, rule: Dictionary, start: int, end: int) -> bool:
	var travel: Dictionary = plan.get("motion",{})
	var people: Array = action.team.duplicate()
	if action.patient not in people:
		people.append(action.patient)
	if not travel.get("paths") is Dictionary or not travel.get("direction") is String or not travel.get("formation") is String:
		return false
	var result := {}
	for id in people:
		var path: Array = travel.paths.get(id,[]).duplicate(true)
		if not Track.valid(path) or path.front().at!=0 or path.back().at!=end-start:
			return false
		for sample in path:
			sample.at += start
		result[id] = path
	for id in action.team:
		for knot in result[id]+result[action.patient]:
			var a := Track.interpolate(result[id],knot.at)
			var b := Track.interpolate(result[action.patient],knot.at)
			if a.get("host")!=b.get("host") or a.point.distance_to(b.point)>rule.reach:
				return false
	action.paths = result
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
		for normal in constraints.call(id):
			for i in range(1,segment.size()):
				if (segment[i].point-segment[i-1].point).dot(normal)>0:
					return start
		if id==actor:
			leader = segment
		else:
			others[id] = segment
	var plan: Dictionary = action.plan.motion
	var motion := {"version":1,"actor":actor,"id":job.id,"generation":_serial,"authorization":action.id,
		"resource":plan.get("resource",""),"formation":plan.formation,"method":rule.movement,
		"direction":plan.direction,"samples":leader,"participants":others.keys(),"together":others,
		"from":start,"to":through,"until":job.due,"action":action.id,"scope":scope.call(actor,plan,through)}
	if action.patient not in action.team:
		motion.passive = action.patient
		if rule.get("carry",false):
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

func contribute(job: Dictionary, at: int, port, draft) -> bool:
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
