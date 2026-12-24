extends RefCounted
## H3 P8. The fixed body survives. No seat, transient medium or operation does.
const Fixed = preload("structure.gd")
const Exposure = preload("environment.gd")
var opening := {}
var roots := {}
var ids := []

func deploy(content: Dictionary, _address: Dictionary, store, saved: Dictionary, models: Dictionary) -> String:
	var seeds: Dictionary = content.modules.get("H3",{}).get("fleet",{})
	if not content.entities.get("H3",{}).is_empty(): return "duplicate_source"
	var rows := {}
	if not saved.is_empty():
		opening = saved.owners.get("H3",{}).get("opening",{}).duplicate(true)
		if opening.get("models")!=models: return "incompatible_deployment"
		rows = opening.rows.duplicate(true)
		if store.has("vehicles"):
			var bound: Dictionary = store.vehicles.call()
			if bound.has("error"): return bound.error
			if opening.get("adopted")!=bound.references or opening.get("start")!=bound.start: return "foreign_hull_origin"
	else:
		var source: Dictionary = store.vehicles.call() if store.has("vehicles") else {"records":{},"start":0}
		if source.has("error"): return source.error
		if not content.modules.get("H3",{}).get("additions",[]) is Array: return "invalid_additions"
		var prior := {}
		var adopted := {}
		for root in seeds:
			var seed: Dictionary = seeds[root]
			if root=="" or not models.has(seed.get("model")) or not seed.get("placement",{}).get("point") is Vector3: return "vehicle_definition"
			if not seed.get("side") is String or seed.side=="": return "unknown_vehicle_side/"+root
			var spec: Dictionary = models[seed.model]
			var built := Fixed.build(root,seed.model,spec,seed.placement)
			var record: Dictionary = source.records.get(root,{})
			prior[root] = record.get("revision","")
			if not record.is_empty(): adopted[root] = prior[root]
			if record.get("status")=="unseen" and not source.initial and root not in content.modules.H3.get("additions",[]):
				return "unissued_vehicle/"+root
			if record.get("status","unseen")!="unseen":
				if record.status!="found" or record.version!=3: return "unavailable_hull/"+root
				var data: Dictionary = record.data
				if record.get("definition",{}).get("data")!=spec or data.get("model")!=seed.model or data.get("id")!=root:
					return "incompatible_vehicle/"+root
				if not data.get("parts") is Dictionary or data.parts.size()!=spec.parts.size() or not data.parts.has_all(spec.parts.keys()):
					return "missing_fixed/"+root
				var state: Dictionary = built[root].hull
				state.parts = data.parts.duplicate(true)
				if not data.get("progress") is Dictionary: return "missing_work/"+root
				state.progress = data.progress.duplicate(true)
				state.revision = data.revision
				state.released = data.released.duplicate(true)
				for k in spec.parts:
					built[Fixed.identity(root,k)].merge(Fixed.projection(root,k,spec,state),true)
			for id in built:
				if rows.has(id): return "duplicate_vehicle/"+id
				rows[id] = built[id]
		opening = {"models":models.duplicate(true),"rows":rows.duplicate(true),"prior":prior,"adopted":adopted,"start":source.start}
	for id in rows:
		var row: Dictionary = rows[id]
		if row.kind=="vehicle":
			if not models.has(row.hull.model) or not opening.prior.has(id): return "unknown_hull"
			roots[id] = row.hull.model
			for key in models[row.hull.model].parts:
				if rows.get(Fixed.identity(id,key),{}).get("placement",{}).get("host")!=id: return "missing_fixed/"+key
	if not rows.is_empty(): content.entities.H3 = rows
	ids = rows.keys()
	return ""


# Only installed changes travel with the hull. A later operation still
# requires a new job and the same physical checks as one in this battle.
static func _paid_steps(state: Dictionary) -> Dictionary:
	var carried := {}
	for method in state.progress:
		var done: Dictionary = state.progress[method]
		for index in done:
			var step: Dictionary = done[index]
			if step.effect not in ["brace","free","isolate","open","close"]: continue
			carried.get_or_add(method,{})[index] = {"part":step.part,"effect":step.effect,
				"superseded":step.get("superseded",false)}
	return carried

func seal(world, proof: Dictionary, rows: Dictionary) -> Dictionary:
	if proof.at!=world.now or proof.seq!=world.cursor().seq: return {"error":"vehicle_boundary"}
	var entries := {}
	var definitions := {}
	for root in opening.adopted:
		var grant: Dictionary = proof.vehicles.get(root,{})
		if grant.get("destination") not in ["party","ended"] or not rows.has(root): return {"error":"missing_custody/"+root}
		var model: String = roots[root]
		var spec: Dictionary = opening.models[model]
		var state: Dictionary = rows[root].hull.duplicate(true)
		for k in spec.parts:
			var id := Fixed.identity(root,k)
			if rows.get(id,{}).get("placement",{}).get("host")!=root: return {"error":"missing_component/"+id}
		var all := {}
		for part in spec.parts: all[part] = true
		Exposure.settle_loads(state,spec,rows[root].get("departure",{}).get("at",proof.at),all)
		definitions[model] = {"original":model,"version":spec.get("version",1),"data":spec}
		var body := {"id":root,"model":model,"parts":state.parts,"revision":state.revision,"released":state.released,"progress":_paid_steps(state)}
		if grant.destination=="ended": body.loss = "uncontrolled" if grant.takeover else "not_extracted"
		entries[root] = {"op":"write","version":3,"prior":opening.adopted[root],"definition":model,
			"at":opening.start+proof.at,"destination":grant.destination,"links":{},"data":body}
	return {"version":1,"battle":proof.battle,"branch":proof.branch,"at":proof.at,"seq":proof.seq,
		"records":entries,"added":[],"definitions":definitions}
