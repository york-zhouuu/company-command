extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"G3","after":["E2"],
		"needs":["E2.read","E2.moving_load","G6.geometry","H4.occupied","E5.occupied","E3.curves"],
		"schema":schema,"refresh":refresh,
		"give":{"vehicle_limits":[["E3"],vehicle_limits],"cabin":[["E2"],cabin],"carried":[["E3"],carried],"sync":[["B2"],refresh],"review":[["E2"],query.review],
			"observe":[["E2"],observe],
			"geometry":[["E4"],geometry],
			"sweep":[["E3","E4"],query.body_sweep],
			"basis":[["E3"],query.local_basis],
			"reach":[["H3","E5","E3"],query.reachable],
			"device":[["E5"],query.device_measure]}}

const Queries = preload("queries.gd")
var query = Queries.new()
var _models := {}

func mount(content: Dictionary) -> String:
	parts.G3 = query
	_models = content.get("modules",{}).get("G6",{}).get("vehicles",{}).duplicate(true)
	return query.install(_read,queue.bind("G3",query),content.get("modules",{}).get("G3",{}),restoring)

func _read(scope: Dictionary):
	var permit = Queries.authorize(scope)
	return take("E2.read",[permit]) if permit is Dictionary else null

func ready() -> String:
	return query.connect_owners({"G6":take("G6.geometry"),"moving_hosts":ports["E3.curves"].bind(true)})

func phase(next: String) -> void:
	super.phase(next)
	query.set_phase(next)

func vehicle_limits(actor: String) -> Dictionary:
	var problem: String = query.synchronize()
	if problem!="": return {"error":problem}
	var context: Dictionary = query.context()
	if context.is_empty(): return {"error":"obsolete"}
	return {"normals":preload("review.gd").vehicle_limits(context.timeline.current,context.precision,actor)}

func carried(id: String,cut: Dictionary) -> Dictionary:
	return take("E2.moving_load",[id,cut])

func cabin(root: String,model: String,cut: Dictionary,through: int,tracks: Array,pressure := {}) -> Dictionary:
	if not _models.has(model) or query.synchronize()!="": return {"error":"missing_spatial_basis"}
	var context: Dictionary = query.context()
	if context.is_empty(): return {"error":"obsolete"}
	var result: Dictionary = context.timeline.at(cut)
	if result.has("error"): return result
	var local = preload("vehicle_contact.gd").new(take("G6.geometry"),ports["H4.occupied"],ports["E5.occupied"])
	if through<0: return local.measure(result.view,root,_models[model],cut)
	var curves: Dictionary = take("E3.curves",[cut,through])
	if curves.has("error"): return curves
	return local.interval(result.view,root,_models[model],curves.paths,cut,through,tracks,pressure)

func observe(check: Callable, request: Dictionary):
	return query.scope("B2",check,request)

func geometry(purpose: String,check: Callable,request: Dictionary):
	if purpose not in ["E4","E3","D2"]: return null
	return query.scope(purpose,check,request)

func refresh() -> String:
	return query.synchronize()

func schema() -> Dictionary:
	return S.grant({"version":2},{"spatial":true,"read":S.SPACE})
