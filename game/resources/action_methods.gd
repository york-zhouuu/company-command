extends RefCounted
## Content-owned bounds. Never consult deployment, inventory or an actor’s private history.
var _terms := {}
var _interaction := {}

func interaction_rules() -> Dictionary:
	return _interaction.duplicate(true)

func freeze(modules: Dictionary, equipment: Dictionary, medical) -> String:
	var walks = modules.get("E3",{}).get("walking",{})
	if not walks is Dictionary: return "invalid_walk_catalog"
	if not walks.is_empty():
		var traversal: Dictionary = modules.get("E4",{})
		var rules = preload("../traversal/rules.gd")
		var issue: String = rules.configure(traversal)
		if issue!="": return "walk/"+issue
		for method in walks:
			var walk = walks[method]
			var profile: Dictionary = traversal.get("methods",{}).get(method,{})
			if not walk is Dictionary or profile.is_empty() or walk.get("people",1)!=1: return "invalid_walk_method/"+str(method)
			if not walk.get("steps",[{}]) is Array or walk.get("steps",[{}]).size()!=1: return "invalid_walk_steps/"+method
			if not walk.get("steps",[{}]).front() is Dictionary: return "invalid_walk_step/"+method
			if not profile.formations.all(func(id): return id is String and id!=""): return "invalid_walk_formation/"+method
			if rules.walking(profile,profile.formations.front(),profile.distance).is_empty(): return "invalid_walk_rate/"+method
	_interaction = modules.get("G6",{}).get("interactions",{}).duplicate(true)
	var invalid = preload("interaction_rules.gd").validate(_interaction,equipment,medical)
	if invalid!="": return "interaction/"+invalid
	var sources := {"interaction":_interaction,"motion":{"":{"methods":modules.get("E3",{}).get("methods",{}),"version":modules.get("E3",{}).get("version",1)}},
		"walk":{"":{"methods":modules.get("E3",{}).get("walking",{}),"version":modules.get("E3",{}).get("version",1)}},
		"rescue":{"":{"methods":medical.methods,"version":medical.version}},"equipment":equipment,
		"vehicle":modules.get("G6",{}).get("vehicles",{})}
	for family in sources:
		for model in sources[family]:
			var entry: Dictionary = sources[family][model]
			for name in entry.get("methods",{}):
				var m: Dictionary = entry.methods[name]
				if not valid_sharing(m): return "method_sharing/"+name
				var phases := []
				for step in m.get("steps",[{}]):
					if not valid_sharing(step): return "step_sharing/"+name
					var authored = step.get("skills",m.get("skills",{}))
					var primary = step.get("skill",m.get("skill",""))
					if not authored is Dictionary or not primary is String:
						return "role_skills/"+name
					for required in authored.values():
						if not required is Array or not required.all(func(skill): return skill is String and not skill.is_empty()):
							return "role_skills/"+name
					var skills: Dictionary = authored.duplicate(true)
					if primary!="":
						var list: Array = skills.get_or_add("operator",[])
						if primary not in list: list.append(primary)
					phases.append({"op":step.get("op",step.get("effect",family)),"skills":skills,
						"resources":step.get("resources",[]),"duration":step.get("duration",0),
						"units":step.get("units",m.get("units",{})),"support":step.get("support",{}),
						"formation":step.get("formation",m.get("formation",{}))})
					var phase: Dictionary = phases.back()
					for field in ["tool","material","tools","materials","cost","amount","quantity","poses","pose","direction","carry","support","positions","formation","sharing","units","release","time","load","station","resumable","face","target","reach","pay","operator","people","roles","force","function","alternatives","commitment","interrupt","routine","reservable"]:
						if step.has(field) or m.has(field): phase[field] = step.get(field,m.get(field))
					phase.duration_unit = "us"
					phase.inputs = inputs(step)
				if family=="walk":
					if phases.front().op!="walk" or not phases.front().inputs.is_empty(): return "invalid_walk_step/"+name
					for resources in [m.get("resources",[]),phases.front().resources]:
						if not resources is Array or not resources.all(func(k): return k is String and k!=""): return "invalid_walk_resources/"+name
				var risk = m.get("risk",0)
				if family in ["motion","walk"] and m.has("risk"):
					var span := preload("../traversal/rules.gd").span(risk)
					if span.is_empty(): return "method_risk/"+name
					risk = span.back()
				if not (risk is float or risk is int) or risk<0 or not is_finite(risk): return "method_risk/"+name
				for cue in m.get("signals",{}).values():
					if not cue is Dictionary or not cue.get("duration") is int or not cue.get("ttl") is int: return "method_signal/"+name
					if not valid_sharing(cue): return "signal_sharing/"+name
					if cue.get("meaning","symbol") not in ["symbol","assessment","direction"] or cue.get("resources",[]).is_empty(): return "method_signal/"+name
					if cue.get("meaning")=="assessment" and (not (cue.get("risk") is float or cue.get("risk") is int) or cue.risk<0 or not is_finite(cue.risk)): return "signal_risk/"+name
					if cue.get("meaning")=="direction" and (cue.get("sense") not in ["light","body"] or cue.get("range",0)<=0): return "signal_direction/"+name
					if cue.get("duration",0)<=0 or cue.get("ttl",0)<=0 or cue.get("sense") not in ["light","sound","body","vibration"] or cue.get("radius",0)<=0 or not cue.get("resources") is Array: return "method_signal/"+name
				var version = entry.get("version",1)
				if not ((version is int and version>0) or (version is String and version!="")): return "invalid_method_version/"+name
				_terms[[family,model,name]] = {"version":version,"scope":{"family":family,"model":model,"method":name,"version":version},"people":m.get("people",1),
					"roles":m.get("roles",{}),"risk":risk,"steps":phases,"signals":m.get("signals",{}),
					"resources":m.get("resources",[]),"sharing":m.get("sharing",{}),"positions":m.get("positions",{})}.duplicate(true)
	return ""

func lookup(family: String, model: String, name: String) -> Dictionary:
	return _terms.get([family,model,name],{}).duplicate(true)

func qualification_requirements(accept: Callable) -> String:
	for method in _terms.values():
		for phase in method.steps:
			for required in phase.skills.values():
				for skill in required:
					if not accept.call(skill,method.scope):
						return "unmapped_qualification/"+method.scope.method+"/"+skill
	return ""

static func inputs(step: Dictionary) -> Array:
	var items := []
	for kind in ["tool","material"]:
		if not step.has(kind): continue
		items.append({"kind":kind,"name":step[kind],"quantity":step.get("quantity",1),"unit":step.get("unit","item"),
			"cost":step.get("cost",0),"cost_unit":step.get("cost_unit","charge")})
	return items

static func stages(rule: Dictionary) -> Array:
	var phases := []
	for step in rule.steps:
		phases.append({"duration":step.duration+step.get("hold",0),"unit":"us","inputs":inputs(step),
			"people":step.get("people",rule.get("people",1)),"roles":step.get("roles",rule.get("roles",{})).duplicate(true),
			"resources":step.get("resources",rule.get("resources",[])).duplicate(true)})
	return phases

# The actor performing a vehicle step is a declared assignment, never
# the first element of a multi-person signature list.
static func vehicle_operator(plan: Dictionary, index: int) -> String:
	var assigned: String = plan.get("operators",{}).get(index,plan.get("operator",""))
	if assigned=="" and plan.team.size()==1: return plan.team.front()
	return assigned

static func valid_sharing(rule: Dictionary) -> bool:
	var sharing = rule.get("sharing",{})
	if not sharing is Dictionary: return false
	for name in sharing:
		var spec = sharing[name]
		if not name is String or name.is_empty() or not spec is Dictionary: return false
		if spec.is_empty(): continue
		if not spec.get("group") is String or spec.group.is_empty(): return false
		if not spec.get("size") is int or not spec.get("capacity") is int or spec.size<=0 or spec.capacity<spec.size: return false
	return true

# The resource identity never includes the compatibility group. An empty
# step override explicitly restores exclusive use for that operation.
static func demands(keys: Array, rule: Dictionary, step := {}, exclusive := []) -> Array:
	var shared: Dictionary = rule.get("sharing",{}).duplicate()
	shared.merge(step.get("sharing",{}),true)
	var result := []
	for source in keys:
		var key: Array = source.key if source is Dictionary else source
		var name: String = key[0] if key[0] in ["place","device","vehicle","reservation"] else key[1]
		var spec: Dictionary = shared.get(name,{})
		if spec.is_empty() or key in exclusive or name in ["move","support","aid","vehicle","reservation"]:
			result.append(source)
		else:
			var entry := {"key":key,"group":spec.group,"size":spec.size,"capacity":spec.capacity}
			if source is Dictionary: entry.merge(source)
			result.append(entry)
	return result
