extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"G3","after":["E2"],
		"needs":[{"name":"H5.contours","optional":true},"G6.propagation","E2.read","E2.moving_load","G6.geometry","H4.occupied","E5.occupied",{"name":"E3.curves","version":2},"E2.flight_basis","E2.structure_motion","E2.opening_regions"],
		"schema":schema,"refresh":refresh,
		"give":{"track_measure":[["E5"],_sensor.device],"onboard":[["E2"],_sensor.onboard],"flight_span":[["H5"],_flight.certify],"flight_resolve":[["E2"],_flight.resolve],
			"vehicle_limits":[["E3"],vehicle_limits],"cabin":[["E2"],cabin],"carried":[["E3"],carried],"sync":[["B2"],refresh],"review":[["E2"],query.review],
			"observe":[["E2"],observe],"field_light":[["E2"],field_light],"field_exposure":[["E2"],_flight.field_exposure],
			"geometry":[["E4"],geometry],"claim_origin":[["E4"],claim_origin],
			"sweep":[["E3","E4"],query.body_sweep],
			"basis":[["E3"],query.local_basis],
			"reach":[["H3","E5","E3"],query.reachable],
			"device":[["E5"],query.device_measure]}}

const Queries = preload("queries.gd")
var query = Queries.new()
var _flight = preload("flight_span.gd").new()
var _models := {}
var _sensor = preload("flight_sensor.gd").new()

func mount(content: Dictionary) -> String:
	parts.G3 = query
	_models = content.get("modules",{}).get("G6",{}).get("vehicles",{}).duplicate(true)
	return query.install(_read,queue.bind("G3",query),content.get("modules",{}).get("G3",{}),restoring)

func _read(scope: Dictionary):
	var permit = Queries.authorize(scope)
	return take("E2.read",[permit]) if permit is Dictionary else null

func ready() -> String:
	var regions = preload("vehicle_contact.gd").new(take("G6.geometry"),ports["H4.occupied"],ports["E5.occupied"])
	_sensor.install(query,take("G6.propagation").profiles,ports.get("H5.contours",Callable()))
	_flight.install(query,regions,ports["E3.curves"],ports["E2.flight_basis"],take("G6.propagation"),_models)
	return query.connect_owners({"opening_regions":ports["E2.opening_regions"],"structure_motion":ports["E2.structure_motion"],"G6":take("G6.geometry"),"models":_models,"moving_hosts":ports["E3.curves"].bind(true)})

func phase(next: String) -> void:
	super.phase(next)
	query.set_phase(next)

# Inspect the original occupancy of two submitted envelopes, or the fixed
# apertures crossed by one. Never run a new live reach or sensor forecast.
func claim_origin(cut: Dictionary, work: Dictionary) -> Dictionary:
	if not restoring or stage!="preparing" or not (work.has("peer") or work.get("allocation",false)): return {}
	var context: Dictionary = query.context()
	if context.is_empty() or cut.run!=context.point.run or cut.seq>context.point.seq or cut.at>context.point.at: return {}
	var frame: Dictionary = context.timeline.at(cut)
	if not frame.has("view"): return {}
	context.point = cut
	context.timeline = {"current":frame.view}
	context.structure = func(_cut,through): return {"paths":{},"at":through}
	return preload("operation_window.gd").measure(context,work)

func vehicle_limits(actor: String) -> Dictionary:
	var problem: String = query.synchronize()
	if problem!="": return {"error":problem}
	var context: Dictionary = query.context()
	if context.is_empty(): return {"error":"obsolete"}
	return {"normals":preload("review.gd").vehicle_limits(context.timeline.current,context.precision,actor)}

func carried(id: String,cut: Dictionary) -> Dictionary:
	return take("E2.moving_load",[id,cut])

func cabin(root: String,model: String,cut: Dictionary,through: int,tracks: Array,pressure := {},fleet := {}) -> Dictionary:
	if not _models.has(model) or query.synchronize()!="": return {"error":"missing_spatial_basis"}
	var context: Dictionary = query.context()
	if context.is_empty(): return {"error":"obsolete"}
	var result: Dictionary = context.timeline.at(cut)
	if result.has("error"): return result
	var local = preload("vehicle_contact.gd").new(take("G6.geometry"),ports["H4.occupied"],ports["E5.occupied"])
	if through<0:
		var partition = null
		if not fleet.is_empty():
			partition = preload("exposure_partition.gd").new()
			var issue: String = partition.open(result.view,fleet,_models,cut.at)
			if issue!="": return {"error":issue}
		return local.measure(result.view,root,_models[model],cut,partition)
	var curves: Dictionary = take("E3.curves",[cut,through])
	if curves.has("error"): return curves
	return local.interval(result.view,root,_models[model],curves.paths,cut,through,tracks,pressure,fleet,_models)

func field_light(cut: Dictionary,fleet: Dictionary,origin: Vector3,end: Vector3,regions: Array,paths: Dictionary) -> Dictionary:
	var context: Dictionary = query.context()
	if context.is_empty(): return {"error":"missing_optical_cut"}
	var result: Dictionary = context.timeline.at(cut)
	if result.has("error"): return result
	var box := AABB(origin,Vector3.ZERO).expand(end)
	for region in regions: box = box.expand(region.point)
	var span = preload("span.gd").new(result.view,paths,cut.at,cut.at)
	if not span.missing.is_empty(): return {"error":"missing_optical_motion"}
	var barriers := preload("field_geometry.gd").obstacles(result.view,fleet,_models,box.grow(context.precision.meters),cut.at,span)
	if barriers.has("error"): return barriers
	return preload("field_geometry.gd").optics(origin,end,regions,barriers.items)

func observe(check: Callable, request: Dictionary):
	return query.scope("B2",check,request)

func geometry(purpose: String,check: Callable,request: Dictionary):
	if purpose not in ["E4","E3","D2"]: return null
	return query.scope(purpose,check,request)

func refresh() -> String:
	return query.synchronize()

func schema() -> Dictionary:
	return S.grant({"version":2},{"spatial":true,"read":S.SPACE})
