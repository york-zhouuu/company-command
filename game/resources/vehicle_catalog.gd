extends RefCounted
## Frozen G6 local frames (metres), mass (kg), work (J), time (µs).
const Geometry = preload("geometry_catalog.gd")

static func _volume(box) -> bool:
	return box is AABB and box.has_volume() and box.is_finite()

static func _mapped(action,bodies: Dictionary) -> bool:
	if not action is String: return false
	if action=="": return true
	for body in bodies.values():
		if not body.get("functions",{}).has(action): return false
	return not bodies.is_empty()

static func freeze(models: Dictionary,materials: Dictionary,bodies: Dictionary,equipment: Dictionary) -> String:
	for name in models:
		var spec: Dictionary = models[name]
		if spec.get("version")!=1 or not spec.get("parts") is Dictionary or spec.parts.is_empty(): return "vehicle_revision/"+name
		if not _volume(spec.get("bounds")) or spec.get("gravity",0)<=0 or spec.get("tolerance",0)<=0 or spec.get("mass",0)<=0: return "vehicle_frame/"+name
		if spec.get("transmit",0)<0 or spec.get("transmit",0)>1: return "invalid_coupling"
		if not spec.get("period") is int or spec.period<=0: return "vehicle_interval/"+name
		var rooms: Dictionary = spec.get("rooms",{})
		for r in rooms:
			if not _volume(rooms[r]) or not spec.bounds.encloses(rooms[r]): return "compartment/"+r
			for other in rooms:
				if r!=other and rooms[r].intersects(rooms[other]): return "ambiguous_compartment"
		var seats := {}
		for id in spec.parts:
			var p: Dictionary = spec.parts[id]
			if id=="" or not p.get("frame") is Transform3D or not Geometry.rigid(p.frame.basis) or not _volume(p.get("box")): return "local_frame/"+id
			if not spec.bounds.grow(spec.tolerance).encloses(p.frame*p.box): return "outside_hull/"+id
			if not materials.has(p.get("material")) or p.get("strength",0)<=0 or p.get("mass",0)<=0: return "material/"+id
			if p.get("bearing",0)<0 or p.get("axis",0) not in [0,1,2]: return "bearing/"+id
			for k in p.get("supports",[])+p.get("links",[]):
				if k==id or not spec.parts.has(k): return "attachment/"+id
			for sense in p.get("signals",{}):
				var profile: Dictionary = p.signals[sense]
				if sense not in ["light","sound","vibration"] or profile.get("radius",-1)<0 or not profile.get("data") is Dictionary: return "vehicle_signal"
			if p.get("seat",false):
				if not p.get("socket",[]).is_empty(): return "mixed_seat_and_mount/"+id
				seats[id] = true
			if p.get("seal_loss",0)<0 or p.get("seal_loss",0)>p.strength: return "invalid_seal/"+id
			for attr in ["failure","disconnect","detach","jam"]:
				if p.has(attr) and (p[attr]<0 or p[attr]>1): return "invalid_threshold/"+id
			for factor in p.get("response",{}).values():
				if factor<0: return "invalid_response/"+id
			if p.get("creep",0)<0 or p.get("deformation",0)<0: return "invalid_deformation"
			if p.has("passage"):
				var gate: Dictionary = p.passage
				if not gate.get("open") is bool or not gate.get("methods") is Array or not gate.get("directions") is Array or gate.get("height",0)<=0 or gate.get("width",0)<=0: return "opening/"+id
				if not gate.get("axis",p.get("axis",0)) in [0,1,2]: return "gate_axis/"+id
				if not gate.directions.is_empty():
					if not gate.get("positive") is String or not gate.get("negative") is String or gate.positive==gate.negative: return "gate_orientation/"+id
					for allowed in gate.directions:
						if allowed not in [gate.positive,gate.negative]: return "gate_direction/"+id
				if gate.has("load_limit") and gate.load_limit<0: return "gate_load/"+id
				for rate in gate.get("flow",{}).values():
					if rate<0: return "invalid_flow/"+id
				var sides: Array = gate.get("sides",[])
				if sides.size()>2 or (sides.size()==2 and sides[0]==sides[1]): return "invalid_connection/"+id
				for side in sides:
					if not rooms.has(side): return "unknown_compartment"
			if p.has("release"):
				var source: Dictionary = p.release
				if source.get("threshold",0)<0 or source.get("threshold",0)>p.strength or source.get("resolution",0.000001)<=0: return "invalid_release_limit/"+id
				if not rooms.has(source.get("room")) or source.get("type","")=="" or source.get("reserve",0)<=0 or source.get("rate",0)<=0 or source.get("decay",0)<=0 or source.get("decay",0)>1 or source.get("dose",0)<=0 or source.dose>1: return "invalid_release/"+id
		for name_use in spec.get("uses",{}):
			var use: Dictionary = spec.uses[name_use]
			if use.has("station") and not _mapped(use.get("action",name_use),bodies): return "unmapped_station/"+name_use
			for k in use.get("fixed",[])+use.get("devices",{}).keys():
				if not spec.parts.has(k): return "unknown_requirement"
			if use.has("station") and not seats.has(use.station): return "unknown_station"
			for mount in use.get("devices",{}):
				var sockets: Array = spec.parts[mount].get("socket",[])
				if sockets.is_empty(): return "missing_socket/"+mount
				var possible := false
				for model in sockets:
					if not equipment.has(model): return "unknown_device/"+model
					var functions: Dictionary = equipment[model].functions
					if functions.has(use.devices[mount]) and "H3" in functions[use.devices[mount]].get("consumers",["H3"]): possible = true
				if not possible: return "unmapped_device/"+mount
		for method in spec.get("methods",{}).values():
			if method.get("people",1)<1 or not spec.parts.has(method.get("part")) or method.get("reach",0)<=0 or method.get("steps",[]).is_empty(): return "vehicle_method"
			for step in method.steps:
				if not _mapped(step.get("action","service"),bodies): return "unmapped_action"
				if not step.get("cost",0) is int or not step.get("quantity",1) is int or step.get("quantity",1)<=0 or step.get("load",0)<0: return "vehicle_use"
				if not step.get("duration") is int or step.duration<=0 or step.get("cost",0)<0 or (step.get("cost",0)>0 and not step.has("tool")): return "work_step"
				if step.get("effect") not in ["inspect","brace","open","close","free","isolate","tow","drive","release","receive","withdraw"]: return "unsupported_intervention"
				if step.effect=="inspect":
					var face = step.get("normal")
					if face!=null and (not face is Vector3 or not face.is_normalized() or face.abs()[face.abs().max_axis_index()]!=1.0): return "inspection_face"
					if step.has("access") and (face==null or not spec.parts.get(step.access,{}).has("passage")): return "inspection_access"
				if step.effect in ["open","close"] and not spec.parts[method.part].has("passage"): return "missing_gate"
				if step.effect in ["drive","tow"] and step.get("speed",0)<=0: return "vehicle_speed"
				if step.effect=="drive" and not spec.get("uses",{}).get(step.get("use","drive"),{}).has("station"): return "missing_driver"
				if step.effect=="tow" and step.get("coupling",0)<=0: return "missing_coupling"
				if step.effect in ["brace","free"] and not step.has("tool"): return "missing_tool"
				if step.effect=="brace" and not step.has("material") and step.get("cost",0)==0: return "missing_material"
	return ""

static func options(models: Dictionary,known: Dictionary) -> Array:
	var methods: Dictionary = models.get(known.get("model"),{}).get("methods",{})
	var choices := []
	for key in methods:
		var m: Dictionary = methods[key]
		if m.get("sign","")!="" and m.sign not in known.get("signs",[]): continue
		if key not in known.get("methods",[]) or m.part not in known.get("parts",[]): continue
		var duration := 0
		var cost := 0
		var required: Array = m.get("resources",[]).duplicate()
		var missing := []
		var unknown: Array = m.get("unknown",[]).duplicate()
		for step in m.steps:
			duration += step.duration
			cost += step.get("cost",0)
			if step.has("material"): cost += step.get("quantity",1)
			var skill: String = step.get("skill",m.get("skill",""))
			if skill!="" and skill not in known.get("skills",[]) and skill not in missing: missing.append(skill)
			for name in ["tool","material"]:
				if step.has(name) and step[name] not in required: required.append(step[name])
			if step.effect in ["drive","tow"] and "mounted_mode" not in unknown: unknown.append("mounted_mode")
		choices.append({"unit":"us","version":known.get("version"),"until":known.get("until"),"method":key,"part":m.part,"team":m.get("people",1),"estimate":m.get("estimate"),
			"minimum":duration,"minimum_cost":cost,"resources":required,"missing_skills":missing,
			"requirements":m.get("requirements",[]).duplicate(),"risk":m.get("risk",0),"unknown":unknown})
	return choices

# Resolve once on the very arrays that D4 and D5 receive. A model may
# arrive through campaign deployment, so defer that binding alone.
static func freeze_targets(opening: Dictionary) -> Dictionary:
	var conditions := []
	for mission in opening.missions: conditions.append(mission.get("condition",{}))
	for goal in opening.objectives: conditions.append(goal.get("fact",{}))
	var targets := {}
	var migrated := false
	for condition in conditions:
		if condition.get("kind")!="hull": continue
		var id: String = condition.get("subject","")
		if id=="" or not condition.get("path") is Array: return {"error":"unbound_hull_objective"}
		var path: Array = condition.path
		if path.size()==1:
			migrated = true
			condition.path = ["uses",path[0],"available"]
		targets.get_or_add(id,[]).append(condition.path.duplicate())
	return {"bindings":targets,"migrated":migrated}

static func objectives(targets: Dictionary,roots: Dictionary,models: Dictionary) -> String:
	for root in targets:
		if not roots.has(root): return "unbound_hull_objective"
		var model: Dictionary = models[roots[root]]
		for path in targets[root]:
			if path==["recovery","completed"]: continue
			if path.size()!=3: return "unsupported_hull_objective"
			if path[0]=="parts" and model.parts.has(path[1]) and path[2] in ["open","remaining","braced","free","isolated"]: continue
			if path[0]=="uses" and model.get("uses",{}).has(path[1]) and path[2] in ["available","fixed"]: continue
			return "unknown_hull_condition"
	return ""
