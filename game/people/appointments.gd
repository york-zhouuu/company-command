extends RefCounted
## C2. A term is a deployment-specific grant. A post can temporarily have no holder.
var terms := {}
var posts := {}
var directory := {}
var alive: Callable
var changes := []
var changed: Callable
var _history_at := -1
var _history := {}

func configure(roster: Dictionary, attendance: Callable) -> String:
	alive = attendance
	for actor in roster:
		if not roster[actor] is Dictionary or not appoint(actor, roster[actor], 0):
			return "invalid_appointment/" + str(actor)
	return ""

static func valid_grant(grant: Dictionary, now: int, last: int) -> bool:
	if not grant.get("term") is int or grant.term<=last: return false
	if grant.has("until") and (not grant.until is int or grant.until<=now): return false
	for field in ["posts","groups","rights","channels","contacts","fields"]:
		if not grant.get(field,[]) is Array: return false
	for post in grant.get("posts",[]):
		if not post is String or post=="": return false
	return grant.get("devices",{}) is Dictionary and grant.get("acting",false) is bool

static func conflicts(plan: Dictionary) -> String:
	var intervals := {}
	for actor in plan.assigned:
		var grant: Dictionary = plan.assigned[actor]
		var at: int = plan.reserves.get(actor,0)
		if not valid_grant(grant,at,0): return "invalid_appointment/"+actor
		var finish: int = grant.get("until",9223372036854775807)
		for post in grant.get("posts",[]):
			var prior: Array = intervals.get_or_add(post,[])
			for term in prior:
				if term.start<finish and at<term.finish: return "appointment_conflict/"+post
			prior.append({"start":at,"finish":finish})
	return ""

func appoint(actor: String, grant: Dictionary, now: int) -> bool:
	var old: Dictionary = terms.get(actor,{})
	if not valid_grant(grant,now,old.get("term",0)): return false
	for post in grant.get("posts", []):
		var current: String = holder(post, now)
		if current != "" and current != actor:
			return false
	for post in old.get("posts", []):
		if posts.get(post) == actor:
			posts.erase(post)
	var term := grant.duplicate(true)
	term.actor = actor
	term.since = now
	terms[actor] = term
	for post in term.get("posts", []):
		posts[post] = actor
	_history.clear()
	changes.append(term.duplicate(true))
	if changed.is_valid(): changed.call(actor)
	return true

func active(actor: String, now: int) -> Dictionary:
	var term: Dictionary = terms.get(actor, {})
	if term.is_empty() or now >= term.get("until", now + 1) or not alive.call(actor):
		return {}
	return term

func holder(post: String, now: int) -> String:
	var actor: String = posts.get(post, "")
	return actor if not active(actor, now).is_empty() else ""

func audience(target: Dictionary, now: int) -> Array:
	var who: String = target.id
	match target.kind:
		"person": return [who] if not active(who, now).is_empty() else []
		"post": return [holder(who, now)]
		"group":
			var members := []
			for actor in terms:
				if who in active(actor, now).get("groups", []):
					members.append(actor)
			members.sort()
			return members
	return []

func deposit(post: String, ref: String, expiry: int) -> void:
	directory.get_or_add(post, {})[ref] = expiry

func rebind(actor: String, post: String, now: int) -> Array:
	if holder(post, now) != actor:
		return []
	var available := []
	for ref in directory.get(post, {}):
		if directory[post][ref] > now:
			available.append(ref)
	return available

func held_at(record: Dictionary, at: int) -> bool:
	return not record.is_empty() and at >= record.grant.since and at <= record.end and at < record.grant.get("until",9223372036854775807)

# Shared read-only by the recovery owners at one checkpoint.
func history_at(now: int) -> Dictionary:
	if _history_at == now and not _history.is_empty():
		return _history
	var known := {}
	var current := {}
	for term in changes:
		if not term is Dictionary or not term.get("actor") is String or not term.get("term") is int or not term.get("since") is int:
			return {}
		var prior: Dictionary = current.get(term.actor,{})
		if not valid_grant(term,term.since,prior.get("term",0)) or term.since < prior.get("since",0) or term.since > now:
			return {}
		if not prior.is_empty():
			known[term.actor][prior.term].end = term.since
		current[term.actor] = term
		known.get_or_add(term.actor,{})[term.term] = {"grant":term,"end":now}
	if current != terms:
		return {}
	_history_at = now
	_history = {"terms":known}
	return _history

func capture() -> Dictionary:
	return {"terms": terms.duplicate(true), "posts": posts.duplicate(), "directory": directory.duplicate(true), "changes": changes.duplicate(true)}

func restore(state: Dictionary) -> bool:
	if not state.get("terms") is Dictionary or not state.get("posts") is Dictionary or not state.get("directory") is Dictionary or not state.get("changes") is Array:
		return false
	for term in state.changes+state.terms.values():
		if not term is Dictionary or not term.get("since") is int or not valid_grant(term,term.since,0): return false
	for post in state.posts:
		if not post in state.terms.get(state.posts[post], {}).get("posts", []):
			return false
	terms = state.terms.duplicate(true)
	posts = state.posts.duplicate()
	directory = state.directory.duplicate(true)
	_history.clear()
	changes = state.changes.duplicate(true)
	return true

func current_terms() -> Dictionary:
	return terms.duplicate(true)

func history() -> Array:
	return changes.duplicate(true)

func deposited(post: String, id: String, at: int) -> bool:
	return directory.get(post,{}).get(id,0)>at
