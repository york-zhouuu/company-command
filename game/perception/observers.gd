extends RefCounted
## B2 owns admission, not the geometry index or a world reader.
var _access := {}
var _grants := {}
var _last := 0

func open(access: Dictionary, head: Dictionary) -> String:
	_access = access
	return refresh(head)

func _at(cut: Dictionary) -> Dictionary:
	var historical: bool = cut.seq<_last
	var changes: Dictionary = _access.changes.call(0 if historical else _last,cut)
	if changes.has("error"): return changes
	var next: Dictionary = {} if historical else _grants.duplicate()
	var retired := {}
	for step in changes.steps:
		for actor in step.people:
			var person: Dictionary = step.people[actor]
			if person.is_empty():
				next.erase(actor)
				retired[actor] = true
				continue
			if person.key=="" or person.profile.is_empty(): return {"error":"C2/G6/missing_sensory_profile/"+actor}
			if not person.profile.eyes.has(person.pose): return {"error":"E3/G6/unknown_pose/"+person.pose}
			if retired.has(actor): return {"error":"C2/reused_attendance"}
			if next.has(actor):
				if next[actor].identity!=person.identity or next[actor].key!=person.key: return {"error":"C2/changed_attendance"}
				person.merge({"since":next[actor].since,"seq":next[actor].seq})
			else:
				person.merge({"since":step.at,"seq":step.seq})
			next[actor] = person
	return {"people":next}

func refresh(head: Dictionary) -> String:
	var page := _at(head)
	if page.has("error"): return page.error
	for actor in _grants:
		if not page.people.has(actor): _access.withdraw.call(actor)
	_grants = page.people
	_last = head.seq
	return ""

# The motion solver may ask before any page exists or at an older cut.
func ranges(cut: Dictionary) -> Dictionary:
	var page := _at(cut)
	if page.has("error"): return page
	var result := {}
	for actor in page.people:
		var p: Dictionary = page.people[actor].profile
		var limits := {"eyes":p.eyes.duplicate()}
		for sense in p.channels:
			if sense!="body": limits[sense] = p.range
		result[actor] = limits
	return {"listeners":result}

func attendance() -> Dictionary:
	return _grants.duplicate(true)

func profile(actor: String) -> Dictionary:
	return _grants.get(actor,{}).get("profile",{}).duplicate(true)

func conditions(actor: String, point: Dictionary) -> Dictionary:
	if not _grants.has(actor) or point.at<_grants[actor].since or point.seq<_grants[actor].seq:
		return {"status":"forbidden"}
	return _access.conditions.call(actor,point)

func conscious_at(actor: String, point: Dictionary) -> bool:
	return _access.conditions.call(actor,point).get("awake",false)

func windows(actor: String,start: Dictionary,end: Dictionary) -> Array:
	if not _grants.has(actor) or start.seq<_grants[actor].seq: return []
	return _access.windows.call(start,end)

func approve(request: Dictionary, head: Dictionary):
	var actor: String = request.get("actor","")
	if not _grants.has(actor) or head.seq!=_last: return null
	var grant: Dictionary = _grants[actor]
	var state := conditions(actor,head)
	if state.status!="ok" or state.dead: return null
	return {"observer":actor,"since":grant.since,"entry":grant.seq}

func light_at(actor: String,point: Dictionary) -> Dictionary:
	var pose := conditions(actor,point)
	if pose.status!="ok" or pose.eye==null: return {}
	return {"direction":pose.focus.get("direction",Vector3.FORWARD),
		"half_angle":_grants[actor].profile.half_angle,"offset":pose.eye}

func close() -> void:
	_grants.clear()
	_access.clear()
