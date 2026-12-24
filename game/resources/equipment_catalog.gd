extends RefCounted
## G6. The frozen catalogue is independent of deployment and permissions.
const ACTIONS = ["inspect","operate","repair","patch","remove","install","wear","carry","deliver","drop","recover","transfer","charge","consume","unload","split","combine","discard","fire","intercept","enable","disable","strip"]
const SENSES = ["sound","light","vibration","body"]

static func freeze(models: Dictionary) -> String:
	for name in models:
		var rule = models[name]
		if not name is String or name.is_empty() or not rule is Dictionary or rule.get("version",0)<1 or not rule.get("functions") is Dictionary:
			return "invalid_model/"+str(name)
		if rule.get("limit",0)<0 or rule.get("bytes",0)<0 or rule.get("unit","piece")=="":
			return "invalid_store/"+name
		var functions: Dictionary = rule.functions
		for key in functions:
			var f: Dictionary = functions[key]
			for number in ["duration","cost","minimum_stock","cooldown","storage","note_bytes","drain"]:
				if not f.get(number,0) is int or f.get(number,0)<0:
					return "invalid_operation/"+name+"/"+key
			for key_list in ["all","any"]:
				for link in f.get(key_list,[]):
					if not link is String or link.is_empty() or ("/" not in link and not functions.has(link)):
						return "invalid_dependency/"+name
			for mode in f.get("fallback",[]):
				if mode==key or not functions.has(mode):
					return "invalid_mode/"+name
			for zone in f.get("parts",[]):
				if not rule.get("parts",{}).has(zone):
					return "invalid_part/"+name
			if f.has("output") and not valid_output(f.output):
				return "invalid_output/"+name
		for zone in rule.get("parts",{}):
			var part: Dictionary = rule.parts[zone]
			if part.get("strength",0)<=0 or part.get("wear",0)<0 or part.get("pressure",0)<0:
				return "invalid_material/"+name
			if part.has("region") and (not part.region is AABB or not part.region.has_volume()):
				return "invalid_region/"+name
			if not part.get("exposure",{}) is Dictionary: return "invalid_exposure/"+name
			for rate in part.get("exposure",{}).values():
				if not (rate is float or rate is int) or not is_finite(rate) or rate<0: return "invalid_exposure/"+name
			for response in part.get("response",{}).values():
				if response.get("absorb",0)<0 or response.get("absorb",0)>1 or response.get("damage",1)<0:
					return "invalid_response/"+name
		if rule.has("protection"):
			var layer: Dictionary = rule.protection
			if not layer.get("media",{}) is Dictionary: return "invalid_media/"+name
			for medium in layer.get("media",{}):
				var ratio = layer.media[medium]
				if not medium is String or medium in ["","pressure"] or not (ratio is float or ratio is int) or not is_finite(ratio) or ratio<0 or ratio>1: return "invalid_reduction/"+name
			if not layer.get("zones") is Array or not layer.get("order") is int or not functions.has(layer.get("function")) or layer.get("capacity",0)<=0 or layer.get("fraction",0)<=0 or layer.fraction>1:
				return "invalid_layer/"+name
		for key in rule.get("methods",{}):
			var method: Dictionary = rule.methods[key]
			if method.get("steps",[]).is_empty() or method.get("reach",0)<=0 or method.get("risk",0)<0:
				return "invalid_method/"+name+"/"+key
			var linked := {}
			for index in method.steps.size():
				var step: Dictionary = method.steps[index]
				if step.has("supplements"):
					var prior = step.supplements
					if not prior is int or prior<0 or prior>=index or linked.has(prior): return "invalid_supplement/"+key
					var first: Dictionary = method.steps[prior]
					if step.get("op") not in ["fire","intercept"] or first.op not in ["fire","intercept"]: return "missing_release_step/"+key
					var current: Dictionary = functions.get(step.get("function"),{}).get("output",{})
					var previous: Dictionary = functions[first.function].output
					if current.get("kind")!=previous.kind or current.get("unit")!=previous.unit: return "incompatible_supplement/"+key
					linked[prior] = true
				if step.get("op") not in ACTIONS or not step.get("duration") is int or step.duration<=0 or step.get("count",0)<0:
					return "invalid_step/"+key
				if step.op in ["operate","enable","disable"] and not step.has("function"):
					return "missing_method_function/"+key
				if step.has("function") and not functions.has(step.function):
					return "invalid_method_function/"+key
				if step.op in ["fire","intercept"] and not functions.get(step.get("function"),{}).has("output"):
					return "missing_emission/"+key
				if step.op in ["patch","repair"] and not rule.get("parts",{}).has(step.get("part")):
					return "missing_repair_part/"+key
				if step.op=="patch" and step.get("lifetime",0)<=0:
					return "missing_patch_limit/"+key
				for sense in step.get("signals",{}):
					if sense not in SENSES:
						return "invalid_signal/"+key
		for key in rule.get("sensors",{}):
			var spec: Dictionary = rule.sensors[key]
			if not spec.get("period") is int or not spec.get("ttl") is int or not spec.get("bytes") is int or not spec.get("buffer_bytes",0) is int:
				return "invalid_sample_unit/"+key
			if spec.get("error",0)<0 or spec.get("buffer_bytes",0)<0 or (spec.get("measure")=="function" and not functions.has(spec.get("observed"))):
				return "invalid_sample_rule/"+key
			if not functions.has(spec.get("function")) or spec.get("period",0)<=0 or spec.get("ttl",0)<=0 or spec.get("bytes",0)<=0 or spec.get("precision",0)<=0 or spec.get("unit","")=="":
				return "invalid_measure/"+key
			if spec.get("measure") not in ["position","stock","load","count","function"] or spec.get("field","") in ["","position","condition","floor","progress"]:
				return "invalid_source/"+key
			if spec.measure=="count" and (spec.get("range",0)<=0 or spec.get("kinds",[]).is_empty()):
				return "invalid_scope/"+key
	return ""

static func valid_output(output: Dictionary) -> bool:
	return output.get("unit","")!="" and output.get("kind","")!="" and output.get("amount",0)>0 and output.get("life",0)>0

static func _needs_surface(part: Dictionary) -> bool:
	if not part.get("response",{}).is_empty() or part.get("pressure",0)>0: return true
	for rate in part.get("exposure",{}).values():
		if rate>0: return true
	return false

static func needs_coverage(rule: Dictionary) -> bool:
	return rule.get("parts",{}).values().any(_needs_surface)

static func deploy(models: Dictionary, rows: Dictionary,coverage: Callable) -> String:
	for id in rows:
		var row: Dictionary = rows[id]
		var rule: Dictionary = models.get(row.get("model",""),{})
		if rule.is_empty() or row.get("kind")!="device" or not row.get("stock") is int or row.stock<0 or row.stock>rule.get("limit",row.stock):
			return "invalid_device/"+id
		if row.get("geometry",{}).get("physical",false) and row.get("mass",0)<=0:
			return "missing_mass/"+id
		# An independent contact response needs a real surface. Abstract
		# stock and worn layers may still have no independent envelope.
		var geometry: Dictionary = row.get("geometry",{})
		var parts: Array = rule.get("parts",{}).values()
		var regional := parts.any(func(p): return p.has("region"))
		if regional:
			for part in parts:
				if _needs_surface(part) and not part.has("region"): return "missing_contact_region/"+id
		elif needs_coverage(rule) and not coverage.call(geometry,row.get("pose","")):
			return "missing_contact_region/"+id
		if rule.has("stock_mass"):
			var mobility: Dictionary = row.get_or_add("mobility",{"methods":[]})
			if rule.stock_mass<0 or mobility.get("stock_mass",rule.stock_mass)!=rule.stock_mass:
				return "conflicting_mass/"+id
			mobility.stock_mass = rule.stock_mass
		if row.has("functions"):
			return "derived_field/"+id
		var state: Dictionary = row.get("service",{})
		if state.get("version",rule.version)!=rule.version:
			return "incompatible_model/"+id
		state.merge({"version":rule.version,"damage":{},"repairs":{},"patch":{},"cooldown":{},"active":{},"ports":{},"pressure":{},"epoch":1,"revision":1,"absorbed":0.0,"lots":{id:row.stock},"scrap":false})
		for part in state.damage:
			if not rule.get("parts",{}).has(part) or state.damage[part]<0:
				return "unknown_fault/"+id
		var quantity := 0
		for n in state.lots.values():
			if not n is int or n<0:
				return "invalid_lot/"+id
			quantity += n
		if quantity!=row.stock:
			return "unbalanced_lots/"+id
		row.service = state
		row.get_or_add("inscriptions",{})
		row.get_or_add("owner","")
		for variant in state.ports.values():
			if not rows.has(variant):
				return "missing_supply/"+id
		for sensor in state.get("subscriptions",{}):
			var binding: Dictionary = state.subscriptions[sensor]
			if not binding.get("id") is String or not binding.get("actor") is String or not binding.get("term") is int:
				return "unbound_sensor/"+id
			if not rule.get("sensors",{}).has(sensor):
				return "unknown_sensor/"+id
	return ""
