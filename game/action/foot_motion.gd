extends RefCounted
## Shared E3 operation for a measured ground trajectory and its support proofs.
const WAIT = ["pending","partial","missing_basis","missing_geometry","uncertain_geometry","obsolete_geometry"]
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
	if not report.has("serial"):
		_reports.erase(id)
		return
	if confirmed=="":
		passage.cancel(report.actor,id,report.serial)
	else:
		passage.adopt(report.actor,id,report.serial,confirmed)
	_reports.erase(id)

static func paths(task: Dictionary) -> Dictionary:
	return task.get("paths",{}).duplicate(true)

func limit(job: Dictionary, start: int, through: int, rule: Dictionary, cut: Dictionary) -> int:
	var action: Dictionary = job.data
	discard(job.id)
	_serial += 1
	var actor: String = action.team.front()
	var others := {}
	var leader: Array = []
	for id in action.paths:
		var segment := Track.section(action.paths[id],start,through)
		var limits: Dictionary = constraints.call(id)
		if limits.has("error"):
			_reports[job.id] = {"status":"missing_basis"}
			return start
		for normal in limits.normals:
			for i in range(1,segment.size()):
				if (segment[i].point-segment[i-1].point).dot(normal)>0:
					_reports[job.id] = {"status":"blocked"}
					return start
		if id==actor:
			leader = segment
		else:
			others[id] = segment
	var plan: Dictionary = action.transfer if action.has("transfer") else action.plan
	var motion := {"version":1,"actor":actor,"id":job.id,"generation":_serial,"authorization":action.id,
		"resource":plan.get("resource",""),"formation":plan.formation,"method":rule.movement,
		"direction":plan.direction,"samples":leader,"participants":others.keys(),"together":others,
		"from":start,"to":through,"until":job.due,"action":action.id,"scope":scope.call(actor,plan,through) if scope.is_valid() else {}}
	if action.has("patient") and action.patient not in action.team:
		motion.passive = action.patient
		motion.assistance = {"helpers":action.team,"patient":action.patient,"reach":rule.reach,
			"origin":rule.get("origin",Vector3.ZERO),"contact":rule.get("contact",Vector3.ZERO)}
		if action.has("transfer") or rule.get("carry",false):
			motion.suspended = action.patient
	var report: Dictionary = passage.travel(cut,motion)
	report.actor = actor
	report.serial = _serial
	_reports[job.id] = report
	if report.get("status") not in ["clear","prefix","boundary"] or not report.has("holds"):
		return start
	return report.at

func report(id: String) -> Dictionary:
	return _reports.get(id,{})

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
		if not landing.is_empty() and actor==job.data.patient:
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
