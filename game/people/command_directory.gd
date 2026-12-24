extends RefCounted
## C2. Roster disclosures use announced terms, never the living population.
var _roster
var _files
var _catalog
var _labels: Dictionary
var _duty: Callable
var _announced := {}
var _taken := 0

func _init(catalog, roster, files, settings: Dictionary, conscious: Callable) -> void:
	_catalog = catalog
	_roster = roster
	_files = files
	_labels = settings.get("directory",{}).duplicate(true)
	_duty = conscious

func refresh() -> void:
	while _taken<_roster.changes.size():
		var entry: Dictionary = _roster.changes[_taken]
		_taken += 1
		if entry.get("announce",entry.since==0):
			_announced[entry.actor] = entry.duplicate(true)

func controls(post: String, sub: String) -> bool:
	var item: Dictionary = _catalog.posts.get(sub,{})
	if post=="" or item.is_empty() or post==sub:
		return false
	var parent: String = item.get("parent","")
	if item.role=="direct":
		return parent==post
	while parent!="":
		if parent==post:
			return true
		parent = _catalog.posts[parent].get("parent","")
	return false

func holder(post: String, at: int) -> Dictionary:
	var actor: String = _roster.holder(post,at)
	if actor=="" or not _duty.call(actor):
		return {}
	var grant: Dictionary = _roster.incumbent(post,at)
	if grant.is_empty() or not grant.known: return {}
	return {"actor":actor,"post":post,"term":grant.term,"since":grant.since,"until":grant.until}

func seat(at: int) -> Dictionary:
	return holder(_catalog.seat,at)

func formation(post: String, at: int) -> Array:
	var unit: Dictionary = _catalog.posts.get(post,{})
	var members: Array = unit.get("members",[]).duplicate()
	var current: String = _roster.holder(post,at)
	if current!="" and current not in members: members.append(current)
	for actor in _roster.terms:
		if unit.get("group","") in _roster.active(actor,at).get("groups",[]) and actor not in members:
			members.append(actor)
	return members

func groups(at: int) -> Dictionary:
	var groups := {}
	for post in _catalog.posts:
		if _catalog.posts[post].side==_catalog.side:
			groups[post] = formation(post,at)
	return groups

func friends(at: int) -> Array:
	var own := {}
	for group in groups(at).values():
		for actor in group: own[actor] = true
	return own.keys()

func player_access() -> Dictionary:
	return {"refresh":refresh,"seat":seat,"list":briefing,"friends":friends}

func certified(post: String) -> bool:
	return _catalog.posts.get(post,{}).get("unit_type","") in _catalog.rules.secret_types

func briefing(scope: Dictionary, at: int) -> Dictionary:
	if scope.is_empty() or scope!=holder(scope.get("post",""),at):
		return {}
	var dossiers := {}
	var links := {}
	var known := {}
	for post in _catalog.posts:
		var p: Dictionary = _catalog.posts[post]
		if p.side!=_catalog.posts[scope.post].side or not p.get("listed",true):
			continue
		links[post] = {"label":p.get("label",post),"role":p.role}
		for id in p.get("members",[]): known[id] = true
	for id in _announced:
		var grant: Dictionary = _announced[id]
		for post in links:
			if post in grant.get("posts",[]) and at<grant.get("mandates",{}).get(post,{}).get("until",grant.get("until",at+1)):
				links[post].holder = id
				links[post].mandate = preload("appointments.gd").mandate_for(grant,post).id
				known[id] = true
			var group = _catalog.posts[post].get("group")
			if group!=null and group in grant.get("groups",[]): known[id] = true
	for actor in known:
		var row := {}
		for field in _catalog.rules.fields:
			if _labels.get(actor,{}).has(field):
				row[field] = _labels[actor][field]
		dossiers[actor] = row
	var headers := []
	for id in _files.list_for(scope.actor,at):
		headers.append(_files.header(scope.actor,id,at))
	return {"people":dossiers,"posts":links,"files":headers}

func deadline(now: int) -> int:
	var due := -1
	for row in _roster.terms.values()+_announced.values():
		if row.get("until",-1)>now and (due<0 or row.until<due):
			due = row.until
	return due
