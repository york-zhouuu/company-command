extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"B2","after":["G3","D2"],
		"needs":["E2.action_proof","D2.action_proof","E3.action_proof",{"name":"E2.senses","version":2},"E2.point",
			{"name":"E2.observation","version":2},{"name":"E2.surface","version":2},"G6.visibility","D2.feedback","E3.feedback","B1.heard","G3.sync"],
		"schema":schema,"history":service.history,
		"import_prior":import_prior,
		"give":{"action_proof":[["B3"],action_proof,1,true],"profile":[["E3","D1","B3"],_observers.profile],
			"conscious":[["C2","B3","D1"],conscious],"conscious_at":[["C2","D1"],conscious_at],"opening_conscious":[["C2"],opening_conscious],
			"register":[["B1","E3"],service.bind_reading],
			"personal":[["B3","C5","D3"],personal,1,true],
			"patch":[["B3"],service.local_surface],
			"attendance":[["B3"],actors],
			"exterior":[["B4"],service.external_readers]}}

var _observers = preload("observers.gd").new()
var service = preload("service.gd").new()
var _access := {}
var _grants = preload("../runtime/credentials.gd").new()

func mount(content: Dictionary) -> String:
	parts.B2 = service
	var error: String = _observers.open(take("E2.senses"),take("E2.point"))
	if error!="": return error
	_access = take("E2.observation",[_observers.light_at,_observers.ranges])
	if _access.is_empty(): return "E2/missing_observation"
	queue.after_settlement(_observe)
	return service.install(_reader,queue.bind("B2",service),content.get("modules",{}).get("B2",{}),restoring)

func ready() -> String:
	# B1 is mounted after B2. Bind its receipt before restoring any window.
	var settings: Dictionary = take("G6.visibility")
	var surface: Callable = take("E2.surface")
	var heard: Callable = take("B1.heard")
	if not settings.get("rules") is Dictionary or settings.rules.is_empty():
		return "B2/missing_visibility_rules"
	if not surface.is_valid(): return "B2/missing_surface"
	if not heard.is_valid(): return "B2/missing_receipt"
	return service.connect_owners(settings.rules,surface,{"heard":heard,"point":ports["E2.point"],"attendance":_observers.attendance,
		"conditions":_observers.conditions,"windows":_observers.windows,"begin":_access.begin,"finish":_access.finish,"changed":_access.changed,
		"G3":_access.observe,"D2":_access.feedback.bind(take("D2.feedback")),
		"E3":_access.feedback.bind(take("E3.feedback"))})

func _reader(request: Dictionary):
	var approved = _observers.approve(request,take("E2.point"))
	return _access.reader.call(approved) if approved is Dictionary else null

func _observe(cut: Dictionary, serial: int) -> String:
	var error: String = take("G3.sync")
	if error == "": error = _observers.refresh(cut)
	return service.observe_boundary(cut,serial) if error == "" else error

func actors() -> Array:
	return _observers.attendance().keys()

func conscious(actor: String) -> bool:
	return _observers.conditions(actor,take("E2.point")).get("awake",false)

func opening_conscious(actor: String) -> bool:
	var origin: Dictionary = take("E2.point").duplicate()
	origin.at = 0
	origin.seq = 1
	return _observers.conscious_at(actor,origin)

func conscious_at(actor: String, cut: Dictionary, point: Dictionary) -> bool:
	return at_evidence(point) and _observers.conscious_at(actor,cut)

func _resolve(proof: Dictionary, caller: String) -> Dictionary:
	if not running() or not approvals.has(caller): return {}
	var approved = approvals[caller].call(proof.duplicate(true))
	if not approved is Dictionary or approved.get("run")!=run or _observers.profile(approved.get("observer","")).is_empty(): return {}
	return {"actor":approved.observer,"term":approved.get("term",0),"run":run}

func personal(proof: Dictionary, version: int, caller: String):
	var current := _resolve.bind(proof.duplicate(true),caller)
	var scope := _resolve(proof,caller)
	var permit = _grants.issue("B2",caller,version,scope,["personal"],current)
	if permit == null: return null
	return service.bind_use(scope.actor,caller,version,func(): return scope.actor if permit.current() else "")

func phase(next: String) -> void:
	super.phase(next)
	service.set_phase(next)

func close() -> void:
	_grants.close()
	_observers.close()
	_access.clear()
	super.close()

func proof(saved: Dictionary) -> Dictionary:
	var active := {}
	var streams := {}
	var state: Dictionary = saved.B2
	for actor in state.books:
		var book: Dictionary = state.books[actor]
		active[actor] = book.active
		var page: Dictionary = book.B3
		streams[JSON.stringify([actor,0,"B2"])] = {"cursor":page.cursor,"used":page.offset>0}
	return {"active":active,"streams":streams,"observations":Edition.receipt(state.exterior.edition)}

func schema() -> Dictionary:
	return S.grant({"version":2},{"read":[],"personal":true,"senses":S.SIGNALS})

func import_prior(saved: Dictionary, _versions: Dictionary, _storage) -> Dictionary:
	if saved.owners.get("B2",{}).has("legacy_boundary"): return {}
	if saved.owners.has("B2"): return saved
	if saved.agenda.has("round"): return {}
	saved.owners.B2 = {"legacy_boundary":true}
	saved.empty_evidence["E3.attention"] = "B2"
	return saved

func collect() -> void:
	service.collect()

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if caller!="B3" or not at_evidence(point) or request.field not in ["action_trace","signal_cue","control_samples"]: return false
	var page: Dictionary = _evidence_own.B2.books.get(request.actor,{}).get("B3",{})
	for row in page.get("rows",[]):
		if row.id==request.id: return row.get(request.field)==request.link
	return false

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	for actor in _evidence_own.B2.books:
		var page: Dictionary = _evidence_own.B2.books[actor].B3
		for row in page.rows:
			for field in ["action_trace","signal_cue"]:
				if not row.has(field): continue
				var trace: Dictionary = row[field]
				if not trace.has_all(["action","step","version"]): return "unknown_trace"
				if field=="action_trace" and (trace.action.begins_with("joint/") or trace.action.begins_with("E3.walk/")):
					var source := "D2" if trace.get("outcome") in ["blocked","waiting"] else "E3"
					if not take(source+".action_proof",[point,{"actor":actor,"trace":trace}]): return "motion_feedback"
				else:
					var ref: Array = page.get("action_sources",{}).get(row.id,[])
					if not take("E2.action_proof",[point,{"effect":ref,"actor":actor,"field":field,"link":trace}]): return "unconfirmed_signal"
	return ""
