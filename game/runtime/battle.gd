extends Node
## Autoload. Map content cannot supply code, workers, or a world port.
const Session = preload("session.gd")
const Vault = preload("vault.gd")
const Records = preload("../persistence/records.gd")
const Product = preload("../product.gd")
var _records := Records.new()
var _current
var _candidate
var _restart_origin := {}
enum Switch { IDLE, COMMITTING, LOOKUP }
var _switch_state := Switch.IDLE
var _store = Vault.new()
var _preparation
var _management := ""

func select_force(selection: Dictionary, definition := {}) -> Dictionary:
	if _current!=null or _candidate!=null or _switch_state!=Switch.IDLE: return {"status":"busy"}
	_management = ""
	_preparation = preload("../persistence/preparation.gd").new()
	if not _preparation.select(selection,definition,preload("../persistence/campaign.gd").new()): return {"status":"read_only"}
	_management = Vault.identity()
	return {"status":"selected","credential":_management}

func prepare_personnel(credential: String, branch: String, previous: int, batch: String, requests: Array) -> Dictionary:
	if _management=="" or _management!=credential or _candidate!=null or _current!=null: return {"status":"unavailable"}
	return _preparation.edit(branch,previous,batch,requests)

func prepared_personnel(credential: String, reference: Dictionary) -> Dictionary:
	if _management=="" or _management!=credential: return {"status":"unavailable"}
	return _preparation.view(reference)

func _process(_delta: float) -> void:
	if _current != null:
		_current.tick(ProjectSettings.get_setting("simulation/boundaries_per_frame", 0))

func status() -> Dictionary:
	var info: Dictionary = {"phase": "idle"} if _current == null else _current.status()
	if _candidate!=null: info.candidate = _candidate.run
	if _switch_state==Switch.LOOKUP: info.opening = "root_unconfirmed"
	return info

func open(content: Dictionary, selection := {}) -> String:
	return _switch(content,{},selection)

func begin_open(content: Dictionary, selection := {}) -> Dictionary:
	return _begin(content,{},false,{},selection)

# Public choices cannot supply a fixed time for a restart or a saved origin.
func _begin(content: Dictionary,saved: Dictionary,history: bool,reopening := {},selection := {}) -> Dictionary:
	if not selection.is_empty() and (Product.WRITE_VERSION!=4 or selection.get("kind") not in ["new","point"]):
		return {"status":"campaign_selection_unavailable","id":""}
	if _switch_state!=Switch.IDLE: return {"status":"busy","id":""}
	if _current != null and (_current.busy() or _current.phase=="settling"): return {"status":"busy","id":""}
	if _candidate != null:
		_candidate.close()
	_restart_origin = reopening.duplicate(true)
	_management = ""
	_preparation = null
	_candidate = Session.new(_store,_records,Product.BUILD)
	var issue: String = _candidate.start(content,saved,history,_restart_origin.get("origin",{}),selection)
	var id: String = _candidate.run
	if issue != "preparing":
		cancel_open(id)
	return {"status":issue,"id":id,"only_this_battle":_candidate!=null and _candidate.restricted()}

func cancel_open(id: String) -> String:
	if _switch_state!=Switch.IDLE: return "busy"
	if _candidate == null or _candidate.run != id:
		return "obsolete"
	_candidate.close()
	_candidate = null
	_restart_origin.clear()
	return "cancelled"

func continue_open(id: String, budget := 1) -> String:
	if _switch_state==Switch.COMMITTING: return "busy"
	if _candidate == null or _candidate.run != id:
		return "obsolete"
	if _current != null and (_current.busy() or _current.phase=="settling"): return "busy"
	var issue := ""
	if _candidate.phase=="preparing":
		issue = _candidate.progress(budget)
		if issue == "preparing": return issue
		if issue!="":
			cancel_open(id)
			return issue
		_candidate.activate()
	var state: Dictionary = _candidate.status()
	if state.settlement_fault != "":
		cancel_open(id)
		return state.settlement_fault
	if not _restart_origin.is_empty():
		var source := _restart(_restart_origin.instance)
		if source.get("origin") != _restart_origin.origin:
			cancel_open(id)
			return source.get("error","restart/changed_origin")
		issue = _candidate.check_reopening(source.origin,source.content)
		if issue != "":
			cancel_open(id)
			return issue
	_switch_state = Switch.COMMITTING
	issue = _candidate.confirm_source()
	if issue!="":
		_switch_state = Switch.LOOKUP if issue=="root_unconfirmed" else Switch.IDLE
		if _switch_state==Switch.IDLE: cancel_open(id)
		return issue
	var retired = _current
	if retired != null: retired.close()
	_current = _candidate
	_candidate = null
	_restart_origin.clear()
	_current.commit_activation()
	_switch_state = Switch.IDLE
	return _current.phase

func _sync_status() -> String:
	if _switch_state!=Switch.IDLE or (_current != null and (_current.busy() or _current.phase=="settling")): return "busy"
	if _current != null and _current.phase == "running": return "requires_begin"
	return ""

func _switch(content: Dictionary, reopening := {}, selection := {}) -> String:
	var blocked := _sync_status()
	if blocked!="": return blocked
	return _complete(_begin(content,{},false,reopening,selection))

func _complete(ticket: Dictionary, accept_local := false) -> String:
	if ticket.get("only_this_battle",false) and not accept_local:
		cancel_open(ticket.id)
		return "only_this_battle"
	var result: String = ticket.status
	while result == "preparing":
		result = continue_open(ticket.id)
		if result == "preparing": OS.delay_msec(1)
	return result

func pause() -> String:
	return "idle" if _current == null else _current.pause()

func resume() -> String:
	return "idle" if _current == null else _current.resume()

func request_finish(reason: String) -> Dictionary:
	if _switch_state!=Switch.IDLE or _candidate!=null: return {"error":"busy"}
	return {"error":"idle"} if _current==null else _current.request_finish(reason)

func cancel_finish(token: String) -> String:
	if _switch_state!=Switch.IDLE: return "busy"
	return "idle" if _current==null else _current.cancel_finish(token)

func confirm_finish(token: String) -> String:
	if _switch_state!=Switch.IDLE or _candidate!=null: return "busy"
	return "idle" if _current==null else _current.confirm_finish(token)

func retry_finish() -> String:
	if _switch_state!=Switch.IDLE or _candidate!=null: return "busy"
	return "idle" if _current==null else _current.retry_finish()

func player_history(at: int, role: String) -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("B4",[at,role])

func outcome() -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("outcome")

func effect_history() -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("H5")

func casualty_history() -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("H4")

func memory_history() -> Dictionary:
	return {"status":"idle"} if _current == null else _current.history("B3")

func communication_history() -> Dictionary:
	return {"status":"idle"} if _current == null else _current.history("B1")

func closing_material_history() -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("H2")

func structure_history(seq: int, ids: Array) -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("E2",[seq,ids])

func perception_history() -> Dictionary:
	return {"status": "idle"} if _current == null else _current.history("B2")

func save(path: String) -> Error:
	return ERR_UNCONFIGURED if _current == null else _current.save(path)

func _exit_tree() -> void:
	if _candidate != null:
		_candidate.close()
	if _current != null:
		_current.close()

func load_slot(path: String, history := false, accept_local := false) -> String:
	var blocked := _sync_status()
	if blocked!="": return blocked
	return _complete(begin_load(path,history),accept_local)

func begin_load(path: String, history := false) -> Dictionary:
	return _load(Records.resolve(path,history,_store),history,path)

func _load(saved: Dictionary, history: bool, source_slot := "") -> Dictionary:
	if not saved.get("content") is Dictionary: return {"status":saved.get("error","invalid_or_unsupported_slot"),"id":""}
	var ticket := _begin(saved.content,saved,history)
	if ticket.status=="preparing" and not history: _records.remember(ticket.id,saved,source_slot)
	return ticket

func _withheld() -> String:
	if _current==null or _current.phase!="settling": return ""
	if Product.WRITE_VERSION!=4: return _current.publication().get("lookup","")
	return Vault.end_id(_current.battle,_current.branch)

func saves(offset: int, count: int, selected_id := "") -> Dictionary:
	if _switch_state!=Switch.IDLE: return {"error":"busy"}
	if Product.WRITE_VERSION!=4: return {"error":"list_unavailable"}
	return Records.page(offset,count,selected_id,_withheld())

func load_selected(slot: String, key: String, history := false, accept_local := false) -> String:
	var blocked := _sync_status()
	if blocked!="": return blocked
	return _complete(begin_selected(slot,key,history),accept_local)

func begin_selected(slot: String, key: String, history := false) -> Dictionary:
	return _load(Records.selected(slot,key,history),history,slot)

func begin_history(key: String) -> Dictionary:
	if key!="" and key==_withheld(): return {"status":"publication_unconfirmed","id":""}
	if Product.WRITE_VERSION!=4: return {"status":"history/unavailable","id":""}
	return _load(Records.replay(key),true)

func _legacy_key(key: String) -> bool:
	if key.begins_with("campaign/"): return true
	return Vault.valid_key(key) and Vault.probe(Vault.POINTS+key).has("absent")

func result(key: String) -> Dictionary:
	if key!="" and key==_withheld(): return {"error":"publication_unconfirmed"}
	var raw := preload("../persistence/archive.gd").legacy_result(key,_store) if _legacy_key(key) else Records.result(key)
	return preload("../visibility/service.gd").debrief(raw)

# This key is the same published result right as result(). Each lookup
# reopens that record, even without a current battle or a retained replay.
func personnel(key: String, person := "") -> Dictionary:
	if key!="" and key==_withheld(): return {"error":"publication_unconfirmed"}
	var source: Dictionary
	if not _legacy_key(key): source = Records.personnel(key)
	else: source = preload("../persistence/archive.gd").legacy_personnel(key,_store)
	return preload("../people/unit.gd").consult(source,person)

func personnel_page(key: String, query: Dictionary) -> Dictionary:
	if key=="" or key==_withheld(): return {"error":"publication_unconfirmed"}
	var source := Records.personnel(key) if not _legacy_key(key) else preload("../persistence/archive.gd").legacy_personnel(key,_store)
	var prior := {}
	if query.has("compare_with"):
		var other = query.compare_with
		if not other is String or other=="" or other==_withheld(): return {"error":"publication_unconfirmed"}
		prior = Records.personnel(other) if not _legacy_key(other) else preload("../persistence/archive.gd").legacy_personnel(other,_store)
		if prior.is_empty() or prior.has("error"): return {"error":"unavailable_comparison"}
	return preload("../people/unit.gd").query(source,query,prior)

func clear_history(key: String) -> Dictionary:
	if Product.WRITE_VERSION!=4: return {"error":"history/unavailable"}
	if _switch_state!=Switch.IDLE or (_current!=null and (_current.busy() or _current.phase=="settling")):
		return {"error":"busy"}
	var receipt := _records.remove_detail(key)
	if receipt.get("detail")!="removed": return receipt
	if _candidate!=null and _candidate.reading(key): cancel_open(_candidate.run)
	if _current!=null and _current.reading(key):
		_current.close()
		_current = null
	receipt.merge(_records.reclaim(),true)
	return receipt

func _restart(instance: String) -> Dictionary:
	if _switch_state!=Switch.IDLE: return {"error":"busy"}
	if _current == null or instance != _current.run: return {"error":"obsolete"}
	return _current.restart_source()

func restart(instance: String) -> String:
	var source := _restart(instance)
	if source.has("error"): return source.error
	return _switch(source.content,{"instance":instance,"origin":source.origin})

func begin_restart(instance: String) -> Dictionary:
	var source := _restart(instance)
	if source.has("error"): return {"status":source.error,"id":""}
	return _begin(source.content,{},false,{"instance":instance,"origin":source.origin})

func leave(instance: String, acknowledged := {}) -> String:
	if _switch_state!=Switch.IDLE: return "busy"
	if _current == null or instance != _current.run: return "obsolete"
	if _current.busy(): return "busy"
	if _current.phase=="settling":
		if acknowledged.is_empty(): return "confirm_"+_current.publication().state
		var issue: String = _current.confirm_loss(acknowledged)
		if issue!="": return issue
	elif not acknowledged.is_empty(): return "obsolete"
	if _candidate != null: cancel_open(_candidate.run)
	_current.close()
	_current = null
	return "idle"
