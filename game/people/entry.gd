extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"C2","version":2,"upgrade":{"prior":1,"world_prior":2,"call":upgrade_professional_evidence,"content":upgrade_opening},
		"empty_from":{"C2.attendance":"H4","C2.appointments":"B1","C2.files":"B3"},"after":["H1","E2"],"deploy_after":["H3","H4"],
		"registrations":{"continuity":{"seal":seal,"version":1,"scope":_files.scope},
			"unit":{"seal":seal_unit,"version":1,"scope":_unit.scope}},
		"needs":[{"name":"B3.continuity","version":2},"E1.opening","E1.departure","E2.read","E2.point","E2.restore_facts","E2.practice_record",{"name":"E3.media","version":2},"G6.visibility","B2.conscious","B2.conscious_at","B2.opening_conscious","H4.admission","G6.qualification","G6.qualification_scope","G6.practice","G6.succession","G6.organization","D1.personnel","D1.authorize_terms","D1.term_proof","D1.file_scope","D5.handover"],
		"schema":schema,"restore_facts":restore_facts,
		"give":{"profile":[["B4","C5"],profile,1,true],"personnelChange":[["D1"],personnel_change],"not_deployed":[["E5"],not_deployed],"withdrawal":[["E3"],withdrawal],"roster":[["B1","D1","E5"],roster,2,true],
			"files":[["B3","E3"],files,1,true],
			"directory":[["D1","D5","B1"],directory,2,true],
			"player":[["B4"],player],"emergency_player":[["B4"],emergency_player],"pending_duties":[["C1","A2"],pending_duties,1,true],"eligibility":[["D1"],eligibility],"term_change":[["D5"],term_change],
			"membership":[["D1","D5"],membership],"file_origin":[["D1"],file_origin],"held_for_duty":[["D5"],held_for_duty],
			"deployment":[["H4"],_unit.deployment],"unresolved":[["H4"],_arrivals.unresolved],
			"participants":[["D4"],participants],"battle_files":[["D4"],battle_files],
			"actors":[["D4","E3","H4"],actors],
			"cooperation":[["D1"],cooperation,2],"term":[["D1"],term,2],
			"skills_at":[["D1"],skills_at],"skill_origin":[["D1"],skill_origin],
			"practice":[["E3"],practice],"practice_origin":[["E3"],practice_origin],"record_practice":[["E3"],record_practice],"practice_receipt":[["E3"],practice_receipt]}}

var _vital = preload("../world/communication_view.gd").new()
var _appointments = preload("appointments.gd").new()
var _arrivals = preload("reinforcements.gd").new()
var _unit = preload("unit.gd").new()
var _qualifications = preload("qualifications.gd").new()
var _careers = preload("career.gd").new()
var _medical := {}
var _files = preload("personal_files.gd").new()
var _directory
var _storage
var _office
var _media := {}

func begin(_content: Dictionary, storage) -> String:
	_storage = storage
	var source: Callable = storage.unit if campaign_use=="campaign" else Callable()
	var error: String = _unit.select(take("E1.opening"),source)
	if error!="": return error
	var profiles: Dictionary = _unit.professional_sources()
	return _qualifications.install(profiles,ports["G6.qualification"],
		ports["G6.qualification_scope"],ports["G6.practice"])

func deploy(_plan: Dictionary) -> String:
	if startup_mode!="history":
		for origin in _plan.entities.get("C2",{}).values():
			if origin.get("duties",[])!=[]: return "unresolved_opening_duty_field"
		for reserve in _plan.modules.get("C2",{}).get("reinforcements",{}).values():
			if reserve.body.get("duties",[])!=[]: return "unresolved_reserve_duty_field"
	_medical = take("H4.admission")
	var issue: String = _unit.admit(_plan,_medical.eligible,_medical.absent)
	if issue!="": return issue
	for actor in _unit.plan.assigned:
		var grant: Dictionary = _unit.plan.assigned[actor]
		if not grant.erase("prepared"): continue
		var posts: Array = grant.posts.duplicate()
		var was_acting: bool = grant.get("acting",false)
		grant.acting = false
		var approved: Dictionary = grant.get("prepared_posts",{})
		grant.erase("prepared_posts")
		grant.mandates = {}
		grant.source = "preparation"
		grant.announce = true
		var arrival: int = _unit.plan.reserves.get(actor,0)
		for field in ["channels","rights","fields","contacts"]:
			grant[field] = grant.get("personal",{}).get(field,[]).duplicate()
		grant.posts = []
		for post in posts:
			var combined: Dictionary = grant.duplicate(true)
			combined.posts.append(post)
			if not _admissible(actor,combined,_unit.plan.reserves.get(actor,0)): continue
			grant.posts.append(post)
			var acting: bool = was_acting and not approved.has(post)
			grant.acting = grant.acting or acting
			grant.mandates[post] = {"id":JSON.stringify([actor,grant.term,post]),"since":arrival,"known":true,
				"acting":acting,"until":approved.get(post,grant.get("until",9223372036854775807)),"source":"preparation" if approved.has(post) else "opening"}
			var policy: Dictionary = take("G6.organization",[post])
			for field in ["channels","rights","fields","contacts"]:
				for value in policy.get("acting_rights" if acting and field=="rights" else field,[]):
					if value not in grant[field]: grant[field].append(value)
	var conflict: String = preload("appointments.gd").conflicts(_unit.plan)
	if conflict!="": return conflict
	for actor in _plan.entities.get("C2",{}):
		var birth: Dictionary = _plan.entities.C2[actor]
		birth.erase("skills")
		birth.erase("duties")
		birth.qualifications = _qualification_for(actor)
	return ""

func not_deployed() -> Array:
	return _medical.absent.keys()

func _admissible(actor: String, grant: Dictionary, at: int) -> bool:
	var posts: Array = grant.get("posts",[])
	for post in posts:
		var policy: Dictionary = take("G6.organization",[post])
		if policy.get("exclusive",[]).any(func(id):return id in posts): return false
		if not policy.get("candidates",[]).is_empty() and actor not in policy.candidates: return false
		if policy.has("qualification"):
			var scope := JSON.stringify(["post",post])
			var valid := false
			for record in _qualification_for(actor).get("entries",[]):
				if record.code==policy.qualification and record.since<=at: valid = record.until>at and scope in record.scopes
			if not valid: return false
	return true

func _arrival(actor: String, at: int) -> bool:
	var grant: Dictionary = _unit.plan.assigned.get(actor,{})
	var cut: Dictionary = take("E2.point")
	if cut.at!=at or not _vital.alive(actor): return false
	if _admissible(actor,grant,at) and _appointments.arrive(actor,grant,cut): return true
	var personal: Dictionary = grant.get("personal",{}).duplicate(true)
	personal.term = grant.term
	personal.devices = grant.get("devices",{}).duplicate(true)
	_appointments.arrive(actor,personal,cut)
	return false

func mount(content: Dictionary) -> String:
	parts["C2.attendance"] = _arrivals
	parts["C2.qualifications"] = _qualifications
	var settings: Dictionary = content.get("modules",{}).get("C2",{})
	_vital.reader = take("E2.read",[{"ids":actors().keys()}])
	_arrivals.install(_unit.plan,settings.get("reinforcements",{}),_vital.reader,queue,_medical,_arrival,_qualification_for)
	var opening := {}
	for actor in _unit.plan.assigned:
		if _unit.plan.reserves.has(actor): continue
		if not restoring and not _vital.alive(actor): return "absent_appointee/"+actor
		if not _admissible(actor,_unit.plan.assigned[actor],0): return "unqualified_appointment/"+actor
		opening[actor] = _unit.plan.assigned[actor]
	var origin: Dictionary = take("E2.point").duplicate()
	if restoring:
		origin.at = 0
		origin.seq = 1
	var error: String = _appointments.configure(opening,_vital.alive,origin)
	if error!="": return error
	if not restoring:
		for post in _unit.plan.required:
			if _appointments.holder(post,0)=="": return "vacant_required_post/"+post
	parts["C2.appointments"] = _appointments
	parts["C2.files"] = _files
	var source: Callable = _storage.continuity if campaign_use=="campaign" else Callable()
	var documents := {}
	for post in take("G6.visibility").posts:
		var rules: Dictionary = take("G6.succession",[post])
		for actor in rules.get("documents",{}):
			if not _unit.plan.actors.has(actor): continue
			var file: String = rules.documents[actor]
			documents.get_or_add(file,[]).append(post)
	error = _files.configure(settings,_person,_appointments,source,actors().values(),restoring,_unit.plan.own.values(),_unit.deployment().returning,documents)
	if error == "":
		_directory = preload("command_directory.gd").new(take("G6.visibility"),_appointments,_files,settings,_can_command)
		_office = preload("office.gd").new(_appointments,_unit.plan,take("G6.visibility").posts,ports["G6.organization"],
			ports["B2.conscious"],_post_certificate,ports["E2.point"],_command_fit)
		_office.bind(queue.bind("C2.office",_office))
		_careers.install(_unit.professional_sources(),_vital.reader,_qualifications,ports["D1.personnel"],_office.person,_unit.start,branch)
		_careers.channel = queue.bind("C2.career",_careers)
		parts["C2.career"] = _careers
		parts["C2.office"] = _office
		_files.mandate = _office.status
		_files.permission = ports["D1.file_scope"]
		queue.after_settlement(_settle_office,"terms","B3.memory")
	return error

func personnel_change(identity: Dictionary, request: Dictionary) -> Dictionary:
	if not running(): return {"status":"unavailable"}
	return _careers.request(identity,request)

func profile(who: Dictionary, query: Dictionary, caller: String) -> Dictionary:
	var now: int = take("E2.point").at
	if caller=="C5":
		var subject: String = who.get("actor","")
		if not who.has("term") or term(subject).get("term")!=who.term: return {}
		var person: String = _office.person(subject)
		var experiences := []
		for event in preload("career.gd").disclosed(_careers.history(person),person,person,now+_unit.start):
			if event.op in ["education","evaluation","trust"] and event.until>now+_unit.start:
				experiences.append({"type":event.op,"source":event.id,"revision":event.revision,"since":event.since})
		return {"at":now,"experiences":experiences}
	if caller!="B4" or who.is_empty() or who!=_directory.seat(now): return {}
	var list: Dictionary = _directory.briefing(who,now)
	var profiles := {}
	for actor in list.people:
		if not _unit.plan.own.has(actor): continue
		var row: Dictionary = _unit.published_profile(_unit.plan.own[actor])
		if row.is_empty(): continue
		# Only pre-deployment public records. Current condition, unpublished
		# qualifications and current work never influence the selection.
		row.id = actor
		row.fields = list.people[actor].duplicate(true)
		row.name = row.fields.get("name",actor)
		row.erase("status")
		profiles[actor] = row
	var request := query.duplicate(true)
	request.summary = true
	request.erase("compare_with")
	# File references are paged by the existing B4 A2 view.
	return preload("career.gd").page(profiles,request,[run,branch,who])

func _can_command(actor: String) -> bool:
	return take("B2.conscious",[actor]) and _command_fit(actor)

func _command_fit(actor: String, cut := {}) -> bool:
	var body: Dictionary = _vital.reader.read(actor,["body_limits","stress_limits"],cut if not cut.is_empty() else take("E2.point")).get("facts",{})
	for field in ["body_limits","stress_limits"]:
		for item in body.get(field,{}).values():
			if "command" in item.get("blocks",[]): return false
	return true

func _post_certificate(actor: String, post: String, code: String) -> int:
	var now: int = take("E2.point").at
	var projection: Dictionary = _vital.reader.read(actor,["qualifications"]).get("facts",{}).get("qualifications",{})
	var scope := JSON.stringify(["post",post])
	var end := -1
	for row in projection.get("entries",[]):
		if row.code!=code: continue
		if row.since>now:
			if end>now: end = mini(end,row.since)
			_office.due(row.since,now)
			continue
		end = row.until if scope in row.scopes else -1
	return end

func eligibility() -> Dictionary:
	return {"current":_office.status,"held":_office.active_posts,"eligible":_office.eligible,"frontier":_office.frontier,"person":_office.person,
		"compatible":_office.compatible,"due":_office.due,"original":_files.emergency}

func term_change(after: int) -> Array:
	return _office.changes(after)

func membership(actor: String, post: String, now: int) -> Dictionary:
	return _office.member(actor,post,now)

func file_origin(actor: String, term_id: int, evidence: Array, historical: bool) -> Dictionary:
	return _files.origin(actor,term_id,evidence,take("E2.point").at,historical)

func _settle_office(cut: Dictionary, _serial: int) -> String:
	if not running(): return ""
	var before: int = _appointments.changes.size()
	if not _office.collect(cut): return "C2/expiry"
	var authorize: Callable = ports["D1.authorize_terms"]
	var batch: Array = authorize.call(cut,"explicit",{})
	for phase_name in ["explicit","succession"]:
		if phase_name=="succession": batch = authorize.call(cut,phase_name,{})
		for grant in batch:
			var outcome: String = _office.commit(grant,cut)
			authorize.call(cut,"record",{"id":grant.id,"outcome":outcome})
			if outcome!="" or phase_name!="succession": continue
			for row in grant.rows:
				var rule: Dictionary = take("G6.succession",[row.post])
				if rule.get("local_register",false) and not _files.register_for(row.actor,row.post,_office.status(row.post,cut.at),rule.documents[row.actor],cut.at):
					return "C2/appointment_document"
	for post in take("G6.visibility").posts:
		var recipient: Dictionary = _directory.holder(post,cut.at)
		if recipient.is_empty(): continue
		for document in take("D5.handover",[post,recipient.actor,recipient.term,cut.at]):
			if document.get("pending",false): continue
			if not _files.publish(document,cut.at): return "C2/handover_document"
	if before!=_appointments.changes.size():
		queue.request_round(true)
	return ""

func ready() -> String:
	_media = take("E3.media")
	return "" if not _media.is_empty() else "missing_file_work"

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
		rights.merge({"frontier":_appointments.frontier,"history_at":_appointments.history_at,"held_at":_appointments.held_at})
	if caller=="B1":
		rights.merge({"holder":_appointments.holder,"audience":_appointments.audience,
			"rebind":_appointments.rebind,"deposit":_appointments.deposit,"terms":_appointments.current_terms,
			"changes":_appointments.history,"deposited":_appointments.deposited})
	return rights

func _departure(actor: String, person: String) -> Dictionary:
	if _unit.plan.actors.get(actor)!=person: return {}
	return {"at":_unit.plan.reserves.get(actor,0),"points":take("E1.departure",[actor])}

func files(caller: String) -> Dictionary:
	if caller=="E3": return {"header":_files.header,"resolve":_files.resolve,"list_for":_files.list_for}
	return {"emergency":_files.emergency,"departure":_departure,"available":_files.available,"grant":_files.grant,"publish":_files.publish,"withdraw":_files.withdraw,
		"pending":_files.pending,"consume":_files.consume,
		"read":_read_file,"cancel_read":_cancel_file,"close_read":_close_file,"quote_read":_quote_file,"read_results":_file_results}

func _read_file(actor: String, term: int, mode: String, args: Dictionary, until: int) -> Dictionary:
	return _media.submit.call(actor,term,mode,args,until)

func _cancel_file(id: String, actor: String, term: int) -> String:
	return _media.cancel.call(id,actor,term)

func _close_file(actor: String, term: int, id: String, epoch: int) -> String:
	return _media.read_close.call(actor,term,id,epoch)

func _quote_file(actor: String, term: int, reference: String, version: int, part: int, at: int) -> Dictionary:
	return _media.quote.call(actor,term,reference,version,part,at)

func _file_results() -> Array:
	return _media.take.call()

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
	if caller=="D5": rights.merge({"formation":_directory.formation,"opening_holder":_opening_holder})
	if caller in ["D1","D5"]: rights.mandate = _office.status
	return rights

# D5 builds its seed from the selected deployment, before appointments
# are restored. A later casualty cannot rewrite the original recipient.
func _opening_holder(post: String) -> Dictionary:
	var origin: Dictionary = take("E2.point").duplicate()
	origin.at = 0
	origin.seq = 1
	for actor in _unit.plan.assigned:
		if _unit.plan.reserves.has(actor): continue
		var grant: Dictionary = _unit.plan.assigned[actor]
		if post not in grant.get("posts",[]): continue
		if not grant.get("mandates",{}).get(post,{}).get("known",true): return {}
		if not take("B2.opening_conscious",[actor]) or not _command_fit(actor,origin): return {}
		return {"actor":actor,"term":grant.term}
	return {}

func held_for_duty(post: String, original: Dictionary, through: int, point: Dictionary) -> Dictionary:
	if not at_evidence(point) or original.seq>point.seq or original.at>point.at:
		return {"error":"foreign_duty_boundary"}
	if not _appointments.accepts_frontier(original.at,original.seq,through):
		return {"error":"invalid_appointment_boundary"}
	var grant := {}
	for term in _appointments.changes:
		if term.since>original.at: continue
		var batch: Dictionary = term.get("batch",{})
		if batch.get("number",0)>through or batch.get("seq",0)>original.seq:
			continue
		if post in term.get("posts",[]) and term.get("mandates",{}).get(post,{}).get("known",true) and original.at<term.get("mandates",{}).get(post,{}).get("until",9223372036854775807):
			grant = term
		elif grant.get("actor")==term.actor:
			grant = {}
	if grant.is_empty() or original.at>=grant.get("until",9223372036854775807):
		return {}
	var cut := {"run":point.run,"at":original.at,"seq":original.seq}
	if not take("B2.conscious_at",[grant.actor,cut,point]) or not _command_fit(grant.actor,cut):
		return {}
	return {"actor":grant.actor,"term":grant.term}

func pending_duties(proof: Dictionary, post: String, caller: String) -> Array:
	if not running() or not approvals.has(caller): return []
	var actor: Dictionary = approvals[caller].call(proof.duplicate(true))
	var now: int = take("E2.point").at
	if actor.get("run")!=run or actor.get("until",0)<=now: return []
	if caller=="A2" and take("G6.visibility").seat!=post: return []
	var list: Array = take("D5.handover",[post,actor.observer,actor.term,now,false])
	return list.filter(func(item):return item.get("pending",false))

func emergency_player(post: String) -> Dictionary:
	var rule: Dictionary = take("G6.succession",[post])
	var actor: String = rule.get("player","")
	if actor=="" or not _unit.plan.own.has(actor) or post!=take("G6.visibility").seat: return {}
	var grant := term(actor)
	if grant.is_empty(): return {}
	var named := []
	for id in _unit.plan.own:
		if _unit.plan.own[id] in _unit.plan.allowed.get(post,[]): named.append(id)
	return {"actor":actor,"term":grant.term,"named":named,"until":grant.get("until",9223372036854775807)}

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
	return _unit.battle_files(proof,_appointments.history(),_qualifications.earned(),_careers.records,_qualifications.changes)

func seal_unit(proof: Dictionary) -> Dictionary:
	if stage!="settling" or proof.battle!=battle or proof.branch!=branch: return {"error":"foreign_conclusion"}
	return _unit.seal(proof,_appointments.history(),_qualifications.earned(),_careers.records,_qualifications.changes)

func term(actor: String) -> Dictionary:
	return _appointments.active(actor,take("E2.point").at)

func schema() -> Dictionary:
	var source := S.source(S.PHYSICAL+["identity","qualifications","pose","body_limits","stress_limits","injuries"],
		S.PLACE+["identity","pose","mass","body_limits","injuries"],true)
	return S.grant({"version":3,"fields":{"skills":{"type":TYPE_ARRAY,"writers":[]},"qualifications":{"type":TYPE_DICTIONARY,"restore_initial":true},
		"identity":{"type":TYPE_STRING,"writers":[]}}},
		{"read":["identity","qualifications","present","body_limits","stress_limits"],"write":["qualifications"],"propose":true,"bounded":true,
		"receive":true,"evidence":true,"exit":["person"],"creation":{"person":source}})

func _qualification_for(actor: String) -> Dictionary:
	return _qualifications.publication(_unit.plan.actors[actor],_unit.start)

func skills_at(actor: String, term_id: int, skills: Array, method: Dictionary, at: int) -> Dictionary:
	var grant: Dictionary = _appointments.active(actor,at)
	if grant.get("term")!=term_id:
		return {}
	if skills.is_empty():
		return {"until":9223372036854775807}
	var cut: Dictionary = take("E2.point")
	if at!=cut.at or not _unit.plan.actors.has(actor):
		return {}
	return _skill_at(actor,skills,method,cut)

func _skill_at(actor: String, skills: Array, method: Dictionary, cut: Dictionary) -> Dictionary:
	var row: Dictionary = _vital.reader.read(actor,["identity","qualifications"],cut)
	if row.status!="present" or row.facts.get("identity")!=_unit.plan.actors[actor]:
		return {}
	var expires: int = preload("qualifications.gd").last_valid(row.facts.get("qualifications",{}),skills,method,cut.at)
	if expires<cut.at:
		return {}
	return {"until":expires,"origin":{"at":cut.at,"seq":cut.seq},"person":row.facts.identity,
		"actor":actor,"method":method.duplicate(true),"skills":skills.duplicate()}

func _practice_at(actor: String, method: Dictionary, step: int, context: Dictionary, cut: Dictionary) -> Dictionary:
	if not _unit.plan.actors.has(actor):
		return {}
	var row: Dictionary = _vital.reader.read(actor,["identity"],cut)
	if row.status!="present" or row.facts.get("identity")!=_unit.plan.actors[actor]:
		return {}
	var duration: Dictionary = _qualifications.duration(row.facts.identity,method,step,context,cut.at+_unit.start,cut.seq)
	if duration.is_empty():
		return {}
	return {"actor":actor,"person":row.facts.identity,"method":method.duplicate(true),"step":step,
		"source":{"at":cut.at,"seq":cut.seq},"context":context.duplicate(),
		"duration_us":duration.duration_us,"version":duration.version}

func practice(actor: String, method: Dictionary, step: int, context: Dictionary, at: int) -> Dictionary:
	var cut: Dictionary = take("E2.point")
	return _practice_at(actor,method,step,context,cut) if cut.at==at else {}

func _earned_at(receipt: Array, point: Dictionary) -> Dictionary:
	var earned: Dictionary = take("E2.practice_record",[receipt,point])
	if earned.is_empty() or _unit.plan.actors.get(earned.actor)!=earned.person:
		return {}
	var context: Dictionary = earned.get("context",{})
	if not preload("../resources/personnel_catalog.gd").valid_practice_context(context):
		return {}
	return {"receipt":receipt.duplicate(),"person":earned.person,"activity":{
		"source":{"owner":"E3","id":JSON.stringify([battle,earned.branch,receipt])},"method":earned.method,"step":earned.step,"context":context,
		"work_us":earned.work_us,"completed":true,"finished_us":earned.at+_unit.start}}

func record_practice(receipt: Array) -> bool:
	var point: Dictionary = take("E2.point")
	var record := _earned_at(receipt,point)
	return not record.is_empty() and _qualifications.award(receipt,record.person,record.activity)

func practice_receipt(receipt: Array, point: Dictionary) -> bool:
	if not at_evidence(point):
		return false
	var record := _earned_at(receipt,point)
	return not record.is_empty() and _qualifications.contains(record)

func practice_origin(record: Dictionary, point: Dictionary) -> bool:
	if not at_evidence(point) or not record.get("source") is Dictionary:
		return false
	var source: Dictionary = record.source
	if not source.get("seq") is int or not source.get("at") is int or source.seq>point.seq or source.at>point.at:
		return false
	if not record.get("actor") is String or not record.get("method") is Dictionary or not record.get("step") is int:
		return false
	var cut := {"run":point.run,"at":source.at,"seq":source.seq}
	if not record.get("context") is Dictionary:
		return false
	return _practice_at(record.actor,record.method,record.step,record.context,cut)==record

func skill_origin(proof_data: Dictionary, at: Dictionary) -> bool:
	if not at_evidence(at) or not proof_data.get("actor") is String or not _unit.plan.actors.has(proof_data.actor):
		return false
	if not proof_data.get("origin") is Dictionary or not proof_data.origin.get("at") is int or not proof_data.origin.get("seq") is int:
		return false
	if not proof_data.get("skills") is Array or proof_data.skills.is_empty() or not proof_data.get("method") is Dictionary:
		return false
	var cut := {"run":at.run,"seq":proof_data.origin.seq,"at":proof_data.origin.at}
	if cut.seq>at.seq or cut.at>at.at:
		return false
	return _skill_at(proof_data.actor,proof_data.skills,proof_data.method,cut)==proof_data

func upgrade_professional_evidence(fragments: Dictionary, proof_data: Dictionary, _authenticated: bool) -> Dictionary:
	# Old world facts and request receipts remain immutable. Missing certified
	# projections are published by C2 on the next writable boundary.
	if fragments.has("C2.qualifications"): return {}
	fragments["C2.qualifications"] = {}
	fragments["C2.office"] = {"events":{},"changes":[],"unread":{}}
	fragments["C2.career"] = {"records":{},"pending":{},"outcomes":{},"certificates":{}}
	return {"fragments":fragments,"proof":proof_data}

func upgrade_opening(content: Dictionary) -> Dictionary:
	var initial = content.get("entities",{}).get("C2",{})
	var reinforcements = content.get("modules",{}).get("C2",{}).get("reinforcements",{})
	if not initial is Dictionary or not reinforcements is Dictionary:
		return {"error":"invalid_old_personnel_definition"}
	var bodies: Array = initial.values()
	for reserve in reinforcements.values():
		if not reserve is Dictionary or not reserve.get("body") is Dictionary:
			return {"error":"invalid_old_reserve"}
		bodies.append(reserve.body)
	for body in bodies:
		if not body is Dictionary or body.get("duties",[])!=[]:
			return {"error":"unresolved_old_duty_field"}
		body.erase("duties")
		body.erase("skills")
	return content

func restore_facts() -> String:
	if _import_origin!="prior_world":
		return ""
	var cut: Dictionary = take("E2.point")
	var groups := []
	for actor in _unit.plan.actors:
		var row: Dictionary = _vital.reader.read(actor,["identity","qualifications"],cut)
		if row.status in ["absent","retired"]:
			continue
		if row.status!="present" or row.facts.get("identity")!=_unit.plan.actors[actor]:
			return "C2/foreign_qualification_subject"
		if row.facts.has("qualifications"):
			continue
		var draft = _vital.reader.begin("qualification/"+actor,actor,"qualification_publication",cut)
		draft.set_fact(actor,"qualifications",_qualification_for(actor))
		groups.append(draft)
	if groups.is_empty():
		return ""
	var receipts: Dictionary = take("E2.restore_facts",[groups])
	var accepted: Dictionary = take("E2.point")
	if accepted.at!=cut.at or accepted.seq!=cut.seq+1:
		return "C2/qualification_boundary"
	for draft in groups:
		if receipts.get(draft,{}).get("status")!="applied":
			return "C2/qualification_publication"
		var row: Dictionary = _vital.reader.read(draft.subject,["qualifications"],accepted)
		if row.get("facts",{}).get("qualifications")!=_qualification_for(draft.subject):
			return "C2/qualification_publication"
	return ""

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	var mandate_issue: String = _office.reconcile(ports["D1.term_proof"],point)
	if mandate_issue!="": return mandate_issue
	for term in _appointments.changes:
		var batch: Dictionary = term.get("batch",{})
		if batch.is_empty(): continue
		if batch.seq>point.seq or term.since>point.at or not _unit.plan.actors.has(term.actor):
			return "foreign_appointment_boundary"
		var cut := {"run":point.run,"seq":batch.seq,"at":term.since}
		var row: Dictionary = _vital.reader.read(term.actor,["identity"],cut)
		if row.status!="present" or row.facts.get("identity")!=_unit.plan.actors[term.actor]:
			return "missing_appointment_attendance"
	for record in _qualifications.capture().values():
		if _earned_at(record.receipt,point)!=record:
			return "missing_practice_origin"
	for actor in _unit.plan.actors:
		var row: Dictionary = _vital.reader.read(actor,["identity","qualifications"],point)
		if row.status in ["absent","retired"]:
			continue
		if row.status!="present" or row.facts.get("identity")!=_unit.plan.actors[actor]:
			return "foreign_qualification_subject"
		if not row.facts.has("qualifications") and _import_origin!="prior_world":
			return "missing_qualification_origin"
		if row.facts.has("qualifications") and row.facts.qualifications!=_qualification_for(actor):
			return "inconsistent_qualification_origin"
	return ""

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
	var point: Dictionary = take("E2.point")
	var now: int = point.at
	var history: Array = _appointments.changes
	if op in ["rear","rear_original"]:
		var post: String = query.post
		if not _unit.plan.own.has(actor) or not _unit.plan.own.has(query.operator): return {}
		if query.item not in _unit.plan.rear.get(post,[]): return {}
		if op=="rear_original":
			if query.person!=_unit.plan.own[actor] or not cooperation("original",actor,term_id,query):
				return false
			return post in history[query.index].get("posts",[])
		if _appointments.holder(post,now)!=actor: return {}
		var current: Dictionary = _appointments.active(actor,now)
		if current.get("term")!=term_id: return {}
		return {"actor":actor,"person":_unit.plan.own[actor],"post":post,"term":term_id,
			"item":query.item,"operator":query.operator,"at":now}
	if op=="continuing":
		if not cooperation("original",actor,term_id,query): return false
		return not _appointments.active(actor,now).is_empty()
	if op=="signature_basis":
		var current: Dictionary = _appointments.active(actor,now)
		if current.get("term")!=term_id or not _unit.plan.actors.has(actor):
			return {}
		var frontier: int = history.back().get("batch",{}).get("number",0)
		return {"batch":current.get("batch",{}).duplicate(),"person":_unit.plan.actors[actor],"seq":point.seq,"through":frontier}
	if op=="original":
		var n: int = query.index
		if n<0 or n>=history.size() or query.at>now: return false
		var held: Dictionary = history[n]
		var actual: Array = held.get("posts",[]).filter(func(post): return held.get("mandates",{}).get(post,{}).get("known",true))
		if query.has("posts") and query.posts!=actual: return false
		if query.has("post") and query.post not in actual: return false
		if query.has("basis"):
			var basis: Dictionary = query.basis
			if basis.get("batch")!=held.get("batch",{}) or basis.get("person")!=_unit.plan.actors.get(actor):
				return false
			if not basis.get("seq") is int or not basis.get("through") is int or basis.seq>point.seq or basis.seq<held.get("batch",{}).get("seq",1):
				return false
			var held_batch: int = held.get("batch",{}).get("number",0)
			if basis.through<held_batch or not _appointments.accepts_frontier(query.at,basis.seq,basis.through):
				return false
			var original := {"run":point.run,"at":query.at,"seq":basis.seq}
			var body: Dictionary = _vital.reader.read(actor,["identity"],original)
			if body.status!="present" or body.facts.get("identity")!=basis.person:
				return false
		if held.actor!=actor or held.term!=term_id or held.since>query.at or held.get("until",9223372036854775807)<=query.at: return false
		for i in range(n+1,history.size()):
			var later: Dictionary = history[i]
			if later.actor!=actor: continue
			if later.since==query.at and query.has("basis"):
				return later.get("batch",{}).get("number",0)>query.basis.through
			return later.since>=query.at
		return true
	var grant: Dictionary = _appointments.active(actor,now)
	if grant.get("term")!=term_id: return -1
	if query.get("extraction",false) and not _unit.plan.own.has(actor): return -1
	if query.has("post") and _appointments.holder(query.post,now)!=actor: return -1
	return history.rfind(_appointments.terms[actor])
