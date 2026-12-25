extends RefCounted
## G6. Geometry is in metres in the deployed pose frame. All rates are
## per second, all deadlines and stage durations are integer microseconds.
var bodies := {}
var methods := {}
var version := ""

static func positive(v) -> bool:
	return (v is float or v is int) and is_finite(v) and v>0

func freeze(content: Dictionary) -> String:
	if content.is_empty():
		return ""
	if not content.get("version") is String or content.version.is_empty() or not content.get("bodies") is Dictionary or not content.get("methods") is Dictionary:
		return "medical_catalog"
	for name in content.bodies:
		var b: Dictionary = content.bodies[name]
		for key in ["zones","poses","functions"]:
			if not b.get(key) is Dictionary or b[key].is_empty():
				return "body/"+name+"/"+key
		for key in ["fatal","faint","recover","gravity","tolerance","effort_limit"]:
			if not positive(b.get(key)):
				return "body/"+name+"/"+key
		if b.faint>=b.fatal or b.effort_limit>=b.faint:
			return "vital_thresholds"
		for zone in b.zones:
			var tissue: Dictionary = b.zones[zone]
			for key in ["capacity","disable","impact","pressure","loss","heal","critical"]:
				if not positive(tissue.get(key)):
					return "response/"+zone+"/"+key
			if not tissue.get("exposure",{}) is Dictionary: return "invalid_exposure/"+zone
			for medium in tissue.get("exposure",{}):
				var rate = tissue.exposure[medium]
				if not medium is String or medium in ["","pressure"] or not (rate is float or rate is int) or not is_finite(rate) or rate<0:
					return "invalid_exposure/"+zone
			if tissue.disable>=tissue.critical or not tissue.get("signs") is Dictionary:
				return "regional_thresholds/"+zone
			for feature in tissue.signs.values():
				if not feature is Dictionary or not feature.get("value") is String:
					return "invalid_finding"
			if tissue.has("sensation") and not positive(tissue.sensation.get("intensity")):
				return "invalid_body_signal"
			for channel in tissue.get("external",{}):
				var signal_data: Dictionary = tissue.external[channel]
				if channel not in ["sound","light","vibration"] or not positive(signal_data.get("data",{}).get("intensity")):
					return "invalid_physical_signal"
			for stimulus in tissue.get("external",{}).values():
				if not positive(stimulus.get("radius")) or not stimulus.get("data") is Dictionary:
					return "external_sign"
		for pose in b.poses:
			var shape: Dictionary = b.poses[pose]
			if shape.size()!=b.zones.size():
				return "incomplete_pose/"+pose
			for zone in shape:
				if not b.zones.has(zone) or not shape[zone] is AABB or not shape[zone].has_volume():
					return "coverage/"+pose
		for function in b.functions:
			var options: Array = b.functions[function]
			if options.is_empty():
				return "missing_alternative"
			for chain in options:
				if not chain is Array or chain.is_empty():
					return "empty_chain"
				for zone in chain:
					if not b.zones.has(zone):
						return "unknown_zone"
		for function in b.get("exclusive",{}):
			var uses = b.exclusive[function]
			if not b.functions.has(function) or not uses is Array or uses.size()!=b.functions[function].size(): return "exclusive/"+function
			for i in uses.size():
				var chain: Array = b.functions[function][i]
				if not uses[i] is Array or uses[i].is_empty(): return "exclusive/"+function
				var seen := {}
				for zone in uses[i]:
					if zone not in chain or seen.has(zone): return "exclusive_zone/"+function
					seen[zone] = true
		for function in b.get("strenuous",[]):
			if not b.functions.has(function):
				return "unknown_function"
	for key in content.methods:
		var rule: Dictionary = content.methods[key]
		if rule.get("transferable",false) and (not rule.get("exchange_duration") is int or rule.exchange_duration<=0): return "exchange_duration/"+key
		if not rule.get("steps") is Array or rule.steps.is_empty() or not positive(rule.get("reach")) or not rule.get("people") is int or rule.people < 1 or not rule.get("resources") is Array:
			return "rescue_method/"+key
		for step in rule.steps:
			if not step.get("duration") is int or step.duration<=0 or step.get("op") not in ["prepare","inspect","dress","support","recover","release","move","clear","handover","evacuate","load","unload"]:
				return "rescue_step/"+key
			if step.get("resume","restart") not in ["restart","keep","spent"] or step.get("charge","finish") not in ["start","finish"]:
				return "rescue_terms/"+key
			if step.op in ["dress","support","recover"] and (not positive(step.get("strength")) or step.strength>1):
				return "rescue_dose/"+key
			if step.op=="support" and (not step.get("hold") is int or step.hold<=0):
				return "support_duration"
			if step.has("aftercare"):
				if step.op not in ["handover","evacuate"] or not step.has("tool") or step.get("cost",0)<=0 or not step.aftercare.get("duration") is int or step.aftercare.duration<=0 or not positive(step.aftercare.get("strength")) or step.aftercare.strength>1:
					return "unfunded_aftercare"
			if step.op=="evacuate" and not rule.get("destination",{}).get("area") is AABB:
				return "handoff_area"
			if step.op in ["load","unload"]:
				for field in ["formation","direction"]:
					if not step.get(field) is String or step[field].is_empty(): return "transfer_method/"+key
			if step.op in ["move","load","unload"] and not rule.get("movement") is String:
				return "rescue_motion"
			if step.op=="clear" and not positive(step.get("work")):
				return "clearance_work"
			if not step.get("cost",0) is int or step.get("cost",0)<0 or (step.get("cost",0)>0 and not step.has("tool")):
				return "rescue_supply"
			if step.has("tool") and (not step.tool is String or step.tool.is_empty()):
				return "rescue_supply"
	version = content.version
	bodies = content.bodies.duplicate(true)
	methods = content.methods.duplicate(true)
	return ""

# This catalog has no world reader. Hidden facts cannot affect the menu.
func options(known: Dictionary) -> Dictionary:
	var choices := {}
	for method in methods:
		var rule: Dictionary = methods[method]
		if known.has("allowed") and method not in known.allowed:
			continue
		if rule.has("sign") and rule.sign not in known.get("signs",[]):
			continue
		var duration := 0
		var missing := []
		for step in rule.steps:
			duration += step.duration+step.get("hold",0)
			if step.has("tool") and step.tool not in known.get("tools",[]):
				missing.append(step.tool)
		if rule.has("skill") and rule.skill not in known.get("skills",[]):
			missing.append(rule.skill)
		choices[method] = {"stages":preload("action_methods.gd").stages(rule),"unit":"us","unknown":["availability"],"until":known.get("until"),"resources":rule.resources.duplicate(),"people":rule.people,"minimum":duration,"check":missing,"reach":rule.reach}
	return {"version":version,"choices":choices}
