extends "../runtime/participant.gd"

func manifest() -> Dictionary:
	return {"id":"B4","after":["D4"],"roles":["end_display"],
		"needs":["B3.desk","C2.profile","C2.emergency_player","B3.emergency","D1.appointment","E1.opening","C2.player","G6.visibility","E2.point","E2.outward","B1.contacts","B2.exterior","B3.briefing","D1.choices","D4.goals","D5.board","D5.restrictions","H2.surface"],
		"check":[{"source":"E2","version":1,"use":"motion","fields":["motion"],"request":_motion_request},"D4","D5","B2",{"source":"B3","version":1,"use":"briefing","fields":["briefing"]},
			{"source":"B1","version":1,"use":"reports","fields":["reports","coverage"]}],"history":service.history,
		"import_prior":import_prior,
		"give":{"desk":[["A2"],desk],"emergency":[["A2"],emergency],"available":[["D5"],service.available],
			"changed":[["D5"],service.changed],
			"view":[["A1","A2","A3","A4","F3"],service.access,1,true]}}

var service = preload("service.gd").new()
var _adopted := {}
var _baseline := {}
var _scope := {}
var _contact := -1
var _import_opening := false

func desk(request: Dictionary) -> Dictionary:
	if not running() or not queue.public_boundary() or not service.grants(request.get("grant","")): return {"status":"unavailable"}
	var seat: Dictionary = take("C2.player").seat.call(take("E2.point").at)
	if seat.is_empty(): return {"status":"unavailable"}
	var data := request.duplicate(true)
	data.erase("grant")
	if data.get("op")=="profiles":
		data.erase("op")
		return take("C2.profile",[seat,data])
	return take("B3.desk",[seat,data])

func emergency(request: Dictionary) -> Dictionary:
	if not running() or not queue.public_boundary() or not service.grants(request.get("grant","")): return {"status":"unavailable"}
	if not take("C2.player").seat.call(take("E2.point").at).is_empty(): return {"status":"unavailable"}
	var post: String = take("G6.visibility").seat
	var scope: Dictionary = take("C2.emergency_player",[post])
	if scope.is_empty(): return {"status":"unavailable"}
	scope.emergency = true
	var data := request.duplicate(true)
	data.erase("grant")
	data.post = post
	if data.get("op") in ["designation","recognize","acknowledge"]: return take("D1.appointment",[scope,data])
	return take("B3.emergency",[scope,data])

func mount(_content: Dictionary) -> String:
	if restoring and previous.get("B4",{}).get("legacy",false):
		if _import_origin!="opening" or previous.B4!={"legacy":true}: return "missing_opening_grant"
		_import_opening = true
	if restoring and previous.get("B4",{}).get("legacy",false) != true and previous.get("B4",{}).get("branch") != source_branch:
		return "foreign_branch"
	parts.B4 = service
	var content: Dictionary = take("G6.visibility")
	content.map.extraction = take("E1.opening").zones
	var error: String = service.install(queue.bind("B4",service),content,{
		"directory":take("C2.player"),"contacts":take("B1.contacts"),"reports":ports["B3.briefing"],
		"orders":ports["D5.board"],"restrictions":ports["D5.restrictions"],"goals":ports["D4.goals"],
		"surface":ports["H2.surface"],"outward":take("E2.outward"),"exterior":take("B2.exterior"),
		"time":ports["E2.point"],"settled":queue.public_boundary,"authority":take("D1.choices")},branch)
	return error

func end_display() -> Dictionary:
	return service.end_display()

func ready() -> String:
	queue.after_settlement(service.advance,"display","D4.goals")
	return ""

func phase(next: String) -> void:
	super.phase(next)
	if parts.has("B4"): service.set_phase(next)

func proof(saved: Dictionary) -> Dictionary:
	if _import_opening and stage=="preparing" and saved.B4.basis.is_empty(): return {"opening":true}
	if saved.B4.basis.is_empty() or saved.B4.branch != branch: return {"error":"missing_player_boundary"}
	_adopted = saved.B4.adopted
	_baseline = saved.B4.baseline
	_scope = saved.B4.scope
	_contact = saved.B4.contact_revision
	return {"adopted":_adopted,"baseline":_baseline,"contact":_contact,"scope":_scope}

func _motion_request() -> Dictionary:
	return {} if _import_opening and stage=="preparing" else {"scope":_scope}

func reconcile(inputs: Dictionary,_cut: Dictionary) -> String:
	if _import_opening and stage=="preparing": return ""
	var sources := {"E2":"motion","D4":"goals","D5":"orders","B3":"briefing","B1":"reports","B2":"observations"}
	if _contact != inputs.B1.coverage: return "contact_revision"
	for id in sources:
		var label: String = sources[id]
		var item: Dictionary = inputs[id][label]
		var scope := {"purpose":"public"} if id=="D4" else _scope
		if item.scope != scope: return "foreign_scope/" + label
		if item.confirmed!=_adopted.get(label) or item.rows!=_baseline.get(label):
			return "unconfirmed/" + label
	return ""

func import_prior(saved: Dictionary, _versions: Dictionary, _storage) -> Dictionary:
	if saved.owners.has("B4"):
		if not saved.has("terminal") and not saved.has("checkpoint"): return {}
		if saved.owners.B4.has("legacy") or not saved.has("contact_revision"): return {}
		saved.owners.B4.contact_revision = saved.contact_revision
		return saved
	var modules: Dictionary = saved.content.get("modules",{})
	if modules.get("E1",{}).get("player_post","")!="" or not modules.get("D5",{}).get("initial",[]).is_empty() or not modules.get("D4",{}).get("objectives",[]).is_empty(): return {}
	for id in ["D1.command","E2.disclosure","D3","D4","D5"]:
		saved.empty_evidence[id] = "B4"
	var messages: Dictionary = saved.owners.get("B1",{})
	if not messages.get("working",{}).is_empty() or not messages.get("waiting",[]).is_empty(): return {}
	if not messages.get("sharing",{}).get("latest",{}).is_empty() or not messages.get("records",{}).get("originals",{}).is_empty(): return {}
	for book in saved.owners.get("B2",{}).get("books",{}).values():
		if not book.get("contacts",{}).is_empty(): return {}
	saved.opening_boundary = true
	saved.owners.B4 = {"legacy":true}
	return saved

func collect() -> void:
	service.collect()
