extends RefCounted
## D1. The selected force supplies the management seat. A mission
## appointment, a history key and fields in a petition confer no rights.
static func decide(roster: Dictionary, requests: Array) -> Dictionary:
	var policy: Dictionary = roster.get("management",{})
	if policy.is_empty() or requests.is_empty(): return {}
	var seat: String = policy.seat
	var items := []
	var posts := {}
	for request in requests:
		if not request is Dictionary or request.get("op") not in policy.operations: return {}
		var subject: String = request.get("person","")
		var member: Dictionary = roster.members.get(subject,{})
		if subject==seat or subject not in policy.members or member.is_empty() or member.status=="missing": return {}
		if request.op in ["unit","transfer","loan","return"] and request.get("unit") not in roster.units: return {}
		if request.op=="appointment":
			var post: String = request.get("post","")
			if post not in policy.posts or posts.has(post) or member.status not in ["available","medical"]: return {}
			posts[post] = subject
		items.append(request.duplicate(true))
	return {"manager":seat,"items":items}
