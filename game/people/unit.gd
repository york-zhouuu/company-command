extends RefCounted
## C2 owns the roster for the selected branch, including members absent today.
const ServiceEvents = preload("service_events.gd")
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
			if _roster.get("personnel_revision",1) not in [1,2]: return "unsupported_personnel_revision"
			if not _roster.get("members") is Dictionary: return "incomplete_unit"
	if plan.initial:
		_roster = {"id":plan.unit,"side":plan.side,"members":{},"vacancies":[],"units":plan.units}
	for id in plan.members:
		if not plan.joining.has(id) and not plan.initial: continue
		if _roster.members.has(id): return "duplicate_replacement/"+id
		_roster.members[id] = {"profile":plan.members[id].duplicate(true),"source":plan.joining.get(id,"initial"),
			"status":"available","history":[],"terms":[],"attended":false}
	if plan.has("preparation"):
		var issue := _adopt(plan.preparation)
		if issue!="": return issue
	for actor in plan.actors:
		var id: String = plan.actors[actor]
		if not plan.own.has(actor):
			if _roster.members.has(id): return "foreign_assignment/"+id
			continue
		var person: Dictionary = _roster.members.get(id,{})
		if person.get("status") not in ["available","medical"] or person.profile.unit not in plan.units:
			return "unavailable_member/"+id
	return ""

# Own credential history is pinned to the selected branch. An opener's
# template cannot grant a returning member a new certificate.
func professional_sources() -> Dictionary:
	var profiles: Dictionary = plan.opposition.duplicate(true)
	for person in _roster.members:
		profiles[person] = _roster.members[person].profile.duplicate(true)
		profiles[person].citations = ServiceEvents.citations(_roster.get("ledger",{}),_roster.members[person],person)
	return profiles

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

func seal(proof: Dictionary, history: Array, practice: Dictionary, events: Dictionary, certificates: Dictionary) -> Dictionary:
	var next := _roster.duplicate(true)
	next.personnel_revision = 2
	next.allowed = plan.allowed.duplicate(true)
	next.management = plan.management.duplicate(true)
	if plan.has("preparation"): next.get_or_add("preparations",[]).append(plan.preparation.ref.duplicate())
	for data in next.members.values(): data.publication_us = start+proof.at
	for person in next.members:
		var profile: Dictionary = next.members[person].profile
		for row in events.get(person,[]): profile.get_or_add("career",[]).append(row.duplicate(true))
		for row in certificates.get(person,[]): profile.get_or_add("qualifications",[]).append(row.duplicate(true))
	for person in practice:
		if not next.members.has(person): continue
		var records: Array = next.members[person].profile.get_or_add("practice",[])
		var existing := {}
		for entry in records:
			existing[JSON.stringify([entry.source.owner,entry.source.id])] = entry
		for entry in practice[person]:
			var key := JSON.stringify([entry.source.owner,entry.source.id])
			if existing.has(key):
				if existing[key]!=entry: return {"error":"conflicting_practice_origin/"+person}
				continue
			existing[key] = entry
			records.append(entry.duplicate(true))
	var prior := missing()
	var news: Dictionary = proof.revealed
	if news.size()!=prior.size() or not news.has_all(prior): return {"error":"missing_prior_disposition"}
	for id in prior:
		var outcome = news[id]
		if outcome not in ["returned","dead"]: return {"error":"invalid_revelation"}
		var person: Dictionary = next.members[id]
		person.status = ("medical" if person.history.back().unfit else "available") if outcome=="returned" else "dead"
		var earlier: Dictionary = person.history.back()
		person.history.append({"battle":proof.battle,"branch":proof.branch,"seq":proof.seq,"published_us":start+proof.at,"announced":proof.battle,
			"original":{"battle":earlier.battle,"branch":earlier.branch,"seq":earlier.seq},"outcome":outcome})
	for id in _absent:
		var decision: Dictionary = _absent[id]
		var member: Dictionary = next.members[id]
		member.status = "medical"
		if decision.has("death_us"):
			member.status = "dead"
			member.history.append({"battle":proof.battle,"branch":proof.branch,"seq":proof.seq,"published_us":start+proof.at,
				"present":false,"unfit":true,"outcome":"dead","merit":[],"death_us":decision.death_us})
	var group := ServiceEvents.collect(proof,next.members,start)
	if group.has("error"): return group
	var batch := JSON.stringify([proof.branch,proof.battle,proof.at,proof.seq])
	var journal: Dictionary = next.get_or_add("ledger",{})
	if journal.get(batch,group)!=group: return {"error":"conflicting_service_batch"}
	journal[batch] = group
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
		person.history.append({"battle":proof.battle,"branch":proof.branch,"seq":proof.seq,"published_us":start+proof.at,
			"present":record.present,"unfit":record.unfit,"outcome":outcome,"merit":record.get("merit",[]).duplicate(true),"batch":batch,"links":ServiceEvents.refs(group,id)})
		if record.has("death_at"): person.history.back().death_at = record.death_at
		if not record.present: continue
		var cutoff := mini(record.get("death_at",proof.at),record.get("left_at",proof.at))
		var expires: int = proof.at + 1
		for grant in history:
			if grant.actor!=actor or grant.since>cutoff: continue
			expires = grant.get("until",proof.at + 1)
			var term := {"published_us":start+proof.at,"battle":proof.battle,"branch":proof.branch,"term":grant.term,"since":grant.since,"posts":grant.get("posts",[]).duplicate(),
				"until":mini(expires,cutoff),"acting":grant.get("acting",false),"mandates":{}}
			for post in term.posts:
				var mandate := preload("appointments.gd").mandate_for(grant,post)
				term.mandates[post] = {"acting":mandate.acting,"since":mandate.since,"until":mandate.until}

			if not person.terms.is_empty() and person.terms.back().battle==proof.battle:
				person.terms.back().until = mini(person.terms.back().until,term.since)
			person.terms.append(term)
		if person.terms.is_empty(): continue
		var last: Dictionary = person.terms.back()
		if not record.has("left_at") and last.battle==proof.battle and person.status=="available" and expires>proof.at:
			for post in last.posts:
				if not last.mandates[post].acting and last.mandates[post].until>proof.at: held[post] = id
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

static func _entry(id: String, member: Dictionary, single := false, ledger := {}) -> Dictionary:
	var profile = member if single else member.get("profile")
	if not profile is Dictionary or not profile.get("unit") is String or not profile.get("name",id) is String: return {}
	if not member.get("terms") is Array or not member.get("history") is Array or not member.get("status") is String: return {}
	var events := []
	for row in member.history:
		var event := _event_ref(row)
		if event.is_empty() or row.get("outcome") not in ["missing","returned","dead"]: return {}
		if row.has("published_us"): event.published_us = row.published_us
		event.outcome = row.outcome
		if row.has("announced"):
			event.original = _event_ref(row.get("original"))
			if event.original.is_empty() or row.announced!=row.battle: return {}
			event.announced = row.battle
		else:
			if not row.get("present") is bool or not row.get("merit") is Array: return {}
			event.present = row.present
			event.merit = []
			if row.outcome!="missing" or member.status!="missing":
				event.contributions = ServiceEvents.entries(ledger,row,id)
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
		terms.append({"published_us":term.get("published_us",-1),"battle":term.battle,"branch":term.branch,"term":term.term,"posts":term.posts.duplicate(),
			"since":term.since,"until":term.until,"acting":term.acting,"mandates":term.get("mandates",{}).duplicate(true)})
	var at: int = member.get("publication_us",0)
	var practice: Array = profile.get("practice",[]).filter(func(e):return e.get("disclosure")=="unit" and e.get("finished_us",at+1)<=at)
	var certificates: Array = profile.get("qualifications",profile.get("certificates",[])).filter(func(e):return e.get("disclosure")=="unit" and e.get("since",at+1)<=at)
	var organization: Array = profile.get("affiliations",profile.get("career",[])) if single else profile.get("career",[])
	var changes := preload("career.gd").roster_changes(organization,at)
	var current := preload("career.gd").affiliation(profile.unit,changes,at)
	return {"id":id,"publication_us":at,"unit":current.home,"serving":current.serving,"affiliations":changes,"name":profile.get("name",id),
		"status":member.status,"terms":terms,"history":events,"practice":practice.duplicate(true),"career":preload("career.gd").disclosed(profile.get("career",[]),id,"",at,ServiceEvents.citations(ledger,member,id)),
		"certificates":certificates.duplicate(true)}

static func published(source, proof: Dictionary) -> Dictionary:
	if not source is Dictionary or source.get("source")!=_stamp(proof): return {"error":"foreign_unit"}
	if not source.get("files") is Dictionary: return {"error":"unavailable_unit"}
	return {"version":source.get("version"),"source":_stamp(proof),"files":source.files}

func battle_files(proof: Dictionary, terms: Array, practice: Dictionary, events: Dictionary, certificates: Dictionary) -> Dictionary:
	var closed := seal(proof,terms,practice,events,certificates)
	if closed.has("error"): return closed
	var members: Dictionary = closed.records[plan.unit].data.members
	var files := {}
	for id in proof.persons:
		if proof.persons[id].outcome=="absent": continue
		var row := _entry(id,members[id],false,closed.records[plan.unit].data.ledger)
		if row.is_empty(): return {"error":"invalid_member"}
		files[id] = row
	return {"version":1,"files":files,"source":_stamp(proof),"sealed":closed.records[plan.unit].data.ledger}

func published_profile(id: String) -> Dictionary:
	var member: Dictionary = _roster.members.get(id,{})
	if member.is_empty(): return {}
	var visible := member.duplicate()
	visible.publication_us = start
	return _entry(id,visible,false,_roster.get("ledger",{}))

static func _published_rows(source: Dictionary) -> Dictionary:
	var members := {}
	var roster := consult(source,"")
	if roster.has("error"): return roster
	for row in roster.roster:
		var result := consult(source,row.id)
		if result.has("error"): return result
		members[row.id] = result.member
	return {"rows":members,"published":source.get("source",source.get("data",{}).get("source",{}))}

static func query(source: Dictionary, request: Dictionary, prior := {}) -> Dictionary:
	var selected := _published_rows(source)
	if selected.has("error"): return selected
	var scopes := ["published",selected.published]
	var baseline := {}
	if not prior.is_empty():
		var comparison := _published_rows(prior)
		if comparison.has("error"): return comparison
		scopes.append(comparison.published)
		baseline = comparison.rows
	return preload("career.gd").page(selected.rows,request,scopes,baseline)

static func consult(source: Dictionary, person: String) -> Dictionary:
	if source.get("data",{}).get("personnel_revision",1) not in [1,2]: return {"error":"unsupported_personnel_revision"}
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
		var row := _entry(id,original,single,source.get("data",{}).get("ledger",{}))
		if row.is_empty(): return {"error":"invalid_member"}
		if single:
			if row.history.size()!=1 or _event_ref(row.history.front())!=_event_ref(source.source): return {"error":"foreign_unit"}
			for term in row.terms:
				if term.battle!=source.source.battle or term.branch!=source.source.branch: return {"error":"foreign_term"}
		if person!="": return {"member":row.duplicate(true)}
		names.append({"id":id,"name":row.name,"unit":row.unit,"status":row.status})
	return {"roster":names}

static func initial_management(formation: Dictionary) -> Dictionary:
	var roster := {"id":formation.unit,"management":formation.management,"members":{},"units":formation.units,"allowed":formation.allowed}
	for id in formation.members:
		roster.members[id] = {"profile":formation.members[id],"status":"available","history":[]}
	return roster

static func prepare(roster: Dictionary, previous: Dictionary, grant: Dictionary, at: int, ref: Dictionary) -> Dictionary:
	var result := previous.duplicate(true)
	if result.is_empty():
		result = {"unit":roster.id,"events":{},"posts":{},"batches":[]}
	if result.unit!=roster.id or result.batches.size()!=ref.revision-1: return {}
	for item in grant.items:
		var member: Dictionary = roster.members[item.person]
		var events: Array = result.events.get_or_add(item.person,[])
		var input: Dictionary = item.duplicate(true)
		input.source = JSON.stringify([ref.parent,ref.branch,ref.revision,ref.batch])
		var references := ServiceEvents.citations(roster.get("ledger",{}),member,item.person)
		var event := preload("career.gd").transition(member.profile.get("career",[])+events,input,grant.manager,at,references)
		if event.is_empty(): return {}
		if item.op=="appointment":
			if item.person not in roster.get("allowed",{}).get(item.post,[]): return {}
			result.posts[item.post] = {"person":item.person,"until":event.until}
			event.post = item.post
		if item.op in ["unit","transfer","loan","return"]:
			if not preload("career.gd").organization(event,member.profile,member.profile.get("career",[])+events,item.unit): return {}
		events.append(event)
	result.batches.append(ref.batch)
	return result

static func readable_preparation(body: Dictionary, ref: Dictionary) -> bool:
	if not body.get("unit") is String or not body.get("events") is Dictionary or not body.get("posts") is Dictionary: return false
	if not body.get("batches") is Array or body.batches.size()!=ref.revision or body.batches.back()!=ref.batch: return false
	for events in body.events.values():
		if not events is Array: return false
		for event in events:
			if not event is Dictionary or not event.get("since") is int or not event.get("author") is String or not event.get("op") is String or not event.get("disclosure") is String: return false
			if event.op=="appointment" and not event.has("post"): return false
			if event.op in ["unit","transfer","loan","return"] and not event.has("unit"): return false
	for post in body.posts.values():
		if not post is Dictionary or not post.get("person") is String or not post.get("until") is int: return false
	return true

static func prepared_page(roster: Dictionary, body: Dictionary) -> Dictionary:
	var rows := {}
	for id in body.events:
		if id not in roster.management.members or roster.members[id].status=="missing": continue
		rows[id] = body.events[id].filter(func(item):return item.author==roster.management.seat or item.disclosure=="unit")
	return {"status":"available","events":rows.duplicate(true),"posts":body.posts.duplicate(true)}

func _adopt(sheet: Dictionary) -> String:
	var body: Dictionary = sheet.body
	if not readable_preparation(body,sheet.ref) or body.unit!=plan.unit: return "wrong_preparation"
	var policy: Dictionary = plan.management if plan.initial else _roster.get("management",{})
	for person in body.events:
		if person not in policy.get("members",[]) or _roster.members.get(person,{}).get("status","missing")=="missing": return "ineligible_subject"
		var history: Array = _roster.members[person].profile.get_or_add("career",[])
		for event in body.events[person]:
			if event.author!=policy.seat or event.op not in policy.operations or event.since>start: return "invalid_preparation_authority"
			var references := ServiceEvents.citations(_roster.get("ledger",{}),_roster.members[person],person)
			var confirmed := preload("career.gd").transition(history,event,event.author,event.since,references)
			if confirmed.is_empty(): return "stale_preparation"
			if event.op=="appointment": confirmed.post = event.post
			if event.op in ["unit","transfer","loan","return"]:
				var profile: Dictionary = _roster.members[person].profile
				if event.unit not in plan.units or not preload("career.gd").organization(confirmed,profile,history,event.unit): return "foreign_organization"
				if event.op in ["unit","transfer"]: profile.unit = event.unit
			if confirmed!=event: return "foreign_preparation"
			history.append(event.duplicate(true))
	for post in body.posts:
		var person: String = body.posts[post].person
		if person not in plan.allowed.get(post,[]) or post not in policy.posts: return "ineligible_post"
		var selected = plan.own.find_key(person)
		if selected==null: return "missing_assignment"
		var arrival: int = plan.reserves.get(selected,0)
		var expiry: int = mini(body.posts[post].until-start,plan.assigned[selected].get("until",9223372036854775807))
		for actor in plan.own:
			var scheduled: int = plan.reserves.get(actor,0)
			if scheduled>arrival and post in plan.assigned[actor].get("posts",[]): expiry = mini(expiry,scheduled)
		if expiry<=arrival: continue
		for actor in plan.own:
			if plan.reserves.get(actor,0)!=arrival: continue
			var row: Dictionary = plan.assigned[actor]
			var posts: Array = row.get_or_add("posts",[])
			if post not in posts and selected!=actor: continue
			if not row.get("prepared",false):
				row.prepared = true
				if posts.is_empty():
					var personal: Dictionary = row.get_or_add("personal",{})
					for field in ["rights","channels","contacts","fields"]: personal[field] = row.get(field,[]).duplicate()
			posts.erase(post)
			if actor==selected:
				posts.append(post)
				row.get_or_add("prepared_posts",{})[post] = expiry
	return ""
