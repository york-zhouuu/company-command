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
var _client
var _desk
var _frame_number := -1
var _inside := false
var _stopping := false
var _hold_new := false
var _asleep := false
var _last_issue := ""
var _rebuilding := false
var _detail_pending := ""
var _sample := Time.get_ticks_usec

func bind_client(owner) -> Callable:
	if _client!=null or owner!=get_tree().current_scene: return Callable()
	_client = owner
	_desk = preload("desk.gd").new(self,owner.library)
	owner.interrupted.connect(_interrupt)
	return _frame.bind(owner)

func device_reader(owner) -> Callable:
	return _read_hud.bind(owner) if owner==_client else Callable()

func _read_hud(instance: String, owner) -> Dictionary:
	if owner!=_client or _current==null or _current.run!=instance or _candidate!=null: return {}
	return _current.device(instance,"G2","X3.device_status")

func page(owner) -> Callable:
	if owner!=_client or _desk==null: return Callable()
	return _desk.attach()

func management_page(panel: Control) -> Callable:
	if _client==null or _desk==null or not is_instance_valid(panel) or not _client.is_ancestor_of(panel): return Callable()
	var script: Script = panel.get_script()
	if script==null or script.resource_path!=Product.MANAGEMENT_PAGE: return Callable()
	return _desk.manage(panel)

func unbind_client(owner) -> void:
	if owner!=_client: return
	owner.interrupted.disconnect(_interrupt)
	_desk.close()
	_desk = null
	_client = null

func _interrupt(stop: bool, sleeping: bool) -> void:
	_asleep = sleeping
	if not stop: return
	_stopping = true
	if _candidate!=null: _hold_new = true
	if not _inside and _switch_state!=Switch.COMMITTING: _stop_if_needed()

func _stop_if_needed() -> void:
	if not _stopping: return
	if _current!=null and _current.phase=="running" and _current.pause()!="paused": return
	_stopping = false

func _frame(number: int, clock: Callable, owner) -> Dictionary:
	if owner!=_client or _inside or number<=_frame_number: return {}
	_frame_number = number
	_sample = clock
	_inside = true
	_stop_if_needed()
	var transition := ""
	if not _asleep:
		if _candidate!=null:
			transition = continue_open(_candidate.run)
		elif _current!=null:
			_maintain()
	_stop_if_needed()
	_inside = false
	return _desk.summary(transition,_last_issue)

func _maintain() -> void:
	if _detail_pending!="":
		_resolve_detail(_detail_pending,Records.detail_status(_detail_pending))
		if _current==null or _detail_pending!="": return
	var id: String = _current.run
	if not _client.ready_for(id):
		if _current.phase=="running": _current.pause()
		if not _rebuilding:
			_client.discard(id)
			_rebuilding = true
		var issue: String = _client.prepare(id,_current.device(id,"G2","G6.scene"),false)
		if issue=="preparing": return
		_rebuilding = false
		if issue!="":
			_last_issue = issue
			_client.discard(id)
			return
		_client.show_run(id)
		_last_issue = ""
	if _current.phase!="running": return
	_last_issue = _current.essential()
	if _last_issue=="": _last_issue = _client.power_issue()
	if _last_issue!="":
		_current.pause()
		return
	_current.tick(ProjectSettings.get_setting("simulation/boundaries_per_frame",0))

func _close_current() -> void:
	if _current==null: return
	if _client!=null: _client.discard(_current.run)
	_current.close()
	_current = null
	_rebuilding = false
	_detail_pending = ""
	_last_issue = ""

func _ready_to_change() -> bool:
	return _switch_state==Switch.IDLE and _candidate==null and (_current==null or (not _current.locked() and not _current.has_offer()))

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
func _begin(content: Dictionary,saved: Dictionary,history: bool,reopening := {},selection := {},accept_local := false) -> Dictionary:
	if not selection.is_empty() and (Product.WRITE_VERSION!=4 or selection.get("kind") not in ["new","point"]):
		return {"status":"campaign_selection_unavailable","id":""}
	if _client==null: return {"status":"client_unavailable","id":""}
	if not _ready_to_change(): return {"status":"busy","id":""}
	var selected_sheet: bool = selection.has("preparation")
	if selected_sheet and (_current!=null or not selection.preparation is Dictionary or not _desk.manages(selection.preparation)):
		return {"status":"missing_preparation","id":""}
	var action := "restart" if not reopening.is_empty() else ("load" if not saved.is_empty() else "start")
	var restricted: bool = not saved.is_empty() and not history and Records.local_only(saved)
	if _current!=null or selected_sheet or (restricted and not accept_local):
		if not _desk.admit(action):
			return {"status":"only_this_battle" if restricted and not accept_local else "confirmation_required","id":"","only_this_battle":restricted}
	if _current!=null and not _current.settled_for_switch(): return {"status":"unsettled_boundary","id":""}
	_hold_new = _asleep or _stopping
	_restart_origin = reopening.duplicate(true)
	_desk.release_management()
	_candidate = Session.new(_store,_records,Product.BUILD,_sample)
	var issue: String = _candidate.start(content,saved,history,_restart_origin.get("origin",{}),selection)
	var id: String = _candidate.run
	if issue != "preparing":
		cancel_open(id)
	return {"status":issue,"id":id,"only_this_battle":_candidate!=null and _candidate.restricted()}

func cancel_open(id: String) -> String:
	if _switch_state!=Switch.IDLE: return "busy"
	if _candidate == null or _candidate.run != id:
		return "obsolete"
	_client.discard(id)
	_candidate.close()
	_candidate = null
	_hold_new = false
	_restart_origin.clear()
	return "cancelled"

func continue_open(id: String, budget := 1) -> String:
	return _advance_open(id,budget,false)

func _advance_open(id: String, budget: int, synchronous: bool) -> String:
	if _switch_state==Switch.COMMITTING: return "busy"
	if _candidate==null or _candidate.run!=id: return "obsolete"
	# An ambiguous first publication can only be queried at its original address.
	var lookup := _switch_state==Switch.LOOKUP
	_switch_state = Switch.COMMITTING
	var issue := "" if lookup else _prepare_swap(id,budget,synchronous)
	if issue=="":
		issue = _candidate.confirm_source()
	if issue!="":
		if issue=="root_unconfirmed":
			_switch_state = Switch.LOOKUP
			return issue
		_switch_state = Switch.IDLE
		if issue!="preparing": cancel_open(id)
		return issue
	_close_current()
	_current = _candidate
	_candidate = null
	_restart_origin.clear()
	_last_issue = _current.essential()
	if _last_issue=="" and not _client.ready_for(id): _last_issue = "missing_scene_version"
	if _current.phase!="history" and _last_issue=="": _last_issue = _client.power_issue()
	_current.commit_activation(_hold_new or _stopping or _asleep or _last_issue!="")
	_client.show_run(id)
	_switch_state = Switch.IDLE
	_hold_new = false
	return _current.phase

func _prepare_swap(id: String, budget: int, synchronous: bool) -> String:
	if _current!=null and (_current.locked() or _current.phase=="running" or _current.has_offer()): return "busy"
	if _current!=null and not _current.settled_for_switch(): return "unsettled_boundary"
	if _candidate.phase=="preparing":
		var issue: String = _candidate.progress(budget)
		if issue!="": return issue
	if _candidate.phase!="ready": return "obsolete"
	var resource: String = _client.prepare(id,_candidate.device(id,"G2","G6.scene"),synchronous)
	if resource!="": return resource
	if not _client.ready_for(id): return "missing_scene_version"
	_candidate.activate()
	var state: Dictionary = _candidate.status()
	if state.settlement_fault!="": return state.settlement_fault
	if not _restart_origin.is_empty():
		if _current==null or _current.run!=_restart_origin.instance: return "obsolete"
		var source: Dictionary = _current.restart_source()
		if source.get("origin")!=_restart_origin.origin: return source.get("error","restart/changed_origin")
		var changed: String = _candidate.check_reopening(source.origin,source.content)
		if changed!="": return changed
	return _candidate.essential()

func _sync_status() -> String:
	if not _ready_to_change(): return "busy"
	if _current != null and _current.phase == "running": return "requires_begin"
	return ""

func _switch(content: Dictionary, reopening := {}, selection := {}) -> String:
	var blocked := _sync_status()
	if blocked!="": return blocked
	return _complete(_begin(content,{},false,reopening,selection))

func _complete(ticket: Dictionary, accept_local := false) -> String:
	if ticket.status=="preparing" and ticket.get("only_this_battle",false) and not accept_local:
		cancel_open(ticket.id)
		return "only_this_battle"
	var result: String = ticket.status
	while result == "preparing":
		result = _advance_open(ticket.id,1,true)
		if result == "preparing": OS.delay_msec(1)
	return result

func pause() -> String:
	return "idle" if _current == null else _current.pause()

func resume() -> String:
	if _current==null: return "idle"
	if not _ready_to_change() or _asleep or _stopping or _client==null: return "busy"
	if not _client.ready_for(_current.run): return "missing_scene_version"
	_last_issue = _current.essential()
	if _last_issue=="": _last_issue = _client.power_issue()
	return _current.resume() if _last_issue=="" else _last_issue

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
	return {"status":"idle"} if _current==null or _detail_pending!="" else _current.history("B4",[at,role])

func outcome() -> Dictionary:
	return {"status":"idle"} if _current==null or _detail_pending!="" else _current.history("outcome")

func effect_history() -> Dictionary:
	return {"status":"idle"} if _current==null or _detail_pending!="" else _current.history("H5")

func casualty_history() -> Dictionary:
	return {"status":"idle"} if _current==null or _detail_pending!="" else _current.history("H4")

func memory_history() -> Dictionary:
	return {"status":"idle"} if _current == null or _detail_pending!="" else _current.history("B3")

func communication_history() -> Dictionary:
	return {"status":"idle"} if _current == null or _detail_pending!="" else _current.history("B1")

func closing_material_history() -> Dictionary:
	return {"status":"idle"} if _current==null or _detail_pending!="" else _current.history("H2")

func structure_history(seq: int, ids: Array) -> Dictionary:
	return {"status":"idle"} if _current==null or _detail_pending!="" else _current.history("E2",[seq,ids])

func perception_history() -> Dictionary:
	return {"status": "idle"} if _current == null or _detail_pending!="" else _current.history("B2")

func save(path) -> Error:
	if not _ready_to_change(): return ERR_BUSY
	return ERR_UNCONFIGURED if _current == null else _current.save(path)

func _exit_tree() -> void:
	if _candidate != null:
		_candidate.close()
	if _current != null:
		_current.close()

func load_slot(path: String, history := false, accept_local := false) -> String:
	var blocked := _sync_status()
	if blocked!="": return blocked
	return _complete(_load(Records.resolve(path,history,_store),history,path,accept_local),accept_local)

func begin_load(path: String, history := false) -> Dictionary:
	return _load(Records.resolve(path,history,_store),history,path)

func _load(saved: Dictionary, history: bool, source_slot = "", accept_local := false) -> Dictionary:
	if not saved.get("content") is Dictionary: return {"status":saved.get("error","invalid_or_unsupported_slot"),"id":""}
	var ticket := _begin(saved.content,saved,history,{},{},accept_local)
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
	return _complete(_load(Records.selected(slot,key,history),history,{"slot":slot},accept_local),accept_local)

func begin_selected(slot: String, key: String, history := false) -> Dictionary:
	return _load(Records.selected(slot,key,history),history,{"slot":slot})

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
	if not _ready_to_change() or _detail_pending!="": return {"error":"busy"}
	var receipt := _records.remove_detail(key)
	_resolve_detail(key,receipt.get("detail","unknown"))
	if receipt.get("detail")=="removed": receipt.merge(_records.reclaim(),true)
	return receipt

func _resolve_detail(key: String, state: String) -> void:
	if _current==null or not _current.reading(key): return
	if state=="unknown":
		if _detail_pending=="": _client.conceal()
		_detail_pending = key
		return
	if state=="removed":
		_close_current()
	elif _detail_pending!="":
		_detail_pending = ""
		if not _current.still_authorized(key) or Records.replay(key).has("error"): _close_current()
		else: _client.show_run(_current.run)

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
	if _switch_state!=Switch.IDLE or _candidate!=null: return "busy"
	if _current == null or instance != _current.run: return "obsolete"
	if _current.busy() or _current.has_offer(): return "busy"
	if not _desk.admit("leave"): return "confirmation_required"
	if _current.phase=="running": return "pause_first"
	if _current.phase=="settling":
		if acknowledged.is_empty(): return "confirm_"+_current.publication().state
		var issue: String = _current.confirm_loss(acknowledged)
		if issue!="": return issue
	elif not acknowledged.is_empty(): return "obsolete"
	_close_current()
	return "idle"
