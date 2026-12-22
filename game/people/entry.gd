extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"C2","after":["H1","E2"],
		"needs":["E2.read","E2.point","G6.visibility","G6.medical","B2.conscious","H4.prior"],
		"schema":schema,
		"give":{"roster":[["B1","D1","E5"],roster,1,true],
			"files":[["B3","E3"],files,1,true],
			"directory":[["D1","D5","B1"],directory,1,true],
			"player":[["B4"],player],
			"people":[["H4","E3"],medical,1,true],
			"actors":[["D4","E3","H4"],actors],
			"cooperation":[["D1"],cooperation],"term":[["D1"],term],
			"campaign":[["D4"],campaign]}}

var _vital = preload("../world/communication_view.gd").new()
var _appointments = preload("appointments.gd").new()
var _bodies = preload("body_register.gd").new()
var _files = preload("personal_files.gd").new()
var _directory
var _storage

func begin(_content: Dictionary, storage) -> String:
	_storage = storage
	return ""

func deploy(plan: Dictionary) -> String:
	var prior := {"owners":{"H4":{"prior":take("H4.prior")}}} if restoring else {}
	_bodies.medical = take("G6.medical")
	return _bodies.open(plan,_storage,battle,branch,prior)

func mount(content: Dictionary) -> String:
	parts["C2.attendance"] = _bodies
	_bodies.install(take("E2.read",[{"ids":actors().keys()}]),queue)
	var settings: Dictionary = content.get("modules",{}).get("C2",{})
	_vital.reader = take("E2.read",[{"ids":actors().keys()}])
	var error: String = _appointments.configure(settings.get("appointments",{}),_vital.alive)
	if error!="": return error
	parts["C2.appointments"] = _appointments
	parts["C2.files"] = _files
	error = _files.configure(settings,_person,_appointments,_storage)
	if error == "":
		_directory = preload("command_directory.gd").new(take("G6.visibility"),_appointments,_files,settings,ports["B2.conscious"])
	return error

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

func files(caller: String) -> Dictionary:
	if caller=="E3": return {"header":_files.header,"resolve":_files.resolve,"list_for":_files.list_for}
	return {"available":_files.available,"grant":_files.grant,"publish":_files.publish,"withdraw":_files.withdraw,
		"transfer":_files.transfer,"seal":_files.seal,"prior":_files.inherited}

func directory(caller: String) -> Dictionary:
	var rights := {"holder":_directory.holder}
	if caller=="B1": rights.merge({"groups":_directory.groups,"deadline":_directory.deadline})
	if caller in ["D1","D5"]: rights.merge({"seat":_directory.seat,"certified":_directory.certified})
	if caller=="D1": rights.merge({"controls":_directory.controls,"briefing":_directory.briefing})
	if caller=="D5": rights.formation = _directory.formation
	return rights

func player() -> Dictionary:
	return _directory.player_access()

func medical(caller: String) -> Dictionary:
	var data := {"medical":_bodies.medical,"bindings":_bodies.bindings.duplicate(),"actors":actors()}
	if caller=="H4":
		data.merge({"previous":_bodies.previous.duplicate(),"seal":_bodies.seal,"expected":_bodies.expected})
	return data

func actors() -> Dictionary:
	return _bodies.actors.duplicate()

func term(actor: String) -> Dictionary:
	return _appointments.active(actor,take("E2.point").at)

func campaign() -> String:
	return _bodies.campaign

func schema() -> Dictionary:
	var source := S.source(S.PHYSICAL+["identity","skills","duties","pose","body_limits","stress_limits","injuries"],
		S.PLACE+["identity","duties","pose","mass","body_limits","injuries"],true)
	return S.grant({"version":2,"fields":{"skills":{"type":TYPE_ARRAY},"identity":{"type":TYPE_STRING,"writers":[]}}},
		{"read":["identity","skills","duties","present","body_limits"],"write":["skills"],"propose":true,"bounded":true,
		"receive":true,"evidence":true,"creation":{"person":source}})

func collect() -> void:
	_bodies.collect()

# The appointment sequence disambiguates changes at identical simulation times.
func cooperation(op: String, actor: String, term_id: int, query: Dictionary):
	if op=="listen":
		_appointments.changed = query.change
		return true
	var now: int = take("E2.point").at
	var history: Array = _appointments.changes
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
	if query.has("post") and _appointments.holder(query.post,now)!=actor: return -1
	if not query.get("skills",[]).is_empty():
		var skills: Array = _person(actor).read(actor,["skills"]).get("facts",{}).get("skills",[])
		for skill in query.skills:
			if skill not in skills: return -1
	return history.rfind(grant)

# Only an issued document creates something a recipient can actually read.
func _appoint(actor: String, grant: Dictionary, at: int) -> bool:
	var assignment := grant.duplicate(true)
	var notice: Dictionary = assignment.get("notice",{})
	assignment.erase("notice")
	if not _appointments.appoint(actor,assignment,at): return false
	if not notice.is_empty():
		_files.publish(notice,at)
	return true
