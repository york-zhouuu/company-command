extends RefCounted
## G6 freezes content, not current battlefield knowledge. All times in simulation µs.
var rules := {}
var posts := {}
var stations := []
var map := {}
var seat := ""
var missions := []
var objectives := []
var side := ""

func freeze(modules: Dictionary, opening: Dictionary) -> String:
	var people: Dictionary = modules.get("C2",{})
	var profile: Dictionary = modules.get("G6",{}).get("visibility",{})
	seat = opening.seat
	if profile.get("version",1)!=1:
		return "G6/visibility_version"
	rules = {"version":1,"step":1.0,"bearing":45.0,"refresh":250000,"observation":1000000,
		"retain":60000000,"sound":800000,"page":64,"delay":0,"local_range":0.0,
		"inherit_orders":true,"surface":true,"fields":["label","rank","specialty"],
		"secret_types":[],"terminators":"。！？!?\n","stale":5000000}
	rules.merge(profile.duplicate(true),true)
	for k in ["refresh","observation","retain","sound","stale","page"]:
		if not rules[k] is int or rules[k]<=0:
			return "G6/invalid_visibility_"+k
	if not rules.delay is int or rules.delay<0 or rules.step<=0 or rules.bearing<=0 or rules.local_range<0 or rules.terminators.is_empty() or not rules.fields is Array or not rules.secret_types is Array:
		return "G6/invalid_disclosure"
	for key in rules.fields:
		if key not in ["label","rank","specialty","unit","callsign","service","qualification"]:
			return "G6/private_directory_field"
	map = opening.map
	posts = people.get("positions",{}).duplicate(true)
	stations = opening.stations
	missions = opening.missions
	objectives = opening.objectives
	for post in posts:
		var record = posts[post]
		if not record is Dictionary or record.get("role") not in ["company","platoon","squad","direct"] or not record.get("side") is String or not record.get("members",[]) is Array:
			return "C2/invalid_position"
		var seen := {}
		var node = post
		while node!="":
			if seen.has(node) or not posts.has(node) or posts[node].side!=record.side:
				return "C2/invalid_supervision"
			seen[node] = true
			node = posts[node].get("parent","")
	for mission in missions:
		if not mission is Dictionary or not mission.get("id") is String:
			return "D5/invalid_initial_identity"
		if not mission.get("post") is String or not posts.has(mission.post):
			return "D5/invalid_initial_post"
		if not mission.get("until") is int or not mission.get("since",0) is int or mission.until<=mission.get("since",0):
			return "D5/invalid_initial_period"
		if mission.get("receipt","held") not in ["pending","held"]: return "D5/initial_receipt"
		if not mission.has("channel"):
			var channels: Array = posts[mission.post].get("authority",{}).get("channels",[])
			if channels.size()==1: mission.channel = channels[0]
		if not mission.get("channel") is String or mission.channel=="": return "D5/initial_handover_channel"
		if not mission.get("condition",{}) is Dictionary:
			return "D3/invalid_initial_condition"
	if seat!="":
		if seat not in people.get("command_posts",[]) or posts.get(seat,{}).get("role")!="company":
			return "C2/missing_company"
		side = posts[seat].side
		if not map.has("version") or not profile.has("version") or stations.is_empty():
			return "E1/missing_public_basis"
	var channels: Dictionary = modules.get("G6",{}).get("communication",{}).get("channels",{})
	for station in stations:
		if not station is Dictionary or posts.get(station.get("post"),{}).get("side")!=side or not channels.has(station.get("channel")):
			return "E1/invalid_command_station"
	return ""

func public_rules() -> Dictionary:
	return {"map":map.duplicate(true),"seat":seat,"rules":rules.duplicate(true)}
