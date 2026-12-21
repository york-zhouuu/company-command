extends RefCounted
## Frozen G6 local frames (metres), mass (kg), work (J), time (µs).
const Geometry = preload("geometry_catalog.gd")

static func _volume(box) -> bool:
	return box is AABB and box.has_volume() and box.is_finite()

static func freeze(models: Dictionary,materials: Dictionary) -> String:
	for name in models:
		var spec: Dictionary = models[name]
		if spec.get("version")!=1 or not spec.get("parts") is Dictionary or spec.parts.is_empty(): return "vehicle_revision/"+name
		if not _volume(spec.get("bounds")) or spec.get("gravity",0)<=0 or spec.get("tolerance",0)<=0 or spec.get("mass",0)<=0: return "vehicle_frame/"+name
		if spec.get("transmit",0)<0 or spec.get("transmit",0)>=1: return "invalid_coupling"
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
		for use in spec.get("uses",{}).values():
			for k in use.get("fixed",[])+use.get("devices",{}).keys():
				if not spec.parts.has(k): return "unknown_requirement"
			if use.has("station") and not seats.has(use.station): return "unknown_station"
		for method in spec.get("methods",{}).values():
			if method.get("people",1)<1 or not spec.parts.has(method.get("part")) or method.get("reach",0)<=0 or method.get("steps",[]).is_empty(): return "vehicle_method"
			for step in method.steps:
				if not step.get("duration") is int or step.duration<=0 or step.get("cost",0)<0 or (step.get("cost",0)>0 and not step.has("tool")): return "work_step"
				if step.get("effect") not in ["inspect","brace","open","close","free","isolate","tow","drive","release","receive","withdraw"]: return "unsupported_intervention"
				if step.effect in ["open","close"] and not spec.parts[method.part].has("passage"): return "missing_gate"
				if step.effect in ["drive","tow"] and step.get("speed",0)<=0: return "vehicle_speed"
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
		choices.append({"method":key,"part":m.part,"team":m.get("people",1),"estimate":m.get("estimate"),
			"requirements":m.get("requirements",[]).duplicate(),"risk":m.get("risk",0),"unknown":m.get("unknown",[]).duplicate()})
	return choices

# G6 authoring paths are resolved against the named model. No accidental
# access to an occupant, a live port or an internal response through D3.
static func objectives(modules: Dictionary,roots: Dictionary,models: Dictionary) -> String:
	var rules := []
	for mission in modules.get("D5",{}).get("initial",[]): rules.append(mission.get("condition",{}))
	for target in modules.get("D4",{}).get("objectives",[]): rules.append(target.get("fact",{}))
	for condition in rules:
		if condition.get("kind")!="hull": continue
		var root: String = condition.get("subject","")
		if not roots.has(root): return "unbound_hull_objective"
		var model: Dictionary = models[roots[root]]
		var path: Array = condition.get("path",[])
		if path.size()==1 and model.get("uses",{}).has(path[0]):
			path = ["uses",path[0],"available"]
			condition.path = path
		if path.size()==2 and path==["recovery","completed"]: continue
		if path.size()!=3: return "unsupported_hull_objective"
		if path[0]=="parts" and model.parts.has(path[1]) and path[2] in ["open","remaining","braced","free","isolated"]: continue
		if path[0]=="uses" and model.get("uses",{}).has(path[1]) and path[2] in ["available","fixed"]: continue
		return "unknown_hull_condition"
	return ""
