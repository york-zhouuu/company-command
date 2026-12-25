extends RefCounted
## X2 owns immutable common points. A slot cannot promote itself to history.
const Participant = preload("../runtime/participant.gd")
const Product = preload("../product.gd")
const Vault = preload("../runtime/vault.gd")
const Records = preload("records.gd")
const E1 = preload("../scenario/entry.gd")
const FORMAT := Vault.DISCLOSURE
var _purposes := []
var _store
var _ticket := ""
var _battle := ""
var _branch := ""
var _point := {}
var _versions := {}
var _saved := {}
var _origin := preload("campaign.gd").new()
var _records: Records
var _run := ""
var _from_legacy := false
var _scene_key := ""
var _source_snapshot := ""
var _title := ""
var _decision_seed := ""
var _basis_open := false
var _end := {}
var _unknown := false
var _failure := ""
var _recoverable := {}
var _new := Product.WRITE_VERSION==4

func _init(storage, records, run: String) -> void:
	_store = storage
	_records = records
	_run = run

func pin(saved: Dictionary, request: Dictionary, content: Dictionary, history: bool) -> String:
	var restoring := not saved.is_empty()
	_from_legacy = restoring and saved.get("manifest")!=4
	if restoring and (not Vault.valid_key(saved.get("battle")) or not Vault.valid_key(saved.get("branch"))): return "invalid_identity"
	if restoring and not request.is_empty(): return "multiple_sources"
	var selected := request.duplicate()
	# Public selection can never choose the random source. A restart comes
	# exclusively from the admitted instance and must carry the original.
	if restoring:
		if saved.has("decision_seed"):
			if not saved.has("manifest") or not Vault.valid_key(saved.decision_seed): return "invalid_decision_basis"
			_decision_seed = saved.decision_seed
		elif saved.get("manifest")==4: return "missing_decision_basis"
		else: _decision_seed = ("legacy/extraction/1/"+saved.battle).sha256_text().left(32)
	elif selected.get("kind") in ["campaign","independent"]:
		if not Vault.valid_key(selected.get("decision_seed")): return "missing_decision_basis"
		_decision_seed = selected.decision_seed
		selected.erase("decision_seed")
	elif selected.has("decision_seed"): return "foreign_decision_basis"
	_basis_open = true
	_title = E1.public_title(content)
	_scene_key = E1.scene_key(content)
	if restoring and saved.get("manifest")==4:
		if not _new or not saved.get("origin") is Dictionary: return "unsupported_origin"
		selected = saved.origin.duplicate()
		if selected.get("kind") not in ["local","independent","campaign"]: return "invalid_origin"
		if saved.get("snapshot")!="" and not Vault.valid_key(saved.get("snapshot")): return "invalid_snapshot"
		_source_snapshot = saved.snapshot if history else saved.get("checkpoint","")
	elif restoring and (saved.has("origin") or saved.has("snapshot")): return "unproven_origin"
	if selected.get("kind")=="new": selected.title = _title
	var issue := _origin.pin(selected,E1.address_of(content),content,_candidate_battle,restoring,not _new)
	if issue!="": return issue
	if purpose()=="unproven": return "campaign_selection_required"
	if saved.get("manifest")==4:
		issue = _origin.restore_basis(saved.get("basis"))
		if issue!="": return issue
	_records.hold(_run,_candidate_battle,"" if history else _source_snapshot)
	return ""

func _decision_basis() -> Dictionary:
	if not _basis_open: return {"error":"closed_decision_basis"}
	_basis_open = false
	if _decision_seed=="": _decision_seed = E1.new_decision_seed()
	return {"seed":_decision_seed}

func purpose() -> String:
	return _origin.purpose()

func parent_disposition() -> Dictionary:
	return _origin.parent_disposition()

func finalize_opening() -> String:
	if not _end.is_empty() and Records.detail_status(_end.id)!="retained": return "history/unavailable"
	return _origin.finalize_opening()

func scope(owner: String, requests: Dictionary) -> Dictionary:
	match owner:
		"E1": return {"scene_key":_scene_key,"source":_origin.source,"confirm":_origin.confirm,"decision_basis":_decision_basis}
		"E2": return {"chunk":_store.chunk,"put_chunk":_store.put_chunk.bind(Vault.SEGMENTS if _new else Vault.ROOT),"has_chunk":_store.has_chunk}
	var scopes := {}
	if purpose()=="campaign":
		for section in requests:
			if Product.REGISTERS.get(section)==owner:
				scopes[section] = _origin.read_for.bind(section,requests[section].scope)
	return scopes

func close() -> void:
	_basis_open = false
	_decision_seed = ""
	_origin.close()
	_records.release(_run)
	_purposes.clear()
	_saved.clear()
	_outstanding.clear()

func allow_history(uses: Array) -> void:
	_purposes = uses.duplicate()
	_purposes.append("outcome")

static func _legacy_record(snapshot: Dictionary, conclusion: Dictionary = {}) -> Dictionary:
	return {"format":FORMAT,"checkpoint":snapshot,"conclusion":conclusion}

func seal(snapshot: Dictionary, key: String, proof: Dictionary) -> void:
	_ticket = key
	_battle = proof.battle
	_branch = proof.branch
	_point = stamp(proof)
	_versions = proof.versions.duplicate()
	_saved = snapshot.duplicate(true)
	_saved.terminal = key

func admit(saved: Dictionary, historical: bool) -> String:
	if saved.is_empty(): return "history/no_conclusion" if historical else ""
	if historical!=saved.has("terminal"): return "history/wrong_purpose"
	var ref = saved.get("terminal" if historical else "checkpoint","")
	if not ref is String: return "history/invalid_proof"
	var key: String = ref
	if saved.get("manifest")==4:
		# Only Records.resolve/selected/replay can supply a v4 state. The
		# actual immutable snapshot is loaded once, never copied into a slot.
		if not _new or not Vault.valid_key(key): return "history/no_proof"
		if not historical: return ""
		var ending := Records.conclusion(key)
		if ending.has("error") or not Records.matches(ending,saved) or Records.detail_status(key)!="retained": return "history/foreign_branch"
		_accept(ending)
		return ""
	if key=="":
		if historical or saved.has("manifest"): return "history/no_proof"
		return ""
	var original := saved.duplicate()
	original.erase("terminal" if historical else "checkpoint")
	var approval: Dictionary = _store.legacy_proof(original,key)
	if approval.has("error"): return approval.error
	if not historical: return "" if approval.is_empty() else "history/closed"
	if not Vault.valid_proof(approval): return "history/incomplete"
	if approval.get("battle")!=saved.battle or approval.get("branch")!=saved.branch or approval.versions!=saved.get("versions") or stamp(approval)!=normalize(saved.get("point")):
		return "history/foreign_branch"
	seal(original,key,approval)
	return "" if not authorized("outcome",saved.battle,saved.branch,normalize(saved.point),saved.versions).is_empty() else "history/no_conclusion"

var _accepted_reader := {}

func authorized(role: String, battle: String, branch: String, point: Dictionary, versions: Dictionary) -> Dictionary:
	if role not in _purposes or _ticket=="" or battle!=_battle or branch!=_branch or point!=_point: return {}
	if versions!=_versions and (_accepted_reader.is_empty() or versions!=_accepted_reader): return {}
	if not _accepted_reader.is_empty() and _admissions.get(role)=="absent": return {}
	var proof: Dictionary
	if not _end.is_empty():
		if role!="outcome" and Records.detail_status(_ticket)!="retained": return {}
		if Records.conclusion(_ticket)!=_end: return {}
		proof = _end.proof
	else:
		var record: Dictionary = _store.chunk(battle,_ticket)
		if record.get("format")!=FORMAT or not Vault.valid_proof(record.get("conclusion")): return {}
		proof = record.conclusion
		if proof.branch!=branch or proof.versions!=_versions or proof.battle!=battle or stamp(proof)!=point: return {}
		var campaign: String = proof.get("campaign","")
		if campaign!="":
			var book: Dictionary = _store.legacy_book(campaign)
			if book.get("conclusions",{}).get(branch)!=proof: return {}
	return proof.result.duplicate(true) if role=="outcome" else {"allowed":true}

static func stamp(row: Dictionary) -> Dictionary:
	return {"at":row.at,"seq":row.seq}

static func normalize(value) -> Dictionary:
	if value is Array and value.size()==2: return {"at":value[0],"seq":value[1]}
	return value if value is Dictionary else {}

func identity(saved: Dictionary, history: bool) -> Dictionary:
	_candidate_battle = saved.get("battle",preload("../runtime/vault.gd").identity())
	return {"battle":_candidate_battle,
		"source_branch":saved.get("branch",""),
		"branch":saved.branch if history else preload("../runtime/vault.gd").identity()}

func restart_source(opening: Dictionary) -> Dictionary:
	var original: Dictionary = _origin.restart()
	if original.has("error"): return original
	original.decision_seed = _decision_seed
	return {"content":opening.duplicate(true),"origin":original}

var _expected := {}
var _signed := false
var _opening := false
var _admissions := {}
var _candidate_battle := ""

func imported_opening() -> bool:
	return _opening

func admissions() -> Dictionary:
	return _admissions.duplicate()


func compare(records: Dictionary) -> String:
	if _opening: return "" if records.get("B4")=={"opening":true} else "missing_opening_proof"
	if _expected.is_empty(): return "missing_original_receipts"
	if _expected!=records: return "inconsistent_receipts"
	_expected = {}
	return ""

# Never derive support from version ordering or mix two release cohorts.
# Construct immutable named cohorts backwards. Each edge consumes the
# previous edge's fragments and receipts, including B1 and B3 v1→v2→v3.
func _changes(state: Dictionary, modules: Dictionary, upgrades: Dictionary) -> Array:
	var paths: Array = Product.PREDECESSORS if _signed else [Product.UNSIGNED_PREDECESSOR]
	for path in paths:
		var prior := modules.duplicate()
		var available := upgrades.duplicate()
		var edges := []
		for i in range(path.size()-1,-1,-1):
			var step := {}
			for owner in path[i]:
				if not available.has(owner) or not prior.has(owner): return []
				var entry: Dictionary = available[owner]
				step[owner] = {"entry":entry,"version":prior[owner]}
				if entry.prior==0: prior.erase(owner)
				else: prior[owner] = entry.prior
				if entry.has("earlier"): available[owner] = entry.earlier
				else: available.erase(owner)
			edges.push_front(step)
		if not _signed or prior==state.modules: return edges
	return []

func _upgrade(state: Dictionary, modules: Dictionary, upgrades: Dictionary, history: bool) -> String:
	var path := _changes(state,modules,upgrades)
	if path.is_empty(): return "unsupported_source_combination"
	for changed in path:
		var issue := _upgrade_stage(state,changed,history)
		if issue!="": return issue
	return ""

func _upgrade_stage(state: Dictionary, changed: Dictionary, history: bool) -> String:
	for owner in changed:
		var entry: Dictionary = changed[owner].entry
		var target: int = changed[owner].version
		if _opening and not state.owners.has(owner) and state.empty_evidence.has(owner):
			state.get_or_add("modules",{})[owner] = target
			continue
		if entry.has("content") and not history:
			var converted: Dictionary = entry.content.call(state.content.duplicate(true))
			if converted.has("error"):
				return owner+"/"+converted.error
			if converted.is_empty():
				return "missing_opening_conversion/"+owner
			state.content = converted
		var own := Participant.fragments(owner,state.owners)
		var receipts: Dictionary = state.get("receipts",{}).duplicate(true)
		var lifted: Dictionary
		if entry.prior==0:
			if not own.is_empty() or receipts.has(owner): return "unexpected_prior/"+owner
			for section in ["generation","jobs","results","progress"]:
				for key in state.agenda.get(section,{}):
					var parts = JSON.parse_string(key)
					if not parts is Array or parts.size()!=2 or not parts[0] is String or parts[0].get_slice(".",0)==owner:
						return "unexpected_prior_work/"+owner
			lifted = entry["call"].call(state.point.duplicate(),_candidate_battle,state.branch)
			_admissions[owner] = "absent"
		else:
			var receipt = receipts.get(owner,{})
			if not receipt is Dictionary: return "invalid_receipt/"+owner
			var args := [own.duplicate(true),receipt.duplicate(true),not _opening]
			if entry.get("purpose",false): args.append(history)
			lifted = entry["call"].callv(args)
		if not lifted.get("fragments") is Dictionary or not lifted.get("proof") is Dictionary:
			return "missing_source_proof/"+owner
		var replacement: Dictionary = lifted.fragments
		if replacement.is_empty() or Participant.fragments(owner,replacement).size()!=replacement.size():
			return "foreign_fragment/"+owner
		for key in own: state.owners.erase(key)
		state.owners.merge(replacement)
		if entry.get("world_prior",0)>0:
			_admissions[owner] = "prior_world"
		elif entry.prior>0 and _admissions.get(owner)!="absent":
			_admissions[owner] = "prior_module"
		if not _opening: _expected[owner] = lifted.proof
		receipts[owner] = lifted.proof
		state.receipts = receipts
		state.get_or_add("modules",{})[owner] = target
	return ""

func decode(saved: Dictionary, history: bool, versions: Dictionary, modules: Dictionary, imports: Dictionary, upgrades: Dictionary) -> Dictionary:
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
		if saved.manifest not in [3,4] or not saved.get("modules") is Dictionary or not saved.get("receipts") is Dictionary:
			return {"error":"incompatible_manifest"}
		if state.modules.size()!=state.receipts.size() or not state.receipts.has_all(state.modules.keys()): return {"error":"incomplete_receipts"}
		_expected = saved.receipts.duplicate(true)
	else:
		if state.has("modules"): return {"error":"missing_manifest"}
		if state.has("receipts"):
			if not state.receipts is Dictionary or state.receipts.is_empty(): return {"error":"invalid_prior_receipts"}
			_expected = state.receipts.duplicate(true)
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
	# Only an authenticated pre-U1 original can use the deterministic
	# legacy basis. An existing seed always requires the owner's receipt.
	if not saved.has("decision_seed") and saved.get("manifest")!=4 and _expected.get("E1")=={}:
		_expected.E1 = E1.decision_receipt(_decision_seed,saved.content.get("modules",{}).get("D4",{}),saved.content.get("modules",{}).get("E1",{}).get("campaign",{}))
	var required := versions.duplicate()
	if not _signed or state.modules!=modules:
		for changed in _changes(state,modules,upgrades):
			for owner in changed:
				var instruction: Dictionary = changed[owner].entry
				if instruction.prior==0:
					required.erase(owner)
				elif instruction.has("world_prior") and required.has(owner):
					required[owner] = instruction.world_prior
	if state.versions != required: return {"error":"incompatible_versions"}
	if history: _accepted_reader = versions.duplicate()
	if not _signed or state.modules!=modules:
		var issue := _upgrade(state,modules,upgrades,history)
		if issue!="": return {"error":issue}
	if _opening: _admissions["B4"] = "opening"
	return state

func compose(battle: String, branch: String, cut: Dictionary, clock: Dictionary,
		versions: Dictionary, modules: Dictionary, receipts: Dictionary, content: Dictionary,
		world: Dictionary, fragments: Dictionary, agenda: Dictionary) -> Dictionary:
	var state := {"manifest":Product.WRITE_VERSION,"battle":battle,"branch":branch,"point":preload("../world/point.gd").saved(cut),
		"clock":clock,"versions":versions,"modules":modules,"receipts":receipts,
		"decision_seed":_decision_seed,"content":content,"world":world,"owners":fragments,"agenda":agenda}.duplicate(true)
	if _new:
		state.origin = _origin.origin()
		state.snapshot = _source_snapshot
		state.basis = _origin.basis()
	return state

func save_terminal(path) -> Error:
	if _new: return _records.save(path,{},_title,_ticket,_from_legacy)
	return _store.save_legacy(path,_saved)

func publish(state: Dictionary, path) -> Error:
	var status := _write_snapshot(state,path)
	if status==OK: _records.remember(_run,state,path)
	return status

func _write_snapshot(state: Dictionary, path) -> Error:
	if _new: return _records.save(path,state,_title,"",_from_legacy)
	var receipt: String = _store.put_chunk(state.battle,_legacy_record(state))
	if receipt == "": return ERR_CANT_CREATE
	state.checkpoint = receipt
	return _store.save_legacy(path,state)

var _outstanding := {}
var _receipt := ""
var _pending_record := ""


func terminal_id() -> String:
	return _ticket

func publication() -> Dictionary:
	if _ticket!="": return {"state":"published","id":_ticket}
	var status := {"run":_run,"state":"unknown" if _unknown else "unpublished","reason":_failure,
		"last_save":_recoverable.duplicate(),"unsaved_progress":true,"may_be_published":_unknown}
	if _unknown and not _new:
		status.lookup = _pending_record
	return status

func from_legacy() -> bool:
	return _from_legacy

func recovery() -> Dictionary:
	return _records.availability(_run,_store)

func refresh_availability() -> void:
	_recoverable = recovery()

# This lookup can disclose only a final result. A private intermediate
# chunk never establishes publication of a campaign.
static func legacy_result(key: String, store) -> Dictionary:
	if key.begins_with("campaign/"): return Vault.campaign_result(key)
	var proof := _legacy_approval(key,store)
	return proof if proof.has("error") else proof.result.duplicate(true)

static func legacy_personnel(key: String, store) -> Dictionary:
	var proof := _legacy_approval(key,store)
	if proof.has("error"): return proof
	return preload("../people/unit.gd").published(proof.get("roster"),proof)

static func _legacy_approval(key: String, store) -> Dictionary:
	if not Vault.valid_key(key): return {"error":"invalid_terminal"}
	var found := Vault.probe(Vault.ROOT+key)
	if found.has("absent"): return {"error":"not_published"}
	var envelope: Dictionary = found.get("value",{})
	if envelope.get("format")!=Vault.CHUNK or envelope.get("key")!=key or not envelope.get("data") is Dictionary:
		return {"error":"unconfirmed_terminal"}
	var data: Dictionary = envelope.data
	if data.get("format")!=FORMAT or not Vault.valid_proof(data.get("conclusion")) or not data.get("checkpoint") is Dictionary:
		return {"error":"unconfirmed_terminal"}
	var proof: Dictionary = data.conclusion
	var saved: Dictionary = data.checkpoint
	if envelope.get("battle")!=proof.battle or saved.get("battle")!=proof.battle or saved.get("branch")!=proof.branch:
		return {"error":"foreign_terminal"}
	if saved.get("manifest")!=3 or saved.get("point")!=stamp(proof) or saved.get("versions")!=proof.versions:
		return {"error":"foreign_terminal"}
	if proof.campaign!="":
		var status: String = store.published_legacy(proof)
		if status!="": return {"error":status}
	return proof

func commit(snapshot: Dictionary, proof: Dictionary, contributions: Dictionary) -> String:
	if _ticket!="": return ""
	if _new:
		_failure = _publish_end(snapshot,proof,contributions)
	else:
		_failure = _legacy_end(snapshot,proof,contributions)
	if _failure!="": refresh_availability()
	return _failure

# Session/3 can publish only a local history. It has no unit credentials.
func _legacy_end(snapshot: Dictionary, proof: Dictionary, _contributions: Dictionary) -> String:
	if _pending_record=="": _pending_record = Vault.identity()
	var result := Vault.publish_chunk(Vault.ROOT,snapshot.battle,_pending_record,_legacy_record(snapshot,proof),_unknown)
	_unknown = result=="unknown"
	if _unknown: return "publication_unknown"
	if result!="": return "X2/"+result
	_receipt = _pending_record
	_pending_record = ""
	seal(snapshot,_receipt,proof)
	return ""

func _accept(record: Dictionary) -> void:
	_end = record
	_ticket = record.id
	_battle = record.battle
	_branch = record.branch
	_point = stamp(record.proof)
	_versions = record.proof.versions.duplicate()
	_unknown = false
	_outstanding.clear()

# Query the unique receipt BEFORE calling any owner, including on retry.
func _publish_end(snapshot: Dictionary, proof: Dictionary, contributions: Dictionary) -> String:
	var key := Vault.end_id(snapshot.battle,snapshot.branch)
	var path := Vault.POINTS+key
	var decision := proof.duplicate()
	decision.erase("grants")
	var found := Vault.probe(path)
	if found.has("value"):
		if not Vault.valid_end(found.value,key):
			_unknown = true
			return "publication_unknown"
		_unknown = false
		if found.value.proof!=decision or not Records.matches(found.value,snapshot): return "conclusion_conflict"
		_accept(found.value)
		return ""
	if _unknown and found.has("absent"):
		_unknown = false
		return "not_published"
	if not found.has("absent"):
		_unknown = true
		return "publication_unknown"
	if _end.is_empty():
		if proof.battle!=snapshot.battle or proof.branch!=snapshot.branch or stamp(proof)!=snapshot.point or proof.versions!=snapshot.versions:
			return "inconsistent_conclusion"
		if purpose()=="campaign":
			for owner in contributions:
				if _outstanding.has(owner): continue
				var input: Dictionary = proof.get("grants",{}).get(owner,{})
				if input.is_empty(): return "missing_grant/"+owner
				var suspended: Dictionary = _origin.suspended(owner,proof.result.revealed)
				if suspended.has("error"): return owner+"/"+suspended.error
				var grant := input.duplicate(true)
				grant.suspended = suspended.records.duplicate(true)
				if suspended.has("revealed"): grant.revealed = suspended.revealed
				grant.end_us = snapshot.origin.start+proof.at
				var data: Dictionary = contributions[owner].call(grant)
				if data.has("error"): return owner+"/"+data.error
				var issue: String = _origin.accept(owner,data,proof,suspended.records)
				if issue!="": return owner+"/"+issue
				_outstanding[owner] = data
			var next := _origin.prepare(snapshot.battle,snapshot.branch,key,snapshot.origin.start+proof.at,_outstanding,snapshot.snapshot)
			if next.has("error"): return next.error
			_end = next
		else:
			_end = {"format":Vault.END,"id":key,"parent":"","snapshot":snapshot.snapshot,
				"battle":snapshot.battle,"branch":snapshot.branch,"saved_at":int(Time.get_unix_time_from_system())}
		_end.title = _title
		_end.origin = snapshot.origin
		_end.proof = decision
		_end.detail = Vault.identity()
	if not Vault.valid_end(_end,key): return "invalid_conclusion"
	var issue := Vault.publish(Records.DETAILS+_end.detail,{"terminal":key,"state":snapshot})
	if issue!="": return "detail/"+issue
	issue = Vault.publish(path,_end)
	_unknown = issue=="unknown"
	if issue!="": return "publication/"+issue
	_accept(_end)
	return ""
