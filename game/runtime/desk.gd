extends RefCounted
## X4. The menu gets page-bound operations and opaque choices, never an archive or a participant.
const Records = preload("../persistence/records.gd")
const Vault = preload("vault.gd")
var _battle
var _library
var _generation := 0
var _choices := {}
var _plan := {}
var _request := {}
var _preparation
var _editor := 0
var _end_token := ""
var _handling := false
var _admission := ""

# Consumed immediately by the common Battle entry in the same stack, before preparation.
func admit(action: String) -> bool:
	if not _handling or _admission!=action: return false
	_admission = ""
	return true

func manages(ref: Dictionary) -> bool:
	return _preparation!=null and _choices.values().has(ref) and _preparation.view(ref).get("status")=="available"

func _init(battle, library) -> void:
	_battle = battle
	_library = library

func _identity() -> Array:
	var live = _battle._current
	var pending = _battle._candidate
	return ["" if live==null else live.run,"idle" if live==null else live.phase,"" if pending==null else pending.run,_battle._switch_state,_battle._detail_pending]

func summary(transition := "", issue := "") -> Dictionary:
	var live = _battle._current
	var keys := _identity()
	var info := {"scope":keys,"phase":keys[1],"loading":keys[2]!="","lookup":keys[3]==_battle.Switch.LOOKUP,
		"issue":issue,"transition":transition,"blocked":false,"locked":false,"fresh":false,"at":0,"publication":""}
	if live!=null:
		var state: Dictionary = live.status()
		info.at = state.at
		info.locked = live.locked()
		info.fresh = live.fresh_only()
		info.blocked = keys[4]!=""
		info.local_only = state.only_this_battle
		info.publication = state.publication.get("state","")
		if state.settlement_fault!="": info.issue = "settlement_fault"
	return info

func attach() -> Callable:
	_generation += 1
	return dispatch.bind(_generation,_identity())

func close() -> void:
	_generation += 1
	_reset()
	_battle = null
	_library = null

func _reset() -> void:
	_choices.clear()
	_request.clear()
	_plan.clear()
	release_management()

func release_management() -> void:
	_editor += 1
	_preparation = null

func manage(panel: Control) -> Callable:
	if _preparation==null or not panel.is_visible_in_tree(): return Callable()
	_editor += 1
	panel.tree_exiting.connect(_revoke.bind(_editor),CONNECT_ONE_SHOT)
	return _personnel.bind(weakref(panel),_generation,_editor)

func _revoke(editor: int) -> void:
	if _editor==editor: _editor += 1

func _personnel(action: String, data: Dictionary, panel: WeakRef, page: int, editor: int) -> Dictionary:
	if editor!=_editor or page!=_generation or _preparation==null or _handling: return {"error":"obsolete"}
	var control = panel.get_ref()
	if control==null or not control.is_visible_in_tree() or not _battle._client.is_ancestor_of(control): return {"error":"obsolete"}
	if _battle._current!=null or not _battle._ready_to_change(): return {"error":"busy"}
	match action:
		"plans": return _revisions(data.offset)
		"sheet":
			var ref: Dictionary = _choices.get(data.ref,{})
			return _preparation.view(ref) if ref.has("revision") else {"error":"obsolete"}
		"edit_plan": return _edit_plan(data)
	return {"error":"wrong_purpose"}

func _ref(value: Dictionary) -> String:
	var key := Vault.identity()
	_choices[key] = value
	return key

func dispatch(action: String, data: Dictionary, generation: int, scope: Array) -> Dictionary:
	if generation!=_generation or _battle==null or _handling or _battle._inside or scope!=_identity(): return {"error":"obsolete"}
	_handling = true
	var response := _handle(action,data,scope)
	_admission = ""
	_handling = false
	return response

func _handle(action: String, data: Dictionary, scope: Array) -> Dictionary:
	if action=="status": return summary()
	if scope[2]!="":
		if action!="cancel_loading": return {"error":"busy"}
		return {"status":_battle.cancel_open(scope[2])}
	var live = _battle._current
	if action=="reset":
		if _end_token!="":
			_battle.cancel_finish(_end_token)
			_end_token = ""
		_reset()
		return {}
	if action=="cancel_end" or action=="confirm_end":
		if live==null or _end_token=="" or _end_token!=data.get("token"): return {"error":"obsolete"}
		_end_token = ""
		return {"status":_battle.confirm_finish(data.token) if action=="confirm_end" else _battle.cancel_finish(data.token)}
	if action=="retry":
		if live==null or not live.locked(): return {"error":"obsolete"}
		return {"status":_battle.retry_finish()}
	if action=="confirm": return _confirm(data.get("ticket",""),data.get("synchronous",false))
	if action=="leave" or action=="quit":
		if live!=null and live.has_offer(): return {"error":"confirmation_pending"}
		return _preview(action,{})
	if live!=null and (live.locked() or live.has_offer() or scope[4]!=""): return {"error":"busy"}
	if action=="pause": return {"status":_battle.pause()}
	if action=="resume": return {"status":_battle.resume()}
	if action=="device" or action=="policy":
		if live==null: return {"status":"unavailable"}
		if action=="device": return live.device(scope[0],"G1","X3.device_status")
		return live.device(scope[0],"G1","X3.remote_policy",["local",data.backend,data.purpose,data.enable])
	if scope[1]=="running": return {"error":"pause_first"}
	if action=="finish":
		var offer: Dictionary = _battle.request_finish(data.mode)
		_end_token = offer.get("token","")
		return offer
	if action=="outcome": return _battle.outcome()
	if action=="levels": return _library.menu()
	if action=="catalog":
		_reset()
		return _library.menu()
	if action=="records": return _records(data)
	if action=="scenario": return _scenario(data)
	if action=="plans": return _revisions(data.offset)
	if action=="save_new": return _preview("save",Records.target(),data.get("quit",false))
	if action=="restart":
		var source: Dictionary = _battle._restart(scope[0])
		if source.has("error"): return source
		return _preview(action,{"origin":source.origin})
	if action=="start": return _preview("start",_plan.duplicate(true))
	var row: Dictionary = _choices.get(data.get("ref"),{})
	if row.is_empty(): return {"error":"selection_changed"}
	match action:
		"sheet":
			if _preparation==null: return {"error":"obsolete"}
			return _preparation.view(row)
		"use_sheet":
			if _preparation==null or _preparation.view(row).get("status")!="available": return {"error":"missing_preparation"}
			var chosen := _plan.duplicate(true)
			chosen.selection.preparation = row
			return _preview("start",chosen)
		"save":
			if not row.has("slot"): return {"error":"invalid_slot"}
			return _preview(action,Records.target(row.slot,row.id),data.get("quit",false))
		"load":
			var saved := _read(row)
			if saved.has("error"): return saved
			return _preview("load",row,false,Records.local_only(saved) and not saved.has("terminal"))
		"report":
			if row.get("use")=="history": return _battle.result(row.id)
		"remove":
			if row.get("use")=="history": return _preview("remove",row)
	return {"error":"wrong_purpose"}

func _records(data: Dictionary) -> Dictionary:
	_choices.clear()
	var offset: int = data.offset
	var reply: Dictionary = Records.legacy_page(_battle._store,offset,6) if data.get("legacy",false) else _battle.saves(offset,6)
	if reply.has("error"): return reply
	var items := []
	for row in reply.items:
		var choice := {"ref":_ref(row),"use":row.use,"title":row.title,"saved_at":row.saved_at,"detail":row.get("detail",""),
			"available":row.get("available",true),"campaign":row.get("campaign","")!="","slots":[]}
		choice.number = row.get("id",row.get("digest","")).left(10)
		var relation := PackedStringArray()
		for field in ["parent","snapshot"]:
			if row.get(field,"")!="":
				var label := "父点 " if field=="parent" else "来源 "
				relation.append(label+"#"+row[field].left(10)+("" if row.get(field+"_available",false) else "（不可用）"))
		for child in row.get("children",[]): relation.append("后续 #"+child.left(10))
		choice.relation = "  ·  ".join(relation)
		if row.use=="history":
			for slot in row.slots: choice.slots.append(_ref({"slot":slot,"id":row.id}))
		items.append(choice)
	reply.items = items
	return reply

func _read(row: Dictionary) -> Dictionary:
	match row.get("use"):
		"legacy","legacy_history": return Records.legacy(row,_battle._store)
		"resume": return Records.selected(row.slot,row.id,false)
		"history":
			if row.id!=_battle._withheld(): return Records.replay(row.id)
	return {"error":"wrong_purpose"}

func _scenario(data: Dictionary) -> Dictionary:
	var entry: Dictionary = _library.selected(data.ref,data.mode)
	if entry.has("error"): return entry
	var selection := {}
	if data.mode=="new": selection = {"kind":"new","start":entry.start}
	elif data.mode=="point":
		var row: Dictionary = _choices.get(data.get("point"),{})
		if row.get("use") not in ["history","root"] or row.get("campaign","")=="": return {"error":"selection_changed"}
		selection = {"kind":"point","campaign":row.campaign,"point":row.id}
	_reset()
	_plan = {"ref":data.ref,"mode":data.mode,"selection":selection}
	if not selection.is_empty() and _battle._current==null:
		var issued = preload("../persistence/preparation.gd").new()
		if issued.select(selection,entry.content,preload("../persistence/campaign.gd").new()):
			_preparation = issued
			return {"status":"management"}
	return _preview("start",_plan.duplicate(true))

func _edit_plan(data: Dictionary) -> Dictionary:
	if _preparation==null or not data.get("requests") is Array or not Vault.valid_key(data.get("batch")):
		return {"error":"obsolete"}
	var branch: String = data.batch
	var previous := 0
	if data.get("ref","")!="":
		var old: Dictionary = _choices.get(data.ref,{})
		if old.is_empty() or not manages(old): return {"error":"missing_preparation"}
		branch = old.branch
		previous = old.revision
	var result: Dictionary = _preparation.edit(branch,previous,data.batch,data.requests)
	if result.get("status")!="published": return {"status":result.get("status","unavailable")}
	return {"status":"published","ref":_ref(result.preparation),"revision":result.preparation.revision}

func _revisions(offset: int) -> Dictionary:
	if _preparation==null: return {"error":"obsolete"}
	_choices.clear()
	var reply: Dictionary = _preparation.page(offset,6)
	if reply.has("error"): return reply
	var rows := []
	for item in reply.items:
		rows.append({"ref":_ref(item),"branch":item.branch.left(8),"batch":item.batch.left(8),"revision":item.revision})
	reply.items = rows
	return reply

func _loss() -> Dictionary:
	var live = _battle._current
	if live==null: return {}
	if live.phase=="settling": return live.publication()
	if live.phase!="paused": return {}
	return {"at":live.status().at,"last_save":live.recovery()}

func _preview(action: String, choice: Dictionary, quit := false, local_only := false) -> Dictionary:
	if choice.has("error"): return choice
	var live = _battle._current
	if live!=null:
		if live.phase=="running": return {"error":"pause_first"}
		if live.locked() and (live.phase!="settling" or action not in ["leave","quit"]): return {"error":"busy"}
		if action=="save" and (live.phase not in ["finished","paused"] or (live.fresh_only() and not choice.prior.is_empty())): return {"error":"wrong_purpose"}
	if action=="start" and not choice.has("selection"): return {"error":"obsolete"}
	var loss := {} if action in ["save","remove"] else _loss()
	var ticket := Vault.identity()
	_request = {"ticket":ticket,"action":action,"choice":choice,"quit":quit,"loss":loss,"scope":_identity(),"local":local_only}
	var last: Dictionary = loss.get("last_save",{})
	return {"ticket":ticket,"action":action,"quit":quit,"local":local_only,"publication":loss.get("state",""),
		"at":loss.get("at",-1),"status":last.get("status",""),"through":last.get("at",-1)}

func _confirm(ticket: String, synchronous: bool) -> Dictionary:
	if ticket=="" or _request.get("ticket")!=ticket or _request.scope!=_identity(): return {"error":"obsolete"}
	var request := _request
	_request = {}
	var row: Dictionary = request.choice
	var live = _battle._current
	if request.action not in ["save","remove"] and request.loss!=_loss(): return {"error":"publication_changed"}
	_admission = request.action
	match request.action:
		"leave","quit":
			if live!=null:
				_admission = "leave"
				var status: String = _battle.leave(live.run,request.loss if live.phase=="settling" else {})
				if status!="idle": return {"error":status}
			_reset()
			return {"status":"quit" if request.action=="quit" else "idle"}
		"save":
			var result: Error = _battle.save(row)
			if result!=OK:
				if result==ERR_BUSY: return {"error":"busy"}
				return {"error":"selection_changed" if result==ERR_ALREADY_IN_USE else "save_failed"}
			if request.quit:
				_admission = "leave"
				var left: String = _battle.leave(live.run)
				if left!="idle": return {"error":left}
			return {"status":"quit" if request.quit else "saved"}
		"remove":
			return _battle.clear_history(row.id)
		"load":
			var saved := _read(row)
			if saved.has("error"): return saved
			var history: bool = row.use in ["legacy_history","history"]
			if not history and Records.local_only(saved)!=request.local: return {"error":"selection_changed"}
			return _open(_battle._load(saved,history,row),synchronous)
		"restart":
			var source: Dictionary = _battle._restart(live.run)
			if source.get("origin")!=row.origin: return {"error":"selection_changed"}
			if synchronous:
				var result: String = _battle.restart(live.run)
				_reset()
				return {"status":result}
			return _open(_battle.begin_restart(live.run),false)
		"start":
			var entry: Dictionary = _library.selected(row.ref,row.mode)
			if entry.has("error"): return entry
			if synchronous:
				var result: String = _battle.open(entry.content,row.selection)
				_reset()
				return {"status":result}
			return _open(_battle.begin_open(entry.content,row.selection),false)
	return {"error":"obsolete"}

func _open(ticket: Dictionary, synchronous: bool) -> Dictionary:
	_reset()
	if synchronous: return {"status":_battle._complete(ticket,true)}
	return {"status":"preparing"} if ticket.status=="preparing" else {"error":ticket.status}
