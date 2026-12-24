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

func configure(roster: Dictionary, attendance: Callable, cut: Dictionary) -> String:
	alive = attendance
	return commit_batch(roster,{},cut)

static func valid_grant(grant: Dictionary, now: int, last: int) -> bool:
	if not grant.get("term") is int or grant.term<=last: return false
	if grant.has("until") and (not grant.until is int or grant.until<=now): return false
	for field in ["posts","groups","rights","channels","contacts","fields"]:
		if not grant.get(field,[]) is Array: return false
	for post in grant.get("posts",[]):
		if not post is String or post=="" or grant.posts.count(post)!=1: return false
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
			var end: int = grant.get("mandates",{}).get(post,{}).get("until",finish)
			for term in prior:
				if term.start<end and at<term.finish: return "appointment_conflict/"+post
			prior.append({"start":at,"finish":end})
	return ""

func arrive(actor: String, grant: Dictionary, cut: Dictionary) -> bool:
	return commit_batch({actor:grant},{actor:terms.get(actor,{}).get("term",0)},cut)==""

# Only C2 accepts an authorized batch. Compare all original terms, then
# validate occupancy against the post-change set before writing any row.
func commit_batch(batch: Dictionary, prior: Dictionary, cut: Dictionary) -> String:
	var now: int = cut.at
	var previous: Dictionary = {} if changes.is_empty() else changes.back().get("batch",{})
	var stamp := {"number":previous.get("number",0)+1,"seq":cut.seq}
	var replacements := {}
	var next_posts := posts.duplicate()
	var actors: Array = batch.keys()
	if not actors.all(func(key): return key is String and not key.is_empty()):
		return "invalid_appointment_actor"
	actors.sort()
	for actor in actors:
		var old: Dictionary = terms.get(actor,{})
		var grant = batch[actor]
		if prior.get(actor,0)!=old.get("term",0):
			return "changed_appointment/"+actor
		if not grant is Dictionary or not valid_grant(grant,now,old.get("term",0)):
			return "invalid_appointment/"+actor
		if not old.is_empty() and old.since>now:
			return "appointment_time/"+actor
		for post in old.get("posts",[]):
			if next_posts.get(post)==actor:
				next_posts.erase(post)
		var term: Dictionary = grant.duplicate(true)
		term.actor = actor
		term.since = now
		term.batch = stamp.duplicate()
		replacements[actor] = term
	for actor in actors:
		for post in replacements[actor].get("posts",[]):
			var holder_id: String = next_posts.get(post,"")
			if not holder_id.is_empty() and (replacements.has(holder_id) or not incumbent(post,now).is_empty()):
				return "appointment_conflict/"+post
			next_posts[post] = actor
	posts = next_posts
	for actor in actors:
		terms[actor] = replacements[actor]
		changes.append(replacements[actor].duplicate(true))
	_history.clear()
	if changed.is_valid():
		for actor in actors:
			changed.call(actor)
	return ""

func objective(actor: String, now: int) -> Dictionary:
	var term: Dictionary = terms.get(actor, {})
	if term.is_empty() or now < term.since or now >= term.get("until", now + 1) or not alive.call(actor):
		return {}
	return term.duplicate(true)

func active(actor: String, now: int) -> Dictionary:
	var grant := objective(actor,now)
	if grant.is_empty() or not grant.has("mandates"): return grant
	grant.posts = []
	for post in grant.mandates:
		var mandate: Dictionary = grant.mandates[post]
		if mandate.known and now<mandate.until: grant.posts.append(post)
	return grant

func incumbent(post: String, now: int) -> Dictionary:
	var actor: String = posts.get(post,"")
	var grant := objective(actor,now)
	if grant.is_empty() or post not in grant.get("posts",[]): return {}
	var mandate := mandate_for(grant,post)
	if now>=mandate.until: return {}
	mandate.merge({"actor":actor,"term":grant.term,"post":post})
	return mandate

static func mandate_for(grant: Dictionary, post: String) -> Dictionary:
	if grant.get("mandates",{}).has(post): return grant.mandates[post].duplicate(true)
	return {"id":JSON.stringify([grant.actor,grant.term,post]),"acting":grant.get("acting",false),
		"since":grant.since,"until":grant.get("until",9223372036854775807),"known":true,"source":"opening"}

func holder(post: String, now: int) -> String:
	var actor: String = posts.get(post, "")
	return actor if post in active(actor,now).get("posts",[]) else ""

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

func frontier() -> int:
	return 0 if changes.is_empty() else changes.back().get("batch",{}).get("number",0)

func held_at(record: Dictionary, at: int, through := -1, seq := -1) -> bool:
	if record.is_empty() or at<record.grant.since or at>record.end or at>=record.grant.get("until",9223372036854775807): return false
	if through<0:
		return at!=record.get("change",-1) and at!=record.get("replaced",-1)
	if through>frontier() or through<record.grant.get("batch",{}).get("number",0) or through>=record.get("next",9223372036854775807): return false
	if seq>=0: return accepts_frontier(at,seq,through)
	for grant in changes:
		if grant.get("batch",{}).is_empty(): continue
		if grant.since<at and grant.batch.number>through or grant.since>at and grant.batch.number<=through: return false
	return true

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
			known[term.actor][prior.term].change = term.since
			known[term.actor][prior.term].next = term.get("batch",{}).get("number",0)
		current[term.actor] = term
		known.get_or_add(term.actor,{})[term.term] = {"grant":term,"end":now,"replaced":-1 if prior.is_empty() else term.since}
	if current != terms:
		return {}
	_history_at = now
	_history = {"terms":known}
	return _history

func accepts_frontier(at: int, seq: int, through: int) -> bool:
	var latest: int = 0 if changes.is_empty() else changes.back().get("batch",{}).get("number",0)
	if through<0 or through>latest:
		return false
	for term in changes:
		var batch: Dictionary = term.get("batch",{})
		if batch.is_empty(): continue
		if batch.number<=through and (term.since>at or batch.seq>seq):
			return false
		if batch.number>through and (term.since<at or batch.seq<seq):
			return false
	return true

func capture() -> Dictionary:
	return {"terms": terms.duplicate(true), "posts": posts.duplicate(), "directory": directory.duplicate(true), "changes": changes.duplicate(true)}

func restore(state: Dictionary) -> bool:
	if not state.get("terms") is Dictionary or not state.get("posts") is Dictionary or not state.get("directory") is Dictionary or not state.get("changes") is Array:
		return false
	var by_actor := {}
	var by_post := {}
	var last := 0
	var previous_batch := {}
	var batch_actors := {}
	var batch_posts := {}
	for term in state.changes:
		if not term is Dictionary or not term.get("actor") is String or term.actor.is_empty() or not term.get("since") is int or term.since<last:
			return false
		var prior: Dictionary = by_actor.get(term.actor,{})
		if not valid_grant(term,term.since,prior.get("term",0)):
			return false
		var batch = term.get("batch",{})
		if not batch is Dictionary:
			return false
		if term.has("mandates"):
			if not term.mandates is Dictionary or term.mandates.keys()!=term.posts: return false
			for post in term.posts:
				var mandate = term.mandates[post]
				if not mandate is Dictionary or not mandate.get("known") is bool or not mandate.get("id") is String or mandate.since>term.since or mandate.until<=term.since:
					return false
		if not batch.is_empty():
			if not batch.get("number") is int or not batch.get("seq") is int or batch.seq<1:
				return false
			if batch!=previous_batch:
				if batch.number!=previous_batch.get("number",0)+1 or batch.seq<previous_batch.get("seq",0):
					return false
				batch_actors.clear()
				batch_posts.clear()
			elif term.since!=last:
				return false
			if batch_actors.has(term.actor):
				return false
			batch_actors[term.actor] = true
			for post in term.get("posts",[]):
				if batch_posts.has(post): return false
				batch_posts[post] = term.actor
			previous_batch = batch
		elif not previous_batch.is_empty():
			return false
		for post in prior.get("posts",[]):
			if by_post.get(post)==term.actor:
				by_post.erase(post)
		for post in term.get("posts",[]):
			by_post[post] = term.actor
		by_actor[term.actor] = term
		last = term.since
	if by_actor!=state.terms or by_post!=state.posts:
		return false
	terms = by_actor.duplicate(true)
	posts = by_post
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
