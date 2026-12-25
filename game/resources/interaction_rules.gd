extends RefCounted
## Authored in the closed member's local frame. Sensors and mount stay on the frame.
## A stroke is a rotation OR a translation. Fraction is always measured from closed.
static func pose(rule: Dictionary, fraction: float) -> Transform3D:
	var t := clampf(fraction,0.0,1.0)
	if rule.motion=="slide": return Transform3D(Basis.IDENTITY,rule.travel*t)
	var spin := Basis(rule.axis,rule.angle*t)
	return Transform3D(spin,rule.pivot-spin*rule.pivot)

static func positive(value) -> bool:
	return (value is int or value is float) and is_finite(value) and value>0

static func validate(models: Dictionary, equipment: Dictionary, medical) -> String:
	for model in models:
		var rule = models[model]
		if not rule is Dictionary or not rule.has("version") or not rule.get("methods") is Dictionary: return "definition/"+model
		if rule.get("motion")=="rotate":
			if not rule.get("pivot") is Vector3 or not rule.pivot.is_finite() or not rule.get("axis") is Vector3 or not rule.axis.is_normalized(): return "joint/"+model
			if not rule.get("angle") is float or not positive(absf(rule.angle)) or absf(rule.angle)>TAU: return "angle/"+model
		elif rule.get("motion")=="slide":
			if not rule.get("travel") is Vector3 or not rule.travel.is_finite() or rule.travel.is_zero_approx(): return "rail/"+model
		else: return "motion/"+model
		if not rule.get("stroke_us") is int or rule.stroke_us<=0 or not rule.get("mount") is AABB or not rule.mount.has_volume(): return "mount/"+model
		if not rule.get("controls") is Dictionary or rule.controls.is_empty(): return "controls/"+model
		for face in rule.controls.values():
			if not face.get("label") is String or face.label.is_empty(): return "label/"+model
			if not face.get("box") is AABB or not face.box.has_volume() or not face.get("normal") is Vector3 or not face.normal.is_normalized(): return "face/"+model
			if not face.get("sides") is Array or face.sides.is_empty() or not face.sides.all(func(s):return s in [0,1]): return "sides/"+model
			if not face.get("capacity") is int or face.capacity<1 or face.get("group","")=="": return "station/"+model
		if not rule.get("return_us",-1) is int or rule.get("return_us",-1)<-1: return "return/"+model
		if rule.has("sensor"):
			if not rule.get("dwell_us",0) is int or rule.get("dwell_us",0)<0: return "dwell/"+model
			if not rule.sensor is AABB or not rule.sensor.has_volume() or not rule.has("power") or rule.get("return_us",-1)<0: return "sensor/"+model
		if rule.has("power"):
			var power = rule.power
			if not equipment.has(power.get("model")) or not equipment[power.model].get("functions",{}).has(power.get("function")) or not power.get("per_second") is int or not positive(power.get("per_second")) or power.get("loss") not in ["stop","close","open"]: return "supply/"+model
		for method in rule.methods:
			var m = rule.methods[method]
			if not m.get("steps") is Array or m.steps.is_empty() or not m.has("risk") or not m.get("people") is int or m.people<1: return "method/"+method
			for key in ["tool","material","cost","quantity","pay"]:
				if m.has(key): return "inputs_require_stage/"+method
			for step in m.steps:
				var crew = step.get("people",m.people)
				var roles = step.get("roles",m.get("roles",{}))
				if not crew is int or crew<1 or not roles is Dictionary: return "crew/"+method
				var count := 0
				for n in roles.values():
					if not n is int or n<1: return "role/"+method
					count += n
				if count>crew or step.has("force") and not positive(step.force): return "role_or_force/"+method
				if step.get("unit","item")!="item" or step.get("cost_unit","charge")!="charge": return "unit/"+method
				if step.get("op") not in ["inspect","unlock","lock","open","close","hold","press","release"]: return "operation/"+method
				if not rule.controls.has(step.get("face")) or not positive(step.get("reach")) or not step.get("duration") is int or step.duration<=0: return "contact/"+method
				if step.op in ["open","close"] and step.duration<rule.stroke_us: return "stroke/"+method
				if step.op=="press" and (not rule.has("power") or not step.has("target")): return "press/"+method
				if step.has("target") and (not step.target is float or not is_finite(step.target) or step.target<0 or step.target>1): return "endpoint/"+method
				if not step.get("resources") is Array or step.resources.is_empty(): return "function/"+method
				for function in step.resources:
					if not medical.bodies.values().any(func(b):return b.functions.has(function)) or medical.bodies.values().any(func(b):return b.functions.has(function) and not b.get("exclusive",{}).has(function)): return "body/"+method+"/"+str(function)
				for kind in ["tool","material"]:
					if step.has(kind) and (not equipment.has(step[kind]) or not positive(step.get("quantity",1)) or (step.get("cost",0)!=0 and not positive(step.cost))): return "input/"+method
				if step.has("quantity") and (not step.quantity is int or step.quantity<1 or not (step.has("tool") or step.has("material"))): return "quantity/"+method
				if step.has("tool") and not equipment[step.tool].get("functions",{}).has(step.get("function")): return "tool_function/"+method
				if not step.get("cost",0) is int or step.get("cost",0)<0: return "cost/"+method
				if step.get("cost",0)>0 and (not step.has("tool") or step.get("pay") not in ["begin","end","elapsed"]): return "charge/"+method
	return ""

static func permits(rule: Dictionary, side: int, locked: bool, methods: Array, flipped: bool, bounds: AABB) -> bool:
	var reverse: bool = (side==0)!=flipped
	if rule.has("sensor") and not locked:
		var sensor: AABB = rule.sensor
		var across: bool = sensor.end.x>bounds.position.x and sensor.position.x<bounds.end.x and sensor.end.y>bounds.position.y and sensor.position.y<bounds.end.y
		if across and (sensor.position.z<bounds.position.z if reverse else sensor.end.z>bounds.end.z): return true
	for name in methods:
		var free := not locked
		for step in rule.methods.get(name,{}).get("steps",[]):
			var face: Dictionary = rule.controls[step.face]
			if not step.get("routine",rule.methods[name].get("routine",false)) or side not in face.sides: break
			if face.normal.z*(-1.0 if reverse else 1.0)<0: break
			if step.op=="unlock": free = true
			if step.op=="lock": free = false
			if step.op in ["open","press"] and free and step.get("target",1.0)==1.0: return true
	return false
