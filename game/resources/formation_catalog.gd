extends RefCounted
## G6. Stable identifiers belong to people. Deployment keys only name this battle.
static func freeze(content: Dictionary, side: String, initial: bool) -> Dictionary:
	var modules: Dictionary = content.modules
	var mission: Dictionary = modules.E1
	var people: Dictionary = modules.get("C2",{})
	var definition = mission.get("formation")
	if not definition is Dictionary or not definition.get("id") is String or definition.id.is_empty():
		return {"error":"missing_formation"}
	var template = modules.get("G6",{}).get("formations",{}).get(definition.id)
	if not template is Dictionary or template.get("side")!=side or not template.get("members") is Dictionary:
		return {"error":"unknown_formation"}
	var units = template.get("units")
	var posts = template.get("posts")
	if not units is Array or not posts is Dictionary: return {"error":"incomplete_formation"}
	var joining: Dictionary = {}
	var members: Dictionary = template.members.duplicate(true)
	for id in definition.get("replacements",{}):
		var source = definition.replacements[id]
		if not source is String or source=="" or members.has(id): return {"error":"invalid_replacement"}
		var record = template.get("replacements",{}).get(source,{}).get(id)
		if not record is Dictionary: return {"error":"unknown_replacement"}
		members[id] = record
		joining[id] = source
	for id in members:
		if not id is String or id=="" or not members[id] is Dictionary or not members[id].get("name",id) is String or not members[id].get("unit") is String or members[id].unit not in units:
			return {"error":"invalid_membership"}
	var positions: Dictionary = people.get("positions",{})
	for post in posts:
		if positions.get(post,{}).get("side")!=side or not posts[post] is Array:
			return {"error":"invalid_formation_post/"+str(post)}
	var rear = definition.get("rear",{})
	if not rear is Dictionary: return {"error":"invalid_rear_assignment"}
	for post in rear:
		if not posts.has(post) or not rear[post] is Array: return {"error":"invalid_rear_post"}
		for vehicle in rear[post]:
			if not modules.get("H3",{}).get("fleet",{}).has(vehicle): return {"error":"unknown_rear_vehicle"}
	var required: Array = definition.get("required",[]).duplicate()
	var seat: String = mission.get("player_post","")
	if seat!="" and seat not in required: required.append(seat)
	for post in required:
		if not posts.has(post): return {"error":"unknown_required_post/"+str(post)}
	var assigned: Dictionary = people.get("appointments",{}).duplicate(true)
	var actors := {}
	var reserves := {}
	var profiles := {}
	var opposition := {}
	var opposition_profiles = people.get("opposition_profiles",{})
	if not opposition_profiles is Dictionary: return {"error":"invalid_opposition_profiles"}
	var own := {}
	var rows: Dictionary = content.entities.get("C2",{}).duplicate()
	for actor in people.get("reinforcements",{}):
		var reserve = people.reinforcements[actor]
		if rows.has(actor) or not reserve is Dictionary or not reserve.get("at") is int or reserve.at<=0:
			return {"error":"invalid_reserve/"+str(actor)}
		rows[actor] = reserve.get("body")
		reserves[actor] = reserve.at
	var sides := {}
	var groups := {}
	for position in positions.values():
		if not position is Dictionary or not position.get("side") is String or not position.get("members",[]) is Array:
			return {"error":"invalid_position"}
		var group = position.get("group","")
		if group!="":
			if groups.get(group,position.side)!=position.side: return {"error":"conflicting_group/"+str(group)}
			groups[group] = position.side
	var seen := {}
	for actor in rows:
		var row = rows[actor]
		if not actor is String or actor=="" or not row is Dictionary or row.has("injuries") or row.has("body_limits"):
			return {"error":"invalid_deployment"}
		var id = row.get("identity")
		if not id is String or id=="" or seen.has(id): return {"error":"duplicate_person"}
		seen[id] = true
		actors[actor] = id
		profiles[actor] = people.get("bodies",{}).get(id,"")
		var allegiance = definition.get("sides",{}).get(id)
		if not allegiance is String or allegiance=="" or (allegiance!=side and members.has(id)):
			return {"error":"missing_or_conflicting_side/"+id}
		sides[actor] = allegiance
		if allegiance==side: own[actor] = id
		else:
			var profile = opposition_profiles.get(id,{})
			if not profile is Dictionary: return {"error":"invalid_opposition_profile"}
			opposition[id] = profile.duplicate(true)
		if not assigned.has(actor): assigned[actor] = {"term":1}
		var grant = assigned[actor]
		if grant is Dictionary and grant.keys().any(func(k):return k in ["prepared","prepared_posts","mandates","batch","since","source","personal_until"]): return {"error":"reserved_appointment"}
		if grant is Dictionary and not grant.get("personal",{}) is Dictionary: return {"error":"invalid_personal_grant"}
		if not grant is Dictionary or not grant.get("posts",[]) is Array: return {"error":"invalid_appointment/"+actor}
		if not grant.get("groups",[]) is Array: return {"error":"invalid_groups/"+actor}
		for group in grant.get("groups",[]):
			if not group is String or group=="" or groups.get(group,allegiance)!=allegiance: return {"error":"conflicting_group/"+actor}
			groups[group] = allegiance
		for post in grant.get("posts",[]):
			if positions.get(post,{}).get("side")!=allegiance or (allegiance==side and id not in posts.get(post,[])):
				return {"error":"unauthorized_appointment/"+actor}
	for position in positions.values():
		for actor in position.get("members",[]):
			if sides.get(actor)!=position.side: return {"error":"foreign_member/"+str(actor)}
	if not actors.has_all(assigned.keys()): return {"error":"unknown_appointee"}
	var management = template.get("management",{})
	if not management is Dictionary: return {"error":"invalid_management"}
	if not management.is_empty():
		if not management.get("seat") is String or management.seat=="" or management.get("version")!=1: return {"error":"invalid_manager"}
		var actions := ["evaluation","correct","nominate","approve","decline","award","revoke","appointment","promotion","unit","transfer","loan","return"]
		for field in ["operations","posts","members"]:
			if not management.get(field) is Array: return {"error":"missing_management_range"}
			for id in management[field]:
				if not id is String or id=="" or management[field].count(id)!=1: return {"error":"invalid_management_range"}
				if field=="operations" and id not in actions or field=="posts" and not posts.has(id) or field=="members" and not members.has(id): return {"error":"foreign_management_range"}
	return {"management":management.duplicate(true),"rear":rear.duplicate(true),"sides":sides,"groups":groups,"unit":definition.id,"side":side,"units":units.duplicate(),"posts":posts.keys(),"initial":initial,
		"allowed":posts.duplicate(true),"members":members,"joining":joining,"required":required,"assigned":assigned,"actors":actors,
		"own":own,"reserves":reserves,"profiles":profiles,"opposition":opposition}
