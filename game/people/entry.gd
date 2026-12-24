extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"C2","empty_from":{"C2.attendance":"H4","C2.appointments":"B1","C2.files":"B3"},"after":["H1","E2"],"deploy_after":["H3","H4"],
		"registrations":{"continuity":{"seal":seal,"version":1,"scope":_files.scope},
			"unit":{"seal":seal_unit,"version":1,"scope":_unit.scope}},
		"needs":[{"name":"B3.continuity","version":2},"E1.opening","E1.departure","E2.read","E2.point","G6.visibility","B2.conscious","H4.admission"],
		"schema":schema,
		"give":{"not_deployed":[["E5"],not_deployed],"withdrawal":[["E3"],withdrawal],"roster":[["B1","D1","E5"],roster,1,true],
			"files":[["B3","E3"],files,1,true],
			"directory":[["D1","D5","B1"],directory,1,true],
			"player":[["B4"],player],
			"deployment":[["H4"],_unit.deployment],"unresolved":[["H4"],_arrivals.unresolved],
			"participants":[["D4"],participants],"battle_files":[["D4"],battle_files],
			"actors":[["D4","E3","H4"],actors],
			"cooperation":[["D1"],cooperation],"term":[["D1"],term]}}

var _vital = preload("../world/communication_view.gd").new()
var _appointments = preload("appointments.gd").new()
var _arrivals = preload("reinforcements.gd").new()
var _unit = preload("unit.gd").new()
var _medical := {}
var _files = preload("personal_files.gd").new()
var _directory
var _storage

func begin(_content: Dictionary, storage) -> String:
	_storage = storage
	var source: Callable = storage.unit if campaign_use=="campaign" else Callable()
	var error: String = _unit.select(take("E1.opening"),source)
	if error!="": return error
	return ""

func deploy(_plan: Dictionary) -> String:
	_medical = take("H4.admission")
	var issue: String = _unit.admit(_plan,_medical.eligible,_medical.absent)
	if issue!="": return issue
	return preload("appointments.gd").conflicts(_unit.plan)

func not_deployed() -> Array:
	return _medical.absent.keys()

func _arrival(actor: String, at: int) -> bool:
	var grant: Dictionary = _unit.plan.assigned.get(actor,{})
	return grant.is_empty() or (_vital.alive(actor) and _appointments.appoint(actor,grant,at))

func mount(content: Dictionary) -> String:
	parts["C2.attendance"] = _arrivals
	var settings: Dictionary = content.get("modules",{}).get("C2",{})
	_vital.reader = take("E2.read",[{"ids":actors().keys()}])
	_arrivals.install(_unit.plan,settings.get("reinforcements",{}),_vital.reader,queue,_medical,_arrival)
	var opening := {}
	if not restoring:
		for actor in _unit.plan.assigned:
			if _unit.plan.reserves.has(actor): continue
			if not _vital.alive(actor): return "absent_appointee/"+actor
			opening[actor] = _unit.plan.assigned[actor]
	var error: String = _appointments.configure(opening,_vital.alive)
	if error!="": return error
	if not restoring:
		for post in _unit.plan.required:
			if _appointments.holder(post,0)=="": return "vacant_required_post/"+post
	parts["C2.appointments"] = _appointments
	parts["C2.files"] = _files
	var source: Callable = _storage.continuity if campaign_use=="campaign" else Callable()
	error = _files.configure(settings,_person,_appointments,source,actors().values(),restoring,_unit.plan.own.values(),_unit.deployment().returning)
	if error == "":
		_directory = preload("command_directory.gd").new(take("G6.visibility"),_appointments,_files,settings,ports["B2.conscious"])
	return error

func withdrawal(key: String, actors_in_group: Array, cut: Dictionary) -> bool:
	var parts_out := []
	for actor in actors_in_group:
		if not _unit.plan.own.has(actor): return false
		var person = _person(actor)
		if person==null or person.cursor()!=cut: return false
		var part = person.begin(key,actor,"leave_attendance",cut)
		if part.read(actor,["identity"]).get("identity")!=_unit.plan.own[actor]: return false
		part.retire(actor)
		parts_out.append(part)
	return _vital.reader.deposit_exit(key,parts_out)

func _person(actor: String):
	return take("E2.read",[{"ids":[actor]}])

func roster(caller: String) -> Dictionary:
	var rights := {"active":_appointments.active}
	if caller in ["B1","E5"]:
		rights.merge({"history_at":_appointments.history_at,"held_at":_appointments.held_at})
	if caller=="B1":
		rights.merge({"holder":_appointments.holder,"audience":_appointments.audience,"appoint":_appoint,
			"rebind":_appointments.rebind,"deposit":_appointments.deposit,"terms":_appointments.current_terms,
			"changes":_appointments.history,"deposited":_appointments.deposited})
	return rights

func _departure(actor: String, person: String) -> Dictionary:
	if _unit.plan.actors.get(actor)!=person: return {}
	return {"at":_unit.plan.reserves.get(actor,0),"points":take("E1.departure",[actor])}

func files(caller: String) -> Dictionary:
	if caller=="E3": return {"header":_files.header,"resolve":_files.resolve,"list_for":_files.list_for}
	return {"departure":_departure,"available":_files.available,"grant":_files.grant,"publish":_files.publish,"withdraw":_files.withdraw,
		"pending":_files.pending,"consume":_files.consume}

func seal(proof: Dictionary) -> Dictionary:
	if campaign_use!="campaign": return {}
	if stage!="settling" or proof.battle!=battle or proof.branch!=branch: return {"error":"foreign_conclusion"}
	var cut: Dictionary = take("E2.point")
	if cut.seq!=proof.seq or cut.at!=proof.at: return {"error":"foreign_cut"}
	var records := {}
	for actor in _unit.plan.own:
		var id: String = _unit.plan.own[actor]
		if not proof.eligible.has(id): continue
		var data := {"person":id,"ineligible":true}
		if proof.eligible[id]=="party":
			data = take("B3.continuity",[cut,actor,id,proof.departures.get(id,{})])
			if data.has("error"): return data
		records[id] = {"op":"write","version":2,"at":_files.start+data.get("cut",cut.at),"links":{},
			"destination":proof.eligible[id],"data":data}
		if id in proof.pending: records[id].held = id
	if records.size()!=proof.eligible.size(): return {"error":"missing_identity"}
	for id in proof.suspended:
		var previous_record: Dictionary = proof.suspended[id]
		if previous_record.data.get("person")!=id: return {"error":"different_memory_owner"}
		if proof.revealed[id]=="returned":
			records[id] = {"op":"reuse_body","version":2,"at":previous_record.at,"links":{},
				"prior":previous_record.revision,"destination":"party"}
		else:
			records[id] = {"op":"write","version":2,"at":proof.end_us,"links":{},"prior":previous_record.revision,
				"destination":"ended","data":{"person":id,"ineligible":true}}
	return {"version":1,"battle":battle,"branch":branch,"at":cut.at,"seq":cut.seq,"records":records}

func directory(caller: String) -> Dictionary:
	var rights := {"holder":_directory.holder}
	if caller=="B1": rights.merge({"groups":_directory.groups,"deadline":_directory.deadline})
	if caller in ["D1","D5"]: rights.merge({"seat":_directory.seat,"certified":_directory.certified})
	if caller=="D1": rights.merge({"controls":_directory.controls,"briefing":_directory.briefing})
	if caller=="D5": rights.formation = _directory.formation
	return rights

func player() -> Dictionary:
	return _directory.player_access()

func actors() -> Dictionary:
	return _unit.plan.actors.duplicate()

func participants(cut: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary() or cut!=take("E2.point"): return {"error":"outside_end"}
	return {"own":_unit.plan.own.duplicate(),"missing":_unit.missing()}

func battle_files(proof: Dictionary) -> Dictionary:
	var cut: Dictionary = take("E2.point")
	if campaign_use=="campaign" or stage!="paused" or proof.battle!=battle or proof.branch!=branch or cut.at!=proof.at or cut.seq!=proof.seq:
		return {"error":"foreign_conclusion"}
	return _unit.battle_files(proof,_appointments.history())

func seal_unit(proof: Dictionary) -> Dictionary:
	if stage!="settling" or proof.battle!=battle or proof.branch!=branch: return {"error":"foreign_conclusion"}
	return _unit.seal(proof,_appointments.history())

func term(actor: String) -> Dictionary:
	return _appointments.active(actor,take("E2.point").at)

func schema() -> Dictionary:
	var source := S.source(S.PHYSICAL+["identity","skills","duties","pose","body_limits","stress_limits","injuries"],
		S.PLACE+["identity","duties","pose","mass","body_limits","injuries"],true)
	return S.grant({"version":2,"fields":{"skills":{"type":TYPE_ARRAY},"identity":{"type":TYPE_STRING,"writers":[]}}},
		{"read":["identity","skills","duties","present","body_limits"],"write":["skills"],"propose":true,"bounded":true,
		"receive":true,"evidence":true,"exit":["person"],"creation":{"person":source}})

func restore_parts() -> String:
	var issue := super.restore_parts()
	if issue=="restore/C2.attendance" and _arrivals.missing_medical:
		return "missing_reserve_medical_basis"
	return issue

func collect() -> void:
	_arrivals.collect()

# The appointment sequence disambiguates changes at identical simulation times.
func cooperation(op: String, actor: String, term_id: int, query: Dictionary):
	if op=="listen":
		_appointments.changed = query.change
		return true
	var now: int = take("E2.point").at
	var history: Array = _appointments.changes
	if op in ["rear","rear_original"]:
		var post: String = query.post
		if not _unit.plan.own.has(actor) or not _unit.plan.own.has(query.operator): return {}
		if query.item not in _unit.plan.rear.get(post,[]): return {}
		if op=="rear_original":
			return query.person==_unit.plan.own[actor] and post in history[query.index].get("posts",[]) and cooperation("original",actor,term_id,query)
		if _appointments.holder(post,now)!=actor: return {}
		var current: Dictionary = _appointments.active(actor,now)
		if current.get("term")!=term_id: return {}
		return {"actor":actor,"person":_unit.plan.own[actor],"post":post,"term":term_id,
			"item":query.item,"operator":query.operator,"at":now}
	if op=="original":
		var n: int = query.index
		if n<0 or n>=history.size() or query.at>now: return false
		var held: Dictionary = history[n]
		if query.has("posts") and query.posts!=held.get("posts",[]): return false
		if held.actor!=actor or held.term!=term_id or held.since>query.at or held.get("until",9223372036854775807)<=query.at: return false
		for i in range(n+1,history.size()):
			if history[i].actor==actor: return history[i].since>=query.at
		return true
	var grant: Dictionary = _appointments.active(actor,now)
	if grant.get("term")!=term_id: return -1
	if query.get("extraction",false) and not _unit.plan.own.has(actor): return -1
	if query.has("post") and _appointments.holder(query.post,now)!=actor: return -1
	if not query.get("skills",[]).is_empty():
		var skills: Array = _person(actor).read(actor,["skills"]).get("facts",{}).get("skills",[])
		for skill in query.skills:
			if skill not in skills: return -1
	return history.rfind(grant)

# Only an issued document creates something a recipient can actually read.
func _appoint(actor: String, grant: Dictionary, at: int) -> bool:
	if not _vital.alive(actor): return false
	var side: String = _unit.plan.sides[actor]
	for post in grant.get("posts",[]):
		if take("G6.visibility").posts.get(post,{}).get("side")!=side: return false
	for group in grant.get("groups",[]):
		if _unit.plan.groups.get(group)!=side: return false
	var assignment := grant.duplicate(true)
	var notice: Dictionary = assignment.get("notice",{})
	assignment.erase("notice")
	if not _appointments.appoint(actor,assignment,at): return false
	if not notice.is_empty():
		_files.publish(notice,at)
	return true
