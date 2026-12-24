extends RefCounted
const Track = preload("../world/trajectory.gd")

static func plan(reader,job: Dictionary,cut: Dictionary,due: int) -> Dictionary:
	var step: Dictionary = job.rule.steps[job.index]
	if step.effect not in ["drive","tow"]: return {}
	var task: Dictionary = job.plan
	var root: String = task.item
	var driver: String = task.get("tractor","") if step.effect=="tow" else root
	var subject: Dictionary = reader.read(root,["placement"],cut).get("facts",{})
	if subject.is_empty() or not task.get("destination") is Vector3 or step.get("speed",0)<=0: return {"error":"movement_basis"}
	var delta: Vector3 = task.destination-subject.placement.point
	var paths := {}
	for id in [root,driver]:
		if paths.has(id): continue
		var row: Dictionary = reader.read(id,["placement","hull"],cut).get("facts",{})
		if not row.has("hull") or row.placement.has("host"): return {"error":"attachment"}
		if id!=root and row.placement.point.distance_to(subject.placement.point)>step.get("coupling",0):
			return {"error":"out_of_reach"}
		var first: Dictionary = row.placement.duplicate(true)
		first.at = cut.at
		var last := first.duplicate(true)
		last.point += delta
		last.at = due
		paths[id] = [first,last]
	if job.rule.has("boundary") and arrival(job,paths,due)==cut.at:
		var held := {}
		for id in paths: held[id] = paths[id].front().point
		return {"stationary":held}
	if delta.is_zero_approx() or delta.length()>step.speed*(due-cut.at)/1000000.0: return {"error":"distance"}
	return {"paths":paths,"direction":delta.normalized(),"rule":{"speed":step.speed,"tolerance":step.get("tolerance",0.001)}}

# Keep the entire authorised line as the interpolation basis. Only the
# prefix to the first joint arrival is ever booked or published.
static func arrival(job: Dictionary, paths: Dictionary, through: int) -> int:
	if not job.rule.has("boundary"): return through
	return preload("../world/zone.gd").first_common(job.rule.boundary,paths)

static func move(reader,ticket: Dictionary,at: int,draft,cut: Dictionary) -> Dictionary:
	var basis := cut.duplicate()
	basis.at = ticket.start
	for id in ticket.data.paths:
		var path := Track.section(ticket.data.paths[id],ticket.start,at)
		var part = reader.begin(draft.key,id,"coupled_motion",basis,str(at))
		var before: Dictionary = part.read(id,["placement"])
		if before.get("placement")!=Track.placement(path.front()): return {"error":"displaced"}
		part.movement(id,path)
		part.spatial = {"actor":id,"from":ticket.start,"to":at,"samples":path}
		draft.include(part)
	draft.record.merge({"outward":"motion","active":[draft.subject],"end":at==ticket.due,"from":ticket.start},true)
	return {}
