extends RefCounted
## X2 owns immutable common points. A slot cannot promote itself to history.
const FORMAT := "company-command/disclosure/1"
var _purposes := []
var _history_info := {}
var _store
var _ticket := ""
var _battle := ""
var _branch := ""
var _point := {}
var _versions := {}
var _saved := {}

func _init(storage) -> void:
	_store = storage

func allow_history(uses: Array) -> void:
	_purposes = uses.duplicate()
	_purposes.append("outcome")

func sealed_info() -> Dictionary:
	return _history_info.duplicate(true)

func prepare(snapshot: Dictionary, conclusion: Dictionary = {}) -> String:
	if snapshot.is_empty(): return ""
	var envelope := {"format":FORMAT,"checkpoint":snapshot,"conclusion":conclusion}
	if not conclusion.is_empty():
		envelope.sealed = _history_info.duplicate(true)
	return _store.put_chunk(snapshot.battle,envelope)

func seal(snapshot: Dictionary, key: String, proof: Dictionary) -> void:
	_ticket = key
	_battle = proof.battle
	_branch = proof.branch
	_point = stamp(proof)
	_versions = proof.versions.duplicate()
	_saved = snapshot.duplicate(true)
	_saved.terminal = key

func slot() -> Dictionary:
	return _saved.duplicate(true)

func admit(saved: Dictionary, historical: bool) -> String:
	if saved.is_empty(): return "history/no_conclusion" if historical else ""
	if historical!=saved.has("terminal"): return "history/wrong_purpose"
	var key: String = saved.get("terminal" if historical else "checkpoint","")
	if key=="":
		if historical or saved.has("manifest"): return "history/no_proof"
		return ""
	var immutable: Dictionary = _store.chunk(saved.battle,key)
	var original := saved.duplicate()
	original.erase("terminal" if historical else "checkpoint")
	if immutable.get("format")!=FORMAT or immutable.get("checkpoint")!=original: return "history/mismatched_checkpoint"
	var approval: Dictionary = immutable.get("conclusion",{})
	if not historical: return "" if approval.is_empty() else "history/closed"
	if approval.get("version")!=1 or not approval.get("result") is Dictionary or approval.result.get("reason") not in ["rules","abandon"]: return "history/incomplete"
	if approval.get("battle")!=saved.battle or approval.get("branch")!=saved.branch or approval.get("versions")!=saved.versions or stamp(approval)!=normalize(saved.point):
		return "history/foreign_branch"
	_history_info = immutable.get("sealed",{})
	seal(original,key,approval)
	return "" if permits("outcome",saved.battle,saved.branch,normalize(saved.point),saved.versions) else "history/no_conclusion"

func permits(role: String, battle: String, branch: String, point: Dictionary, versions: Dictionary) -> bool:
	if role not in _purposes or _ticket=="" or battle!=_battle or branch!=_branch or point!=_point or versions!=_versions: return false
	var record: Dictionary = _store.chunk(battle,_ticket)
	if record.get("format")!=FORMAT: return false
	var proof: Dictionary = record.get("conclusion",{})
	if proof.get("branch")!=branch or proof.get("versions")!=versions or proof.get("battle")!=battle or stamp(proof)!=point: return false
	var campaign: String = proof.get("campaign","")
	if campaign!="":
		var book: Dictionary = _store.campaign(campaign)
		if book.get("conclusions",{}).get(branch)!=proof: return false
	return true

func outcome() -> Dictionary:
	return _store.chunk(_battle,_ticket).conclusion.result.duplicate(true)

static func stamp(row: Dictionary) -> Dictionary:
	return {"at":row.at,"seq":row.seq}

static func normalize(value) -> Dictionary:
	if value is Array and value.size()==2: return {"at":value[0],"seq":value[1]}
	return value if value is Dictionary else {}

func identity(saved: Dictionary, history: bool) -> Dictionary:
	return {"battle":saved.get("battle",preload("../runtime/vault.gd").identity()),
		"source_branch":saved.get("branch",""),
		"branch":saved.branch if history else preload("../runtime/vault.gd").identity()}

var _expected := {}
var _signed := false
var _opening := false
var _admissions := {}

func imported_opening() -> bool:
	return _opening

func admissions() -> Dictionary:
	return _admissions.duplicate()

var _original := {}

func compare(records: Dictionary) -> String:
	if _opening: return "" if records.get("B4")=={"opening":true} else "missing_opening_proof"
	if _expected.is_empty(): return "missing_original_receipts"
	if _expected!=records: return "inconsistent_receipts"
	_expected = {}
	_original = {}
	return ""

func decode(saved: Dictionary, history: bool, versions: Dictionary, modules: Dictionary, imports: Dictionary) -> Dictionary:
	var problem := admit(saved,history)
	if problem != "": return {"error":problem}
	if saved.is_empty(): return {}
	for key in ["owners","agenda","world","clock","versions"]:
		if not saved.get(key) is Dictionary: return {"error":"incomplete_checkpoint/"+key}
	var state := saved.duplicate(true)
	state.point = normalize(saved.get("point"))
	if state.point != {"at":state.clock.get("now"),"seq":state.world.get("count")} or not state.has("branch"):
		return {"error":"inconsistent_boundary"}
	if saved.has("empty_evidence") or saved.has("opening_boundary") or saved.has("approved_empty"): return {"error":"untrusted_opening"}
	_signed = saved.has("manifest")
	if _signed:
		if not state.has("terminal") and not state.has("checkpoint"): return {"error":"history/no_proof"}
		if saved.manifest != 3 or saved.get("modules")!=modules or not saved.get("receipts") is Dictionary:
			return {"error":"incompatible_manifest"}
		_original = saved.receipts.duplicate(true)
		_expected = _original.duplicate(true)
	else:
		if state.has("modules"): return {"error":"missing_manifest"}
		if state.has("receipts"):
			if not state.receipts is Dictionary or state.receipts.is_empty(): return {"error":"invalid_prior_receipts"}
			_original = state.receipts.duplicate(true)
			_expected = _original.duplicate(true)
		state.approved_empty = []
		state.empty_evidence = {}
		for owner in imports:
			state = imports[owner].call(state,versions,_store.legacy_scope())
			if state.has("error"): return state
			if state.is_empty(): return {"error":owner+"/missing_lossless_history"}
			if state.has("opening_boundary"):
				if owner!="B4" or state.opening_boundary!=true or saved.has("receipts") or saved.has("terminal") or saved.owners.has("B4"):
					return {"error":"invalid_opening_proof"}
				_opening = true
				state.erase("opening_boundary")
		if not _opening and _expected.is_empty(): return {"error":"missing_prior_receipts"}
	if state.versions != versions: return {"error":"incompatible_versions"}
	if _opening: _admissions["B4"] = "opening"
	return state

func compose(battle: String, branch: String, cut: Dictionary, clock: Dictionary,
		versions: Dictionary, modules: Dictionary, receipts: Dictionary, content: Dictionary,
		world: Dictionary, fragments: Dictionary, agenda: Dictionary) -> Dictionary:
	return {"manifest":3,"battle":battle,"branch":branch,"point":preload("../world/point.gd").saved(cut),
		"clock":clock,"versions":versions,"modules":modules,"receipts":receipts,
		"content":content,"world":world,"owners":fragments,"agenda":agenda}.duplicate(true)

func publish(state: Dictionary, path: String) -> Error:
	var receipt := prepare(state)
	if receipt == "": return ERR_CANT_CREATE
	state.checkpoint = receipt
	return _store.save(path,state)

var _outstanding := {}
var _receipt := ""

func commit(snapshot: Dictionary, proof: Dictionary, contributions: Dictionary) -> String:
	if _ticket != "": return ""
	for owner in contributions:
		if _outstanding.has(owner): continue
		var data: Dictionary = contributions[owner].call(proof.duplicate(true))
		if data.has("error"): return owner+"/"+data.error
		_outstanding[owner] = data
		if data.has("history"): _history_info[owner] = data.history
	if not _outstanding.has_all(["equipment","vehicles","place","people"]): return "X2/incomplete_register"
	if _receipt == "": _receipt = prepare(snapshot,proof)
	if _receipt == "": return "X2/incomplete_record"
	var equipment: Dictionary = _outstanding.equipment.duplicate(true)
	equipment.vehicles = _outstanding.vehicles.items
	var problem: String = _store.commit_campaign(_outstanding.place,_outstanding.people,equipment)
	if problem == "": seal(snapshot,_receipt,proof)
	return problem
