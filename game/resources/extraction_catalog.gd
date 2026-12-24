extends RefCounted
## G6. Columns are immediate return, confirmed loss, missing-return, missing-loss.
const WEIGHTS := {
	1: {
		"stranded":[1000,7500,300,1200],
		"carried":[7000,2000,700,300],
		"limited":[6000,2500,900,600],
		"mobile":[8000,1000,800,200]
	}
}

static func freeze(mission: Dictionary, rules: Dictionary, people: Dictionary, duties: Array, independent: bool) -> Dictionary:
	var policy = rules.get("extraction")
	if not policy is Dictionary or policy.get("version")!=1:
		return {"error":"missing_extraction_definition"}
	if rules.has("carryover") or rules.has("withdraw_present") or rules.has("exits"):
		return {"error":"obsolete_extraction_rule"}
	var side = policy.get("side")
	var seat = mission.get("player_post","")
	if not side is String or side=="" or (seat!="" and people.get("positions",{}).get(seat,{}).get("side")!=side):
		return {"error":"extraction_side"}
	var zones = policy.get("zones")
	if not _valid_zones(zones): return {"error":"invalid_extraction_zone"}
	var others = policy.get("other_zones",{})
	if not others is Dictionary or others.has(side): return {"error":"conflicting_extraction_side"}
	for other in others:
		if not other is String or other=="" or not _valid_zones(others[other]):
			return {"error":"invalid_other_extraction_zone"}
	var controls = policy.get("control",[])
	var campaign = mission.get("campaign",{})
	if not controls is Array or not campaign is Dictionary or not campaign.get("final",false) is bool:
		return {"error":"invalid_extraction_terms"}
	if not independent and not campaign.has("final"): return {"error":"missing_campaign_final"}
	var tasks := {}
	for duty in duties:
		if not duty is Dictionary or not duty.get("id") is String or tasks.has(duty.id):
			return {"error":"invalid_task_identity"}
		tasks[duty.id] = duty
	var goals = rules.get("objectives",[])
	if not goals is Array or (goals.is_empty() and policy.get("free")!=true):
		return {"error":"missing_end_condition"}
	var ids := {}
	var required := []
	for goal in goals:
		if not goal is Dictionary or not goal.get("id") is String or goal.id=="" or ids.has(goal.id):
			return {"error":"invalid_objective_identity"}
		ids[goal.id] = true
		if not goal.get("until") is int or goal.until<=0: return {"error":"invalid_objective_deadline"}
		if goal.has("items") and (goal.has("task") or goal.has("fact") or goal.get("aggregate") not in ["all","any"] or not goal.items is Array or goal.items.is_empty()): return {"error":"ambiguous_goal_binding"}
		if not goal.has("items") and goal.has("aggregate"): return {"error":"missing_goal_items"}
		var bindings: Array = goal.get("items",[])
		if goal.has("task"): bindings = [{"task":goal.task,"version":goal.get("version",1)}]
		var attached := {}
		for binding in bindings:
			if not binding is Dictionary or not binding.get("task") is String or attached.has(binding.task): return {"error":"invalid_goal_item"}
			var duty: Dictionary = tasks.get(binding.task,{})
			if binding.get("version")!=duty.get("version",1) or (goal.has("items") and binding.get("post")!=duty.get("post")): return {"error":"wrong_goal_item"}
			attached[binding.task] = true
			if duty.is_empty() or not duty.get("since",0) is int or goal.until<duty.get("since",0):
				return {"error":"unavailable_task_evidence"}
			if duty.get("secret",false) and (goal.get("publish")!="never" or goal.get("required",true) or goal.id in controls):
				return {"error":"undisclosable_task"}
		if not goal.get("required",true) is bool or not goal.get("announce",0) is int or goal.get("announce",0)<0:
			return {"error":"invalid_disclosure"}
		if goal.has("withdraw") and (not goal.withdraw is int or goal.withdraw<=goal.get("announce",0)):
			return {"error":"invalid_disclosure"}
		if goal.get("required",true): required.append(goal.id)
		if goal.id in required or goal.id in controls:
			if goal.get("publish","always") not in ["always","deadline"] or goal.has("withdraw"):
				return {"error":"undisclosable_end_condition"}
	if required.is_empty() and policy.get("free")!=true: return {"error":"missing_end_condition"}
	var seen := {}
	for key in controls:
		if not key is String or not ids.has(key) or seen.has(key): return {"error":"invalid_control_goal"}
		seen[key] = true
	return {"version":policy.version,"side":side,"zones":zones.duplicate(),"other_zones":others.duplicate(true),"required":required,
		"control":controls.duplicate(),"final":independent or campaign.get("final",false),
		"weights":WEIGHTS[policy.version].duplicate(true)}

static func _valid_zones(zones) -> bool:
	if not zones is Dictionary or zones.is_empty(): return false
	for name in zones:
		var box = zones[name]
		if not name is String or name.strip_edges()=="" or not box is AABB: return false
		if not box.has_volume() or not box.position.is_finite() or not box.size.is_finite() or not box.end.is_finite(): return false
	return true

# A connection may name this endpoint. Only the departure issue defines it.
static func anchor(side: String, name: String) -> String:
	return JSON.stringify(["departure",side,name])

static func reserved(id) -> bool:
	return id is String and id.begins_with('["departure",')
