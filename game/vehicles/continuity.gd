extends RefCounted
const Fixed = preload("structure.gd")
const EnvironmentRules = preload("environment.gd")
var opening := {}
var roots := {}
var ids := []

func deploy(content: Dictionary,address: Dictionary,store,saved: Dictionary,models: Dictionary) -> String:
	var request: Dictionary = content.get("modules",{}).get("H3",{})
	var seeds: Dictionary = request.get("fleet",{}).duplicate(true)
	if not content.entities.get("H3",{}).is_empty(): return "duplicate_source"
	var rows := {}
	if not saved.is_empty():
		opening = saved.owners.get("H3",{}).get("opening",{}).duplicate(true)
		if opening.get("address")!=address or opening.get("models")!=models: return "incompatible_deployment"
		rows = opening.rows.duplicate(true)
	else:
		var book: Dictionary = store.campaign.call(address.get("id",""))
		if book.has("error"): return book.error
		var prior := {}
		for root in book.get("vehicles",{}):
			var last: Dictionary = book.vehicles[root]
			var seed: Dictionary = seeds.get(root,{})
			seeds.erase(root)
			if last.destination=="place" and last.location!=address.get("location",""):
				if not seed.is_empty(): return "vehicle_at_other_site/"+root
				continue
			if last.destination=="party" and seed.is_empty(): continue
			if not seed.is_empty() and seed.get("model")!=last.model: return "reused_hull/"+root
			if last.get("version")!=1 or last.catalog!=models.get(last.model) or seed.get("model",last.model)!=last.model: return "incompatible_vehicle/"+root
			var retained: Dictionary = last.rows.duplicate(true)
			if last.destination=="party":
				if not seed.has("placement"): return "no_deployment/"+root
				retained[root].placement = seed.placement
			var state: Dictionary = retained[root].hull
			var gap = request.get("elapsed",{}).get(root,0)
			if not gap is int or gap<0: return "campaign_elapsed"
			state.pressure.clear()
			state.loads.clear()
			state.recovery = {"completed":""}
			state.occupancy.clear()
			state.uses.clear()
			var spec: Dictionary = models[last.model]
			# A step that needs an unbroken coupling or actual extraction
			# cannot resume from a previous battle's movement permission.
			for method in state.progress.keys():
				var steps: Array = spec.methods[method].steps
				var index: int = state.progress[method]
				if steps[index].effect not in ["withdraw","release"]: continue
				while index>0 and steps[index].effect not in ["drive","tow"]: index -= 1
				state.progress[method] = index
			var next := EnvironmentRules.deadline(state)
			while next>=0 and next<=last.at+gap:
				EnvironmentRules.advance(state,spec,next)
				next = EnvironmentRules.deadline(state)
			for source in state.sources.values():
				source.since = source.get("since",source.due-spec.period)-last.at-gap
				source.due -= last.at+gap
			state.next = EnvironmentRules.deadline(state)
			rows.merge(retained)
			prior[root] = last.revision
		for root in seeds:
			var seed: Dictionary = seeds[root]
			if root=="" or not models.has(seed.get("model")) or not seed.get("placement",{}).get("point") is Vector3: return "vehicle_definition"
			var built := Fixed.build(root,seed.model,models[seed.model],seed.placement)
			for id in built:
				if rows.has(id): return "duplicate_vehicle/"+id
				rows[id] = built[id]
			prior[root] = 0
		opening = {"address":address.duplicate(),"models":models.duplicate(true),"rows":rows.duplicate(true),"prior":prior}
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

func seal(world,proof: Dictionary) -> Dictionary:
	if proof.address!=opening.address or proof.at!=world.now or proof.seq!=world.cursor().seq: return {"error":"vehicle_boundary"}
	var entries := {}
	if opening.address.is_empty(): return {"items":entries}
	var rows: Dictionary = world.export_origins(["H3"]).get("H3",{})
	for root in roots:
		if not rows.has(root) or not proof.vehicles.has(root): return {"error":"missing_custody"}
		var spec: Dictionary = opening.models[roots[root]]
		var group := {root:rows[root]}
		for k in spec.parts:
			var id := Fixed.identity(root,k)
			if not rows.has(id): return {"error":"missing_component"}
			group[id] = rows[id]
		entries[root] = {"version":1,"model":roots[root],"catalog":spec,"rows":group,"revision":opening.prior[root]+1,
			"at":proof.at,"seq":proof.seq,"branch":proof.branch,"destination":proof.vehicles[root].destination,
			"location":opening.address.location}
	return {"items":entries}
