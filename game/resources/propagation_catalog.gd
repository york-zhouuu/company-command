extends RefCounted
## G6. E1 chooses a revision. Resolve all references before granting any view.
const Data = preload("../world/contract.gd")
const TARGETS = {"building":"H2","fixture":"H2","component":"H3","vehicle":"H3",
	"person":"H4","device":"E5","ground":"stop","terrain":"stop","resource":"stop"}
const VIEWS = {
	"E2":["field","intake"],
	"G3":["kind","interaction","deposit","radius","tolerance","sensor","targets"],
	"H2":["kind","unit","quantum","material","medium"],
	"H3":["kind","unit","quantum","medium","intake"],
	"H4":["kind","unit","quantum","medium"],
	"E5":["kind","unit","quantum","sensor","reaction","support","medium"],
	"H5":["radius","tolerance","speed","acceleration","segments","range","kind","unit",
		"quantum","support","sensor","targets","interaction","signals","encounter_signals","children","field","medium","material"]
}
var _revision := ""
var _rules := {}
var _bindings := {}

func freeze(choice: Variant, kit: Dictionary, equipment: Dictionary) -> String:
	var library = kit.get("propagation",{})
	if not library is Dictionary or not choice is Dictionary or not Data.plain(choice):
		return "invalid_propagation_choice"
	var binding := {}
	for model in equipment:
		var functions = equipment[model].get("functions")
		if not functions is Dictionary: return "invalid_equipment_functions"
		for op in functions:
			if not functions[op] is Dictionary: return "invalid_equipment_function"
			var output = functions[op].get("output")
			if output==null: continue
			if not output is Dictionary or not output.get("profile") is String or output.profile=="":
				return "missing_output_profile/"+model+"/"+op
			binding.get_or_add(model,{})[op] = output
	if choice.is_empty():
		return "" if binding.is_empty() else "missing_propagation_choice"
	if not choice.get("id") is String or choice.id.is_empty() or not choice.get("version") is int or choice.version<=0:
		return "invalid_propagation_revision"
	var pack = library.get(choice.id)
	if not pack is Dictionary or pack.get("version")!=choice.version or not pack.get("profiles") is Dictionary or not Data.plain(pack):
		return "missing_propagation_revision"
	var profiles: Dictionary = pack.profiles.duplicate(true)
	for id in profiles:
		if not id is String or id=="" or not profiles[id] is Dictionary: return "invalid_profile"
		var rule: Dictionary = profiles[id]
		var issue := _check(rule,profiles)
		if issue=="": issue = _resolve(rule,kit,equipment)
		if issue!="": return id+"/"+issue
	for id in profiles:
		var visited := {}
		var next: Dictionary = profiles[id]
		while next.get("children",[]).size()==1:
			var edge: Dictionary = next.children.front()
			if edge.fraction!=1.0 or edge.get("delay",0)>0: break
			if visited.has(edge.profile): return "instant_successor_cycle"
			visited[edge.profile] = true
			next = profiles[edge.profile]
	for model in binding:
		for fn in binding[model]:
			var out: Dictionary = binding[model][fn]
			var rule: Dictionary = profiles.get(out.profile,{})
			if rule.is_empty() or rule.kind!=out.get("kind") or rule.unit!=out.get("unit"):
				return "incompatible_emission/"+model+"/"+fn
			if not out.get("life") is int or out.life<=0 or not _positive(out.get("amount")) or not _multiple(out.amount,rule.quantum):
				return "invalid_emission_limit/"+model+"/"+fn
			if rule.has("reaction"):
				var mode: Dictionary = equipment[model].functions[fn]
				if not mode.get("automatic",false) or not mode.get("resources",[]).is_empty() or mode.get("duration",0)>rule.reaction.delay or mode.get("cost",0)!=rule.reaction.release:
					return "automatic_method/"+model+"/"+fn
			_bindings[JSON.stringify([model,fn])] = out.profile
	_revision = JSON.stringify([choice.id,choice.version])
	_rules = profiles
	return ""

static func _positive(n) -> bool:
	return (n is float or n is int) and is_finite(n) and n>0

static func _multiple(amount: float, quantum: float) -> bool:
	return preload("../world/measure.gd").units(amount,quantum)>0

func _check(rule: Dictionary, profiles: Dictionary) -> String:
	for key in ["speed","range","tolerance","quantum"]:
		if not _positive(rule.get(key)): return "invalid_"+key
	for key in ["kind","unit","material"]:
		if not rule.get(key) is String or rule[key].is_empty(): return "missing_"+key
	if not rule.get("radius") is float and not rule.get("radius") is int: return "missing_radius"
	if not is_finite(rule.radius) or rule.radius<0 or not rule.get("acceleration",Vector3.ZERO) is Vector3: return "invalid_motion"
	if not rule.get("segments",[]) is Array: return "invalid_segments"
	if rule.get("deposit","line") not in ["line","area"] or (rule.get("deposit")=="area" and rule.radius<=0):
		return "invalid_material_deposit"
	var prior := 0
	for segment in rule.get("segments",[]):
		if not segment is Dictionary or not segment.get("at") is int or segment.at<=prior or not segment.get("acceleration") is Vector3:
			return "invalid_motion_segment"
		prior = segment.at
	if not rule.get("targets") is Dictionary: return "missing_target_responses"
	for kind in TARGETS:
		if rule.targets.get(kind)!=TARGETS[kind]: return "invalid_response/"+kind
	for kind in rule.targets:
		if not TARGETS.has(kind): return "unknown_response/"+str(kind)
	for key in ["interaction","signals","encounter_signals","sensor","reaction","support","field","intake"]:
		if not rule.get(key,{}) is Dictionary: return "invalid_"+key
	for id in rule.get("interaction",{}):
		var fraction = rule.interaction[id]
		if not profiles.has(id) or not _positive(fraction) or fraction>1: return "invalid_interaction"
	if not rule.get("children",[]) is Array: return "invalid_children"
	var total := 0.0
	for child in rule.get("children",[]):
		if not child is Dictionary or not profiles.has(child.get("profile")) or not _positive(child.get("fraction")):
			return "unknown_successor"
		var target = profiles[child.profile]
		if child.has("rotate") and (not child.rotate is Basis or not preload("geometry_catalog.gd").rigid(child.rotate)): return "invalid_child_frame"
		if not child.get("delay",0) is int or child.get("delay",0)<0: return "invalid_delay"
		if not target is Dictionary or target.get("kind")!=rule.kind or target.get("unit")!=rule.unit or target.get("quantum")!=rule.quantum:
			return "incompatible_successor"
		total += child.fraction
	if total>1.0: return "excess_successor_amount"
	for stage in ["signals","encounter_signals"]:
		var issue := _signals(rule.get(stage,{}))
		if issue!="": return issue
	if rule.has("sensor"):
		var sensor: Dictionary = rule.sensor
		if not sensor.get("period") is int or sensor.period<=0 or not _positive(sensor.get("range")) or not _positive(sensor.get("precision")): return "invalid_sensor"
		if not _positive(sensor.get("velocity_precision",sensor.precision)) or not sensor.get("offset",Vector3.ZERO) is Vector3 or not sensor.get("kinds",[]) is Array: return "invalid_instrument"
		if sensor.get("cosine",-1.0)<-1.0 or sensor.get("cosine",-1.0)>1.0: return "invalid_cone"
		for field in ["latency","validity"]:
			if not sensor.get(field,0) is int or sensor.get(field,0)<0: return "invalid_sample_window"
		if sensor.get("validity",sensor.period)<=sensor.get("latency",0): return "expired_measurement"
	if rule.has("reaction") and not rule.has("sensor"): return "missing_detector"
	if rule.has("support"):
		if rule.support.get("loss") not in ["coast","stop","unguided"] or not rule.has("sensor"): return "missing_loss_policy"
		if rule.support.get("source") not in ["device","onboard"]: return "unknown_support"
		if rule.support.source=="onboard" and (not rule.sensor.get("budget") is int or rule.sensor.budget<=0): return "missing_observation_budget"
		if rule.support.source=="device" and not rule.has("reaction"): return "missing_device_support"
	return ""

static func _signals(signals: Dictionary) -> String:
	for sense in signals:
		var item = signals[sense]
		if sense not in ["sound","vibration","light"] or not item is Dictionary or not item.get("data") is Dictionary or not _positive(item.get("radius")): return "invalid_signal"
		if not _positive(item.data.get("intensity",item.data.get("force"))): return "missing_signal_intensity"
		if sense=="vibration" and (not item.data.get("medium") is String or item.data.medium.is_empty()): return "missing_signal_medium"
		for field in item.data:
			if field in ["intensity","force"]: continue
			if field not in {"sound":["timbre","rhythm"],"light":["colour","mark"],"vibration":["medium","rhythm"]}[sense] or not item.data[field] is String:
				return "nonphysical_signal_detail"
	return ""

# Physical contact is mechanical work. Field conversion has its own declared
# unit and intake. A missing material is not an implicit hard obstacle.
func _resolve(rule: Dictionary, kit: Dictionary, equipment: Dictionary) -> String:
	if rule.unit!="J": return "unknown_contact_unit"
	var materials: Dictionary = kit.get("sensory",{}).get("materials",{})
	if not materials.has(rule.material): return "unknown_carrier_material"
	if rule.has("medium") and not materials.has(rule.medium): return "unknown_medium"
	for vehicle in kit.get("vehicles",{}).values():
		for component in vehicle.get("parts",{}).values():
			if not component.get("response",{}).has(rule.kind): return "vehicle_response/"+rule.kind
	for device in equipment.values():
		if not device.get("parts",{}) is Dictionary: return "invalid_equipment_parts"
	if rule.has("field"):
		var field: Dictionary = rule.field
		if not _positive(field.get("radius")) or not _positive(field.get("intensity")) or not field.get("duration") is int or field.duration<=0:
			return "invalid_field"
		if not field.get("unit") is String or field.unit.is_empty() or not field.get("medium") is String or field.medium in ["","pressure"] or not materials.has(field.get("medium")): return "unknown_field"
		if field.has("heat") and (not _positive(field.heat) or not _positive(field.heat*field.intensity)):
			return "invalid_material_heating"
		if not _positive(field.get("extinction")): return "missing_field_extinction"
		var age := 0
		if not field.get("stages",[]) is Array: return "invalid_field_stages"
		for stage in field.get("stages",[]):
			if not stage is Dictionary or not stage.get("age") is int or stage.age<=age or stage.age>=field.duration:
				return "invalid_field_change"
			if not _positive(stage.get("radius")) or not _positive(stage.get("intensity")): return "invalid_field_front"
			if field.has("heat") and not _positive(field.heat*stage.intensity): return "invalid_stage_heating"
			age = stage.age
		if field.has("stock") and (not _positive(field.stock) or not _positive(field.get("quantum")) or not _multiple(field.stock,field.quantum)):
			return "invalid_field_stock"
		if field.has("quantum")!=field.has("stock"): return "incomplete_field_stock"
	if rule.has("reaction"):
		var window: Dictionary = rule.reaction
		if not window.get("delay") is int or window.delay<=0 or not _positive(window.get("range")): return "invalid_reaction"
		for stage in ["measure","release"]:
			if not window.get(stage) is int or window[stage]<0: return "invalid_reaction_cost"
	for medium in rule.get("intake",{}):
		var intake = rule.intake[medium]
		if not medium is String or medium in ["","pressure"] or not rule.has("field") or not materials.has(medium) or not intake is Dictionary: return "unknown_intake"
		if intake.get("unit")!=rule.field.unit or not _positive(intake.get("ratio")) or not _positive(intake.get("limit")): return "invalid_intake"
		if not intake.get("target_unit") is String or intake.target_unit.is_empty(): return "missing_intake_unit"
		for vehicle in kit.get("vehicles",{}).values():
			var storage = vehicle.get("reservoirs",{})
			if not storage is Dictionary: return "invalid_vehicle_storage"
			if not storage.has(medium): continue
			if not storage[medium] is Dictionary or storage[medium].get("unit")!=intake.target_unit: return "incompatible_cabin_unit"
	return ""

func coverage(plan: Dictionary, consumers: Array, occupied: Callable) -> String:
	if _rules.is_empty(): return ""
	for consumer in ["E2","H5","G3","E5","H2","H3","H4"]:
		if consumer not in consumers: return "missing_propagation_consumer/"+consumer
	for owner in plan.entities:
		for row in plan.entities[owner].values():
			var geometry: Dictionary = row.get("geometry",{})
			var kind: String = row.get("kind","")
			if kind=="device":
				var device: Dictionary = plan.equipment[row.model]
				if device.has("protection") and not _positive(device.protection.get("quantum")):
					return "missing_layer_quantum/"+row.model
				var parts: Array = device.get("parts",{}).values()
				var covered: bool = parts.any(func(p): return p.has("region")) or preload("equipment_catalog.gd").needs_coverage(device)
				var frames := [geometry]
				for method in device.get("methods",{}).values():
					for step in method.steps:
						if step.has("geometry"): frames.append(step.geometry)
				for frame in frames:
					if not frame is Dictionary: return "invalid_equipment_geometry"
					if not frame.is_empty() and occupied.call(frame,row.get("pose","")):
						covered = true
						break
				if covered:
					for part in parts:
						for profile in _rules.values():
							if not part.get("response",{}).has(profile.kind): return "equipment_response/"+profile.kind
			if geometry.is_empty(): continue
			if not geometry.get("physical",false) and not geometry.get("solid",false) and not geometry.has("shape") and not TARGETS.has(kind): continue
			if not TARGETS.has(kind): return "unknown_contact_domain/"+kind
			if TARGETS[kind]=="stop" and geometry.get("damageable",false): return "missing_damage_owner/"+kind
	return ""

func view(role: String) -> Dictionary:
	var selection := {}
	for id in _rules:
		if role=="E2" and not _rules[id].has("field"): continue
		var entry := {}
		for key in VIEWS[role]:
			if _rules[id].has(key): entry[key] = Data.copy(_rules[id][key])
		if role=="H5" and not entry.get("children",[]).is_empty():
			# Direction weights belong to the frozen content. They are
			# independent of what the individual child paths will meet.
			var sum := 0.0
			var directions := {}
			for index in entry.children.size():
				directions[str(index)] = entry.children[index].fraction
				sum += entry.children[index].fraction
			directions.direct = 1.0-sum
			entry.distribution = directions
		selection[id] = entry
	var result := {"revision":_revision,"profiles":selection}
	if role=="E5": result.outputs = _bindings.duplicate()
	return result
