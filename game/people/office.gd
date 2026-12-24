extends RefCounted
## C2. The assignment list is derived from individual mandates. A grant
## changes only when one of this person's mandates changes.
const Roster = preload("appointments.gd")
var _roster
var _plan: Dictionary
var _positions: Dictionary
var _policy: Callable
var _fit: Callable
var _certificate: Callable
var _stamp: Callable
var _capacity: Callable
var _entries := {}
var _unread := {}
var _events := {}
var _changes := []
var _clock

func _init(roster, plan: Dictionary, positions: Dictionary, policy: Callable, fit: Callable, certificate: Callable, stamp: Callable, capacity: Callable) -> void:
	_roster = roster
	_plan = plan
	_positions = positions
	_policy = policy
	_fit = fit
	_certificate = certificate
	_stamp = stamp
	_capacity = capacity

func bind(channel) -> void:
	_clock = channel

func due(at: int, now: int) -> void:
	if at>now and at<9223372036854775807:
		_clock.earlier("term",at,{})

func prepare(_work: Dictionary,_now: int) -> Dictionary:
	return {"result":{"status":"elapsed"}}

func settled(_work: Dictionary,_receipt: Dictionary) -> void:
	pass

func _base(actor: String, at: int) -> Dictionary:
	var row: Dictionary = _plan.assigned.get(actor,{}).duplicate(true)
	if at>=row.get("until",9223372036854775807): row = {}
	if not row.get("posts",[]).is_empty():
		# An opening command assignment may include the office's working
		# rights. Only explicitly personal rights survive its withdrawal.
		for name in ["rights","contacts","fields","channels"]:
			row[name] = row.get("personal",{}).get(name,[]).duplicate()
	for field in ["posts","acting","until","term","announce","mandates","source"]:
		row.erase(field)
	return row

func _project(actor: String, at: int, mandates: Dictionary, source: String, announce := false) -> Dictionary:
	var next := _base(actor,at)
	next.personal_until = _plan.assigned.get(actor,{}).get("until",9223372036854775807)
	next.term = _roster.terms.get(actor,{}).get("term",0)+1
	next.mandates = mandates
	next.posts = mandates.keys()
	next.acting = false
	next.source = source
	next.announce = announce
	for post in mandates:
		var mandate: Dictionary = mandates[post]
		if not mandate.known: continue
		var policy: Dictionary = _policy.call(post)
		next.acting = next.acting or mandate.acting
		for key in ["rights","contacts","fields","channels"]:
			var values: Array = policy.get(key,[])
			if mandate.acting and key=="rights":
				values = policy.get("acting_rights",[])
			for value in values:
				if value not in next.get_or_add(key,[]): next[key].append(value)
	return next

func _current(actor: String, at: int) -> Dictionary:
	var grant: Dictionary = _roster.objective(actor,at)
	var items := {}
	for post in grant.get("posts",[]):
		var mandate := Roster.mandate_for(grant,post)
		if at<mandate.until: items[post] = mandate
	return items

func member(actor: String, post: String, now: int) -> Dictionary:
	var group: Dictionary = _positions.get(post,{})
	if group.get("role")!="squad" or not _plan.actors.has(actor): return {}
	var row: Dictionary = _roster.active(actor,now)
	if row.is_empty() or group.side!=_plan.sides[actor]: return {}
	if actor not in group.get("members",[]) and group.get("group","") not in row.get("groups",[]): return {}
	return {"actor":actor,"person":_plan.actors[actor],"post":post,"term":row.term,"since":_plan.reserves.get(actor,0)}

func status(post: String, now: int) -> Dictionary:
	var grant: Dictionary = _roster.incumbent(post,now)
	if _unread.has(post):
		var pending: Dictionary = _unread[post]
		var presence: Dictionary = _roster.active(pending.actor,now)
		if now>=pending.until or presence.is_empty(): return {}
		for code in [_policy.call(post).get("qualification",""),pending.get("code","")]:
			if code!="" and _certificate.call(pending.actor,post,code)<=now: return {}
		grant = pending.duplicate(true)
		grant.term = presence.term
	if grant.is_empty(): return {}
	grant.fit = _fit.call(grant.actor) and _capacity.call(grant.actor)
	return grant

func active_posts(actor: String, at: int) -> Array:
	var held: Array = _roster.active(actor,at).get("posts",[]).duplicate()
	for post in _unread:
		if status(post,at).get("actor")==actor: held.append(post)
	return held

func person(actor: String) -> String:
	return _plan.actors.get(actor,"")

func eligible(actor: String, post: String, until: int, code := "") -> Dictionary:
	var now: int = _stamp.call().at
	if not _plan.actors.has(actor) or not _positions.has(post) or _positions[post].side!=_plan.sides[actor]: return {}
	if _roster.active(actor,now).is_empty() or not _fit.call(actor) or not _capacity.call(actor): return {}
	if _positions[post].side==_plan.side and _plan.actors[actor] not in _plan.get("allowed",{}).get(post,[_plan.actors[actor]]): return {}
	var policy: Dictionary = _policy.call(post)
	if not policy.get("candidates",[]).is_empty() and actor not in policy.candidates: return {}
	for reserve in _plan.reserves:
		if _plan.reserves[reserve]>now and _plan.reserves[reserve]<until and post in _plan.assigned.get(reserve,{}).get("posts",[]): return {}
	var end := until
	for requirement in [code,policy.get("qualification","")]:
		if requirement=="": continue
		var bound: int = _certificate.call(actor,post,requirement)
		if bound<=now: return {}
		end = mini(end,bound)
	return {"person":person(actor),"term":_roster.terms[actor].term,"until":end}

func compatible(items: Array) -> bool:
	for post in items:
		for other in _policy.call(post).get("exclusive",[]):
			if other in items: return false
	return true

func frontier(post: String) -> Dictionary:
	return _entries.get(post,{}).duplicate(true)

func _mark(post: String, before: Dictionary, after: Dictionary, cut: Dictionary, source: String) -> void:
	var revision := _changes.size()+1
	var edge := {"revision":revision,"post":post,"before":before.duplicate(true),"after":after.duplicate(true),
		"at":cut.at,"seq":cut.seq,"source":source}
	_changes.append(edge)
	_entries[post] = edge

func changes(after: int) -> Array:
	return _changes.slice(after).duplicate(true)

func collect(cut: Dictionary) -> bool:
	var expired := {}
	var prior := {}
	for actor in _roster.terms:
		var grant: Dictionary = _roster.terms[actor]
		due(grant.get("until",-1),cut.at)
		due(grant.get("personal_until",-1),cut.at)
		if not _roster.alive.call(actor): continue
		var keep := _current(actor,cut.at)
		for post in keep.keys():
			var mandate: Dictionary = keep[post]
			due(mandate.until,cut.at)
			for code in [_policy.call(post).get("qualification",""),mandate.get("code","")]:
				if code=="": continue
				var end: int = _certificate.call(actor,post,code)
				if end<=cut.at: keep.erase(post)
				else: due(end,cut.at)
		if keep.size()!=grant.get("posts",[]).size() or grant.get("until",cut.at+1)<=cut.at or grant.get("personal_until",0)>grant.since and grant.personal_until<=cut.at:
			expired[actor] = _project(actor,cut.at,keep,"expiry")
			prior[actor] = grant.term
	if not expired.is_empty() and _roster.commit_batch(expired,prior,cut)!="": return false
	for post in _positions:
		var actual := status(post,cut.at)
		if actual.is_empty(): _unread.erase(post)
		var previous: Dictionary = _entries.get(post,{}).get("after",{})
		if actual!=previous:
			_mark(post,previous,actual,cut,"attendance")
	return true

func commit(approval: Dictionary, cut: Dictionary) -> String:
	if approval.get("cut")!=[cut.at,cut.seq] or _stamp.call()!=cut: return "stale_point"
	var id: String = approval.id
	if _events.has(id): return "spent_approval"
	var affected := {}
	var previous := {}
	var unread := _unread.duplicate(true)
	for row in approval.rows:
		var post: String = row.post
		var old := status(post,cut.at)
		if row.previous!=old or row.revision!=frontier(post).get("revision",0): return "changed"
		if previous.has(post): return "conflict"
		previous[post] = old
		unread.erase(post)
		if not old.is_empty() and old.known:
			affected.get_or_add(old.actor,_current(old.actor,cut.at)).erase(post)
	for row in approval.rows:
		if row.actor=="": continue
		var original: Dictionary = previous[row.post]
		var proof := eligible(row.actor,row.post,row.until,row.get("code",""))
		if proof.get("term")!=row.term or proof.until!=row.until or row.until<=cut.at: return "ineligible"
		var holder := {"id":JSON.stringify([id,row.post]),"since":cut.at,"until":row.until,"source":id,
			"acting":row.acting,"known":row.known,"code":row.get("code",""),"original":row.get("former",original.get("original","") if original.get("acting",false) else original.get("actor",""))}
		if row.get("notice",false):
			if original.get("actor")!=row.actor or original.known: return "stale_notice"
			holder = original.duplicate(true)
			for field in ["fit","post","actor","term"]: holder.erase(field)
			holder.known = true
			holder.notice = id
		if not compatible(_current(row.actor,cut.at).keys().filter(func(p):return not previous.has(p))+approval.rows.filter(func(r):return r.actor==row.actor).map(func(r):return r.post)+unread.keys().filter(func(p):return unread[p].actor==row.actor and not previous.has(p))): return "incompatible"
		if holder.known:
			affected.get_or_add(row.actor,_current(row.actor,cut.at))[row.post] = holder
		else:
			holder.merge({"actor":row.actor,"post":row.post,"term":row.term})
			unread[row.post] = holder
		due(holder.until,cut.at)
	var batch := {}
	var prior := {}
	for actor in affected:
		if not compatible(affected[actor].keys()+unread.keys().filter(func(post):return unread[post].actor==actor)): return "incompatible"
		prior[actor] = _roster.terms[actor].term
		batch[actor] = _project(actor,cut.at,affected[actor],id,approval.get("announce",false))
	var issue: String = "" if batch.is_empty() else _roster.commit_batch(batch,prior,cut)
	if issue!="": return issue
	_unread = unread
	_events[id] = approval.duplicate(true)
	for post in previous:
		_mark(post,previous[post],status(post,cut.at),cut,id)
	return ""

func capture() -> Dictionary:
	return {"events":_events,"changes":_changes,"unread":_unread}

func restore(data: Dictionary) -> bool:
	if not data.get("events") is Dictionary or not data.get("changes") is Array: return false
	_entries.clear()
	_events = data.events
	_unread = data.get("unread",{})
	_changes = data.changes
	var n := 0
	for edge in _changes:
		n += 1
		if edge.revision!=n or not _positions.has(edge.post) or edge.at>_stamp.call().at or edge.seq>_stamp.call().seq: return false
		if edge.source!="attendance" and not _events.has(edge.source): return false
		_entries[edge.post] = edge
	return true

func reconcile(check: Callable, point: Dictionary) -> String:
	for id in _events:
		if not check.call(id,_events[id],point): return "unapproved_mandate"
	for post in _unread:
		var row: Dictionary = _unread[post]
		if row.known or not _events.has(row.source) or not _events[row.source].rows.any(func(r):return r.post==post and r.actor==row.actor and not r.known and r.until==row.until): return "unknown_succession"
	for grant in _roster.changes:
		if not grant.has("mandates"): continue
		if grant.get("source")=="preparation":
			var original: Dictionary = _plan.assigned.get(grant.actor,{})
			if original.get("mandates")!=grant.mandates or original.term!=grant.term: return "foreign_preparation"
			for field in original:
				if grant.get(field)!=original[field]: return "changed_preparation"
			continue
		if grant.source!="expiry" and not _events.has(grant.source): return "unknown_appointment"
		var policy := _project(grant.actor,grant.since,grant.mandates,grant.source,grant.announce)
		for field in ["rights","channels","contacts","fields","devices","groups"]:
			if grant.get(field)!=policy.get(field): return "unapproved_right"
	return ""
