extends RefCounted
## Pure interval arithmetic. Distances in m, angles in rad, time in simulated µs.
const Data = preload("../world/contract.gd")
const VERSION = 1

static func span(value) -> Array:
	if value is float or value is int:
		value = [value, value]
	if value is Array and value.size() == 2:
		for x in value:
			if not (x is int or x is float) or not is_finite(x) or x < 0:
				return []
		if value[0] <= value[1]:
			return value
	return []

static func configure(content: Dictionary) -> String:
	if not Data.plain(content) or content.get("version", VERSION) != VERSION or not content.get("methods", {}) is Dictionary:
		return "invalid_rules"
	for key in content.get("methods", {}):
		var profile = content.methods[key]
		if not key is String or key.is_empty() or not profile is Dictionary or not profile.get("revision") is int:
			return "invalid_method"
		for name in ["kinds", "poses", "formations", "sections"]:
			if not profile.get(name) is Array or profile[name].is_empty():
				return key + "/" + name
		for offset in profile.sections:
			if not offset is Vector3 or not (profile.get("distance") is float or profile.get("distance") is int) or not (profile.get("radius") is float or profile.get("radius") is int) or profile.distance + offset.length() > profile.radius:
				return key + "/sections"
		for name in ["width", "height", "radius", "distance", "step"]:
			if not (profile.get(name) is float or profile.get(name) is int) or profile[name] <= 0:
				return key + "/" + name
		if not profile.get("min_people") is int or profile.min_people < 0 or not profile.get("supported") is bool:
			return key + "/support"
		for name in ["margin", "turn", "slope", "rise", "reach"]:
			if span(profile.get(name)).is_empty() or profile[name] is Array:
				return key + "/" + name
		if profile.distance > profile.radius or profile.reach > profile.distance:
			return key + "/range"
		if profile.has("max_spacing") and (span(profile.max_spacing).is_empty() or profile.max_spacing is Array):
			return key + "/max_spacing"
		if profile.has("action_time") and span(profile.action_time).is_empty():
			return key + "/action_time"
		if profile.has("speed") and (span(profile.speed).is_empty() or span(profile.speed)[0] <= 0):
			return key + "/speed"
	return ""

# A missing measurement and a proven conflict are separate evidence.
static func compare(report: Dictionary, name: String, offered, required) -> void:
	var a := span(offered)
	var b := span(required)
	if a.is_empty() or b.is_empty():
		report.unknown.append(name)
	elif a[1] < b[0]:
		report.blocked.append(name)
	elif a[0] < b[1]:
		report.unknown.append(name)

static func need(report: Dictionary, name: String, value) -> void:
	if value == false:
		report.blocked.append(name)
	elif value != true:
		report.unknown.append(name)

static func evaluate(profile: Dictionary, party: Dictionary, lane: Dictionary) -> Dictionary:
	var out := {"unknown": [], "blocked": [], "requires": lane.get("requires", []).duplicate(true)}
	for field in ["kind", "pose", "formation"]:
		var key: String = {"kind":"kinds", "pose":"poses", "formation":"formations"}[field]
		need(out, field, profile[key].has(party[field]) if party.has(field) else null)
	compare(out, "team", party.get("people"), profile.min_people)
	for field in ["width", "height"]:
		compare(out, field, lane.get(field), profile[field])
	if profile.supported:
		need(out, "support", lane.get("support"))
		if not lane.get("structural",false):
			compare(out, "bearing", lane.get("bearing"), party.get("mass"))
		compare(out, "slope", profile.slope, lane.get("slope"))
		compare(out, "rise", profile.rise, lane.get("rise"))
	if party.get("turning", false):
		compare(out, "turn", lane.get("turn"), profile.turn)
	if lane.has("directions"):
		need(out, "direction", lane.directions.has(party.direction) if party.has("direction") else null)
	if lane.has("open"):
		need(out, "opening", lane.open)
	if lane.has("methods"):
		need(out, "method", lane.methods.has(party.method))
	if lane.has("capacity"):
		compare(out, "capacity", lane.capacity, party.get("units", 1))
	for restriction in party.get("blocks", []):
		if restriction in ["move", party.method, party.get("pose")]:
			out.blocked.append("mobility")
	return out

static func add(a, b) -> Array:
	var x := span(a)
	var y := span(b)
	if x.is_empty() or y.is_empty():
		return []
	return [x[0] + y[0], x[1] + y[1]]

static func duration(profile: Dictionary, party: Dictionary, edge: Dictionary, prerequisites: Array) -> Array:
	var distance := span(edge.get("distance"))
	var speeds: Array = party.get("speeds", [party.get("speed", profile.get("speed"))])
	if distance.is_empty() or speeds.is_empty() or (not prerequisites.is_empty() and not edge.has("action_time")):
		return []
	var time := [0, 0]
	for speed in speeds:
		var rate := span(speed)
		if rate.is_empty() or rate[0] <= 0:
			return []
		time[0] = maxi(time[0], floori(1000000.0 * distance[0] / rate[1]))
		time[1] = maxi(time[1], ceili(1000000.0 * distance[1] / rate[0]))
	if party.get("turning", false):
		time = add(time, edge.get("turn_time", profile.get("turn_time")))
	return add(add(time, edge.get("action_time", 0)), edge.get("wait", 0))

# Walking pays once for the selected edge. The probe radius only bounds
# how much of that trajectory may be examined in one spatial query.
static func walking(profile: Dictionary, formation: String, metres: float) -> Dictionary:
	if profile.is_empty() or formation not in profile.formations or "person" not in profile.kinds: return {}
	if profile.min_people>1 or not is_finite(metres) or metres<0: return {}
	var time := duration(profile,{},{"distance":metres,"action_time":profile.get("action_time",0)},[])
	if time.is_empty() or not is_finite(time.back()) or time.back()>=9223372036854775807: return {}
	var total := ceili(time.back())
	if total<=0: return {}
	var span_us := total if metres<=profile.radius else maxi(1,floori(total*(profile.radius/metres)))
	return {"duration":total,"span":span_us,"revision":profile.revision,
		"radius":profile.radius}

# Crossing into another room changes the choice unless the actor already
# delegated this precise variation. This never grants a resource or a route.
static func adjustment(scope: Dictionary, variant: Dictionary) -> String:
	for field in ["goal", "method", "party", "constraints", "entry", "exit"]:
		if not scope.has(field) or variant.get(field) != scope[field]:
			return "decision_required"
	if not variant.get("located", false):
		return "location_required"
	var extra: Array = variant.get("rooms", [])
	for room in extra:
		if room in scope.get("rooms", []):
			continue
		var grant: Dictionary = scope.get("advance", {})
		if not grant.get("by_agent", false) or not room in grant.get("rooms", []) or not room in scope.get("known", []):
			return "decision_required"
		if not scope.entry in scope.known or not scope.exit in scope.known:
			return "decision_required"
		for field in ["delay", "risk"]:
			var limit := span(grant.get(field))
			var actual := span(variant.get(field))
			if limit.is_empty() or actual.is_empty() or actual[1] > limit[0]:
				return "decision_required"
	return "allowed"

static func can_use(person: Dictionary, resources: Array) -> bool:
	for field in ["body_limits","stress_limits"]:
		for limit in person.get(field,{}).values():
			for blocked in limit.get("blocks",[]):
				if blocked in resources:
					return false
	return true
