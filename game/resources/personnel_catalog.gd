extends RefCounted
## Frozen personnel rules. This catalog owns no appointments or qualification evidence.
const Values = preload("../world/contract.gd")

var _credentials := {}
var _practice := {}
var _succession := {}
var _organization := {}

func freeze(content: Dictionary, positions: Dictionary, sides: Dictionary, channels: Dictionary, method_for: Callable, actors: Dictionary, records: Array, media: Dictionary) -> String:
	if not Values.plain(content) or content.get("version",1)!=1:
		return "personnel/unsupported_catalog"
	if not content.get("qualifications",{}) is Dictionary or not content.get("practice",[]) is Array or not content.get("succession",{}) is Dictionary:
		return "personnel/invalid_catalog"
	var credentials: Dictionary = content.get("qualifications",{})
	for code in credentials:
		var entry = credentials[code]
		if not _key(code) or not entry is Dictionary or not _key(entry.get("profession")) or not _key(entry.get("skill")) or not entry.get("revision") is int or entry.revision<=0:
			return "personnel/invalid_qualification"
		if not entry.get("scopes") is Array or entry.scopes.is_empty():
			return "personnel/missing_qualification_scope"
		var seen := {}
		for scope in entry.scopes:
			if not valid_scope(scope) or seen.has(scope_key(scope)):
				return "personnel/invalid_qualification_scope"
			seen[scope_key(scope)] = true

	var practices := {}
	for entry in content.get("practice",[]):
		if not valid_method(entry) or not entry.get("window_us") is int or entry.window_us<=0:
			return "personnel/invalid_practice_rule"
		var method: Dictionary = method_for.call(entry.family,entry.get("model",""),entry.method)
		if method.get("version")!=entry.version:
			return "personnel/invalid_practice_method_version"
		if not entry.get("baseline_us") is int or entry.baseline_us<0 or not entry.get("levels") is Array:
			return "personnel/invalid_practice_duration"
		if not valid_practice_context(entry.get("context",{})):
			return "personnel/invalid_practice_context"
		var index = entry.get("step",0)
		if entry.family not in ["equipment","vehicle"] or not index is int or index<0 or index>=method.steps.size():
			return "personnel/invalid_practice_step"
		if method.steps[index].op in ["drive","tow"]:
			return "personnel/practice_on_travel"
		var key := [method_key(entry),index,entry.get("context",{}).get("duty","")]
		if practices.has(key) or practices.keys().any(func(k):return k[0]==key[0] and k[1]==index and (key[2]=="" or k[2]=="")):
			return "personnel/duplicate_practice_rule"
		var prior_count := 0
		var prior_work := 0
		for level in entry.levels:
			if not level is Dictionary or not level.get("completions") is int or not level.get("work_us") is int or not level.get("duration_us") is int:
				return "personnel/invalid_practice_level"
			if level.completions<=prior_count or level.work_us<=prior_work or level.duration_us<0:
				return "personnel/unordered_practice_threshold"
			prior_count = level.completions
			prior_work = level.work_us
		practices[key] = entry.duplicate(true)
		practices[key].step = index

	var organization := {}
	for post in positions:
		var position: Dictionary = positions[post]
		var policy = position.get("authority",{})
		if not policy is Dictionary: return "personnel/invalid_post_rule"
		for key in ["rights","channels","contacts","fields","exclusive","manage","acting_rights","candidates"]:
			var entries = policy.get(key,[])
			if not entries is Array: return "personnel/invalid_post_range"
			for value in entries:
				if not _key(value) or entries.count(value)!=1: return "personnel/invalid_post_entry"
				if key=="channels" and not channels.has(value): return "personnel/unknown_channel"
				if key=="acting_rights" and value not in policy.get("rights",[]): return "personnel/foreign_acting_right"
				if key=="candidates" and sides.get(value)!=position.side: return "personnel/foreign_candidate"
				if key in ["exclusive","manage"]:
					if value==post or positions.get(value,{}).get("side")!=position.side: return "personnel/foreign_post"
					if key=="manage":
						var parent: String = positions[value].get("parent","")
						while parent!="" and parent!=post: parent = positions[parent].get("parent","")
						if parent!=post: return "personnel/outside_command"
		if policy.has("qualification") and {"post":post} not in credentials.get(policy.qualification,{}).get("scopes",[]):
			return "personnel/invalid_required_qualification"
		organization[post] = policy.duplicate(true)
	_organization = organization
	var succession := {}
	for post in content.get("succession",{}):
		var rule = content.succession[post]
		if not positions.has(post) or not rule is Dictionary:
			return "personnel/unknown_succession_post"
		if not rule.get("term_us") is int or rule.term_us<=0 or not rule.get("response_us") is int or rule.response_us<=0:
			return "personnel/invalid_succession_period"
		if not rule.get("allow_incapacity",false) is bool or not rule.get("priority",0) is int:
			return "personnel/invalid_succession_trigger"
		if not rule.get("designated",[]) is Array or not rule.get("fallback",{}) is Dictionary or not rule.get("channels",[]) is Array:
			return "personnel/invalid_succession_order"
		if not rule.get("wait_us",0) is int or rule.get("wait_us",0)<0: return "personnel/invalid_contact_wait"
		var side: String = positions[post].side
		var supervisors: Array = []
		var above: String = positions[post].get("parent","")
		while above!="":
			supervisors.append(above)
			above = positions[above].get("parent","")
		var declared = rule.get("supervisors",supervisors)
		if not declared is Array or not declared.all(func(item): return item in supervisors):
			return "personnel/invalid_succession_supervisor"
		var paths: Array = rule.get("channels",[])
		if not declared.is_empty() and paths.is_empty():
			return "personnel/missing_appointment_channel"
		if not paths.all(func(channel): return appointment_medium(channels.get(channel,{}))):
			return "personnel/unknown_appointment_channel"
		var designated := {}
		for actor in rule.get("designated",[]):
			if not _key(actor) or sides.get(actor)!=side or designated.has(actor):
				return "personnel/invalid_designated_member"
			designated[actor] = true
		for actor in rule.get("fallback",{}):
			var candidate = rule.fallback[actor]
			if not _key(actor) or sides.get(actor)!=side or not candidate is Dictionary or not candidate.get("order") is int or candidate.order<0:
				return "personnel/invalid_fallback_member"
			if not _key(candidate.get("qualification")) or not credentials.has(candidate.qualification):
				return "personnel/missing_fallback_qualification"
			if not credentials[candidate.qualification].scopes.has({"post":post}):
				return "personnel/qualification_does_not_cover_post"
		if not rule.get("local_register",false) is bool: return "personnel/invalid_register"
		if not rule.get("documents",{}) is Dictionary: return "personnel/invalid_emergency_documents"
		if rule.has("player") and (not rule.player is String or not rule.get("documents",{}).has(rule.player)): return "personnel/unbound_player"
		var documents = rule.get("documents",{})
		if not documents is Dictionary:
			return "personnel/invalid_emergency_documents"
		var candidates: Dictionary = designated.duplicate()
		for actor in rule.get("fallback",{}): candidates[actor] = true
		if documents.size()!=candidates.size() or not documents.has_all(candidates.keys()):
			return "personnel/missing_emergency_document"
		for actor in candidates:
			if rule.get("local_register",false) and not records.any(func(doc):return doc is Dictionary and doc.get("id")==documents[actor] and doc.get("registry",false)==true): return "personnel/no_local_register"
			var devices = media.appointments.get(actor,{}).get("devices",{})
			if not devices is Dictionary:
				return "personnel/invalid_emergency_device"
			if not records.any(func(doc):return doc is Dictionary and doc.get("id")==documents[actor] and doc.get("channel") in media.appointments.get(actor,{}).get("channels",[])): return "personnel/emergency_channel"
			if not _emergency_original(documents[actor],actor,actors[actor],records,channels,devices,media):
				return "personnel/invalid_emergency_document"
		for actor in candidates:
			if not organization[post].get("candidates",[]).is_empty() and actor not in organization[post].candidates:
				return "personnel/ineligible_successor"
		var frozen: Dictionary = rule.duplicate(true)
		frozen.supervisors = declared.duplicate()
		succession[post] = frozen
	_credentials = credentials.duplicate(true)
	_practice = practices
	_succession = succession
	return ""

static func _emergency_original(id, actor: String, person: String, records: Array, channels: Dictionary, devices: Dictionary, equipment: Dictionary) -> bool:
	if not _key(id):
		return false
	var original := {}
	for record in records:
		if not record is Dictionary or record.get("id")!=id:
			continue
		if not original.is_empty(): return false
		original = record
	var channel: Dictionary = channels.get(original.get("channel"),{})
	var endpoint = devices.get(original.get("channel"),{})
	if original.has("register") or original.has("since") or original.has("key") or original.has("emergency_posts"):
		return false
	if not channel.get("functions",{}).has("display") or not channel.get("effects",{}).has("display"):
		return false
	if not _key(original.get("carrier")) or not endpoint is Dictionary or endpoint.get("item")!=original.carrier:
		return false
	var arrival: Dictionary = equipment.reinforcements.get(actor,{})
	var at: int = arrival.get("at",0)
	if not original.get("until") is int or original.until<=at:
		return false
	var opening: Dictionary = equipment.opening_people.get(actor,arrival.get("body",{}))
	var host: String = endpoint.get("host",actor)
	if host!=actor and not endpoint.get("remote",false):
		var seat = opening.get("placement",{}).get("host")
		if seat==null or (seat!=host and seat!=endpoint.get("station")):
			return false
	var carrier = equipment.deployed.get(original.carrier,{})
	if not carrier is Dictionary or not carrier.get("placement") is Dictionary:
		return false
	if carrier.placement.get("host")!=endpoint.get("socket",endpoint.get("host",actor)):
		return false
	if endpoint.has("socket") and carrier.placement.get("relation")!="mounted":
		return false
	var definition = equipment.models.get(carrier.get("model"),{})
	if not definition is Dictionary or not definition.get("functions",{}) is Dictionary:
		return false
	var display = definition.get("functions",{}).get(channel.functions.display)
	if not display is Dictionary or not display.get("duration",0) is int:
		return false
	if original.until-at<=maxi(channel.duration,display.get("duration",0)):
		return false
	return original.get("person")==person and not original.has("post") and original.get("kind")=="briefing" \
		and original.get("version") is int and original.version>=1 \
		and original.get("until") is int and original.until>0 and original.get("parts") is Array and not original.parts.is_empty() \
		and original.get("appointments",{}) is Dictionary and original.get("appointments",{}).is_empty()

static func _key(value) -> bool:
	return value is String and not value.is_empty()

static func valid_method(row) -> bool:
	return row is Dictionary and _key(row.get("family")) and row.get("model","") is String and _key(row.get("method")) and ((row.get("version") is int and row.version>0) or _key(row.get("version")))

static func valid_practice_context(context) -> bool:
	if not context is Dictionary:
		return false
	for key in context:
		if key!="duty" or not context[key] is String:
			return false
	return true

static func method_key(row: Dictionary) -> String:
	return JSON.stringify([row.family,row.get("model",""),row.method,row.version])

static func valid_scope(row) -> bool:
	if row is Dictionary and row.has("post"):
		return row.size()==1 and _key(row.post)
	return valid_method(row)

static func scope_key(row: Dictionary) -> String:
	return JSON.stringify(["post",row.post]) if row.has("post") else method_key(row)

func qualification(code: String) -> Dictionary:
	return _credentials.get(code,{}).duplicate(true)

func covers(code: String, skill: String, method: Dictionary) -> bool:
	if not valid_scope(method):
		return false
	var credential: Dictionary = _credentials.get(code,{})
	if credential.get("skill")!=skill:
		return false
	for scope in credential.scopes:
		if scope_key(scope)==scope_key(method):
			return true
	return false

func registered(skill: String, method: Dictionary) -> bool:
	for code in _credentials:
		if covers(code,skill,method):
			return true
	return false

func practice(method: Dictionary, step: int, context: Dictionary) -> Dictionary:
	if not valid_method(method): return {}
	var key := method_key(method)
	return _practice.get([key,step,context.get("duty","")],_practice.get([key,step,""],{})).duplicate(true)

func succession(post: String) -> Dictionary:
	return _succession.get(post,{}).duplicate(true)

func organization(post: String) -> Dictionary:
	return _organization.get(post,{}).duplicate(true)

static func appointment_medium(rule: Dictionary) -> bool:
	if rule.is_empty() or rule.get("mode")=="shout": return false
	return rule.get("mode")!="voice" or rule.get("authenticated",false)
