extends RefCounted
## A proposal carries public terms only. Routes, limits and references stay
## with the individual signature. Nothing in an invitation confers authority.
const FIELDS = ["actor","team","roles","operator","operators","revision","objective","duty","duty_version",
	"model","method","version","sequence","until","tools","materials","sides","limits","then","handover","next_roles","subject","label"]
static func common(plan: Dictionary) -> Dictionary:
	var result := {}
	for key in FIELDS:
		if plan.has(key): result[key] = plan[key]
	return result

static func text(id: String, plan: Dictionary, recipient: String) -> String:
	if recipient not in plan.team+plan.get("handover",[]) or recipient==plan.actor: return ""
	var target: String = plan.get("objective",plan.subject)
	var assignment: String = plan.get("roles",{}).get(recipient,"接替" if recipient not in plan.team else "协助")
	var sentence: String = "%s 请 %s 担任%s，共同完成%s，按%s办理，截止模拟时刻 %s，工作 %s 第 %s 版，约定 %s" % [
		plan.actor,recipient,assignment,target,"、".join(plan.get("sequence",[plan.method])),plan.until,id,plan.revision,
		JSON.stringify(common(plan),"",true,true)]
	# Every delivered form is one original body unit, including quoted names.
	sentence = sentence.replace("%","%25")
	for mark in preload("../resources/communication_catalog.gd").new().sentence_marks:
		sentence = sentence.replace(mark,"%" + ("%02X" % mark.unicode_at(0)))
	return sentence

static func signed_source(ref: Dictionary, grant: Dictionary, role: String, use: String, now: int, read: Callable) -> Dictionary:
	if ref not in grant.known or ref.get("actor")!=grant.actor or ref.get("term")!=grant.term or ref.get("role")!=role: return {}
	if ref.get("kind")!="interaction" or ref.get("version")!=1 or ref.get("use","target")!=use or ref.get("until",0)<=now: return {}
	var result: Dictionary = read.call(ref,now,{})
	if not result.is_empty(): result.until = mini(grant.until,mini(result.until,ref.until))
	return result

static func select(plan: Dictionary, permission: Dictionary, grant: Dictionary, role: String, now: int, read: Callable, route: Callable) -> Dictionary:
	if plan!=common(plan) or plan.get("actor") not in plan.team or plan.get("revision",0)<1: return {}
	if not plan.get("subject") is String or plan.subject.is_empty() or plan.get("label","")=="": return {}
	if not plan.get("sides") is Array or plan.sides.is_empty() or not plan.sides.all(func(s):return s in [0,1]): return {}
	var target: Dictionary = permission.get("basis",{})
	var impression := signed_source(target,grant,role,"target",now,read)
	if impression.is_empty() or impression.get("ambiguous",false) or target.get("label")!=plan.label: return {}
	if target.get("subject")!=plan.subject or target.get("model")!=plan.model: return {}
	for name in plan.get("sequence",[plan.method]):
		if name not in target.get("methods",[]): return {}
	var area = permission.get("search")
	if area!=null:
		if not area is AABB or not area.has_volume() or not area.is_finite(): return {}
		# The signed volume is a search around the observer on arrival.
		# A prior relative observation in a different frame cannot locate it.
		if not impression.location.has("relative") and not permission.has("approach"): return {}
	elif impression.get("label")!=plan.label or not impression.location.has("relative"): return {}
	var approach: Dictionary = permission.get("approach",{}).duplicate(true)
	if not approach.is_empty():
		if plan.team!=[grant.actor] or approach.get("route") not in grant.known: return {}
		if not approach.keys().all(func(k):return k in ["route","method","formation"]): return {}
		var path: Dictionary = route.call(approach.route,now,{})
		if path.get("usable",0)<=0 or path.method!=approach.get("method") or path.formation!=approach.get("formation"): return {}
		if approach.route.get("actor")!=grant.actor or approach.route.get("term")!=grant.term or approach.route.get("role")!=role: return {}
		approach.path = path
	if not plan.get("limits",{}) is Dictionary or not plan.get("limits",{}).values().all(func(v):return (v is int or v is float) and is_finite(v) and v>=0): return {}
	if grant.actor!=plan.actor and not permission.get("reply",false): return {}
	if not permission.has("limits") or not permission.limits.get("us") is int or permission.limits.us<=0 or permission.limits.has("time"): return {}
	return {"basis":target.duplicate(true),"view":impression,"approach":approach.duplicate(true),
		"search":area,"sides":plan.sides.duplicate(),"limits":plan.get("limits",{}).duplicate(true)}

# A composition is finite and ordered. Each phase keeps its original method
# scope, quantities, minimum crew and qualification rather than a list of verbs.
static func terms(lookup: Callable, family: String, plan: Dictionary, index := 0) -> Dictionary:
	var root: Dictionary = lookup.call(family,plan.get("model",""),plan.get("method",""))
	if family!="interaction" or root.is_empty(): return root
	var sequence = plan.get("sequence",[plan.method])
	if not sequence is Array or sequence.is_empty() or sequence.front()!=plan.method: return {}
	var steps := []
	var owners := []
	for name in sequence:
		if not name is String: return {}
		var part: Dictionary = lookup.call(family,plan.model,name)
		if part.get("version")!=root.version: return {}
		for phase in part.steps:
			for item in phase.inputs:
				if plan.get(item.kind+"s",{}).get(item.name,"")=="": return {}
			steps.append(phase)
			owners.append(part)
	if index<0 or index>=steps.size(): return {}
	var result: Dictionary = owners[index].duplicate()
	result.steps = steps
	result.merge(_crew(result,steps[index]),true)
	return result

static func _crew(method: Dictionary, phase: Dictionary) -> Dictionary:
	return {"people":phase.get("people",method.people),"roles":phase.get("roles",method.roles)}

static func estimates(known: Dictionary, method: Dictionary) -> Dictionary:
	if known.is_empty() or method.is_empty(): return {"status":"unavailable"}
	var result := {"status":"unlocated","until":known.until,"at":known.at,"unknown":["access","condition","availability"]}
	if not known.location.get("relative") is Vector3 or not known.has("label"): return result
	var distance: float = known.location.relative.length()
	var error: float = known.location.error
	var duration := 0
	var conditions := []
	var people := 0
	var roles := {}
	for phase in method.steps:
		duration += phase.duration
		var need := _crew(method,phase)
		people = maxi(people,need.people)
		for role in need.roles: roles[role] = maxi(roles.get(role,0),need.roles[role])
		need.merge({"reach":phase.reach,"inputs":phase.inputs,"skills":phase.skills,"functions":method.resources+phase.resources})
		conditions.append(need)
	# A single plan gives each person one role across all its steps.
	var assigned := 0
	for count in roles.values(): assigned += count
	result.merge({"distance":[maxf(0,distance-error),distance+error],"people":maxi(people,assigned),"risk":method.risk,
		"method_us":[duration,duration],"completion_us":[duration,null],"requirements":conditions,"uncertain":known.uncertain})
	result.status = "conditional"
	return result

# One unit convention for D1's hold, D2's claim and E5's actual withdrawal.
static func remaining(step: Dictionary,item: Dictionary,completed: int) -> int:
	if item.kind=="material": return item.quantity
	match step.get("pay","end"):
		"begin": return 0 if completed>0 else item.cost
		"elapsed": return item.cost-floori(float(completed)*item.cost/step.duration)
	return item.cost

static func demand(plan: Dictionary,step: Dictionary,index: int,completed: int) -> Dictionary:
	var actor: String = plan.get("operators",{}).get(index,plan.get("operator",plan.team.front()))
	var needs := {}
	for person in plan.team: needs[person] = {"us":step.duration-completed}
	for item in step.inputs:
		var amount := remaining(step,item,completed)
		if amount>0: needs[actor][item.kind+"/"+item.name] = amount
	return needs
