extends RefCounted
## C2 owns the roster for the selected branch, including members absent today.
var plan := {}
var _roster := {}
var _revision := ""
var start := 0

func scope() -> Dictionary:
	return {"deployed":[plan.unit],"hosts":{}}

func select(formation: Dictionary, source: Callable) -> String:
	plan = formation
	if source.is_valid():
		var selection: Dictionary = source.call()
		if selection.has("error"): return selection.error
		start = selection.start
		var record: Dictionary = selection.records[plan.unit]
		if plan.initial:
			if record.status!="unseen": return "unexpected_unit"
		else:
			if record.status!="found" or record.version!=1 or record.data.get("id")!=plan.unit or record.data.get("side")!=plan.side:
				return "missing_unit"
			_revision = record.revision
			_roster = record.data
			if not _roster.get("members") is Dictionary: return "incomplete_unit"
	if plan.initial:
		_roster = {"id":plan.unit,"side":plan.side,"members":{},"vacancies":[],"units":plan.units}
	for id in plan.members:
		if not plan.joining.has(id) and not plan.initial: continue
		if _roster.members.has(id): return "duplicate_replacement/"+id
		_roster.members[id] = {"profile":plan.members[id].duplicate(true),"source":plan.joining.get(id,"initial"),
			"status":"available","history":[],"terms":[],"attended":false}
	for actor in plan.actors:
		var id: String = plan.actors[actor]
		if not plan.own.has(actor):
			if _roster.members.has(id): return "foreign_assignment/"+id
			continue
		var person: Dictionary = _roster.members.get(id,{})
		if person.get("status") not in ["available","medical"] or person.profile.unit not in plan.units:
			return "unavailable_member/"+id
	return ""

func deployment() -> Dictionary:
	var returning := []
	for id in plan.own.values():
		if _roster.members[id].attended: returning.append(id)
	return {"actors":plan.actors.duplicate(),"profiles":plan.profiles.duplicate(),"own":plan.own.values(),
		"reserves":plan.reserves.duplicate(),"returning":returning}

var _absent := {}

func admit(content: Dictionary, eligible: Dictionary, absent: Dictionary) -> String:
	var settings: Dictionary = content.modules.get("C2",{})
	for actor in absent:
		var entry: Dictionary = absent[actor]
		if plan.own.get(actor)!=entry.person: return "foreign_medical_decision"
		_absent[entry.person] = entry
		for index in [plan.own,plan.actors,plan.profiles,plan.assigned,plan.reserves,plan.sides]:
			index.erase(actor)
		settings.get("reinforcements",{}).erase(actor)
		settings.get("appointments",{}).erase(actor)
		content.entities.get("C2",{}).erase(actor)
	return "" if eligible==plan.actors else "incomplete_attendance"

func missing() -> Array:
	var result := []
	for id in _roster.members:
		if _roster.members[id].status=="missing": result.append(id)
	return result

func seal(proof: Dictionary, history: Array) -> Dictionary:
	var next := _roster.duplicate(true)
	var prior := missing()
	var news: Dictionary = proof.revealed
	if news.size()!=prior.size() or not news.has_all(prior): return {"error":"missing_prior_disposition"}
	for id in prior:
		var outcome = news[id]
		if outcome not in ["returned","dead"]: return {"error":"invalid_revelation"}
		var person: Dictionary = next.members[id]
		person.status = ("medical" if person.history.back().unfit else "available") if outcome=="returned" else "dead"
		var earlier: Dictionary = person.history.back()
		person.history.append({"battle":proof.battle,"branch":proof.branch,"seq":proof.seq,"announced":proof.battle,
			"original":{"battle":earlier.battle,"branch":earlier.branch,"seq":earlier.seq},"outcome":outcome})
	for id in _absent:
		var decision: Dictionary = _absent[id]
		var member: Dictionary = next.members[id]
		member.status = "medical"
		if decision.has("death_us"):
			member.status = "dead"
			member.history.append({"battle":proof.battle,"branch":proof.branch,"seq":proof.seq,
				"present":false,"unfit":true,"outcome":"dead","merit":[],"death_us":decision.death_us})
	var held := {}
	for actor in plan.own:
		var id: String = plan.own[actor]
		var record: Dictionary = proof.persons.get(id,{})
		var outcome = record.get("outcome")
		if outcome=="absent":
			next.members[id].status = "medical" if record.unfit else "available"
			continue
		if outcome not in ["returned","dead","missing"]: return {"error":"unknown_disposition/"+id}
		var person: Dictionary = next.members[id]
		person.status = ("medical" if record.unfit else "available") if outcome=="returned" else outcome
		person.attended = person.attended or record.present
		person.history.append({"battle":proof.battle,"branch":proof.branch,"seq":proof.seq,
			"present":record.present,"unfit":record.unfit,"outcome":outcome,"merit":record.get("merit",[]).duplicate(true)})
		if record.has("death_at"): person.history.back().death_at = record.death_at
		if not record.present: continue
		var cutoff := mini(record.get("death_at",proof.at),record.get("left_at",proof.at))
		var expires: int = proof.at + 1
		for grant in history:
			if grant.actor!=actor or grant.since>cutoff: continue
			expires = grant.get("until",proof.at + 1)
			var term := {"battle":proof.battle,"branch":proof.branch,"term":grant.term,"since":grant.since,"posts":grant.get("posts",[]).duplicate(),
				"until":mini(expires,cutoff),"acting":grant.get("acting",false)}
			if not person.terms.is_empty() and person.terms.back().battle==proof.battle:
				person.terms.back().until = mini(person.terms.back().until,term.since)
			person.terms.append(term)
		if person.terms.is_empty(): continue
		var last: Dictionary = person.terms.back()
		if not record.has("left_at") and last.battle==proof.battle and person.status=="available" and not last.acting and expires>proof.at:
			for post in last.posts: held[post] = id
	next.vacancies = []
	for post in plan.posts:
		if not held.has(post): next.vacancies.append(post)
	next.units = plan.units
	next.source = _stamp(proof)
	var records := {}
	records[plan.unit] = {"op":"write","version":1,"prior":_revision,"at":start+proof.at,"links":{},"destination":"party","data":next}
	return {"version":1,"battle":proof.battle,"branch":proof.branch,"at":proof.at,"seq":proof.seq,"records":records,"added":[]}

# C2 publishes only the fields that belong in a service file. Character
# templates, private impressions and the medical original stay with owners.
static func _stamp(proof: Dictionary) -> Dictionary:
	return {"battle":proof.battle,"branch":proof.branch,"seq":proof.seq,"at":proof.at}

static func _event_ref(row) -> Dictionary:
	if not row is Dictionary or not row.get("battle") is String or not row.get("branch") is String or not row.get("seq") is int:
		return {}
	return {"battle":row.battle,"branch":row.branch,"seq":row.seq}

static func _entry(id: String, member: Dictionary, single := false) -> Dictionary:
	var profile = member if single else member.get("profile")
	if not profile is Dictionary or not profile.get("unit") is String or not profile.get("name",id) is String: return {}
	if not member.get("terms") is Array or not member.get("history") is Array or not member.get("status") is String: return {}
	var events := []
	for row in member.history:
		var event := _event_ref(row)
		if event.is_empty() or row.get("outcome") not in ["missing","returned","dead"]: return {}
		event.outcome = row.outcome
		if row.has("announced"):
			event.original = _event_ref(row.get("original"))
			if event.original.is_empty() or row.announced!=row.battle: return {}
			event.announced = row.battle
		else:
			if not row.get("present") is bool or not row.get("merit") is Array: return {}
			event.present = row.present
			event.merit = []
			for award in row.merit:
				if not award is String: return {}
				event.merit.append(award)
			if row.has("death_us"):
				if not row.death_us is int or row.outcome!="dead" or row.present: return {}
				event.death_us = row.death_us
			if row.has("death_at"):
				if not row.death_at is int or row.outcome!="dead": return {}
				event.death_at = row.death_at
		events.append(event)
	var terms := []
	for term in member.terms:
		if not term is Dictionary or not term.get("posts") is Array or not term.get("acting") is bool: return {}
		for field in ["battle","branch"]:
			if not term.get(field) is String: return {}
		for field in ["term","since","until"]:
			if not term.get(field) is int: return {}
		for post in term.posts:
			if not post is String: return {}
		terms.append({"battle":term.battle,"branch":term.branch,"term":term.term,"posts":term.posts.duplicate(),
			"since":term.since,"until":term.until,"acting":term.acting})
	return {"id":id,"unit":profile.unit,"name":profile.get("name",id),
		"status":member.status,"terms":terms,"history":events}

static func published(source, proof: Dictionary) -> Dictionary:
	if not source is Dictionary or source.get("source")!=_stamp(proof): return {"error":"foreign_unit"}
	if not source.get("files") is Dictionary: return {"error":"unavailable_unit"}
	return {"version":source.get("version"),"source":_stamp(proof),"files":source.files}

func battle_files(proof: Dictionary, terms: Array) -> Dictionary:
	var closed := seal(proof,terms)
	if closed.has("error"): return closed
	var members: Dictionary = closed.records[plan.unit].data.members
	var files := {}
	for id in proof.persons:
		if proof.persons[id].outcome=="absent": continue
		var row := _entry(id,members[id])
		if row.is_empty(): return {"error":"invalid_member"}
		files[id] = row
	return {"version":1,"files":files,"source":_stamp(proof)}

static func consult(source: Dictionary, person: String) -> Dictionary:
	if source.has("error"): return {"error":source.error if source.error is String else "unavailable_unit"}
	if source.get("version")!=1: return {"error":"unsupported_unit_record"}
	var single: bool = source.has("files")
	var roster = source.get("files") if single else source.get("data",{}).get("members")
	if not roster is Dictionary: return {"error":"unavailable_unit"}
	if person!="" and not roster.has(person): return {"error":"unavailable_member"}
	var names := []
	var ids: Array = roster.keys() if person=="" else [person]
	for id in ids:
		if not id is String or id=="": return {"error":"invalid_member"}
	ids.sort()
	for id in ids:
		var original = roster[id]
		if not original is Dictionary or (single and original.get("id")!=id): return {"error":"unavailable_member"}
		var row := _entry(id,original,single)
		if row.is_empty(): return {"error":"invalid_member"}
		if single:
			if row.history.size()!=1 or _event_ref(row.history.front())!=_event_ref(source.source): return {"error":"foreign_unit"}
			for term in row.terms:
				if term.battle!=source.source.battle or term.branch!=source.source.branch: return {"error":"foreign_term"}
		if person!="": return {"member":row.duplicate(true)}
		names.append({"id":id,"name":row.name,"unit":row.unit,"status":row.status})
	return {"roster":names}
