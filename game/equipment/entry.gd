extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E5","version":2,"upgrade":{"prior":1,"call":retained_fragments},"after":["B2","H2","C2"],
		"needs":["E2.operation_proof","C2.not_deployed","E3.defense_step","G3.track_measure","E2.protection","E2.release_at","D1.action_proof","E2.layer","D1.backup","G6.propagation","G6.device_coverage","E1.address","E2.read",{"name":"E2.evidence","version":2},{"name":"C2.roster","version":2},"G3.reach","G3.device",{"name":"H4.protection_batch","version":2},"E3.vehicle_inputs","H3.verify_loads","H2.verify_loads"],
		"schema":schema,"registrations":{"equipment":{"version":1,"seal":seal,"scope":_scope}},"deploy_after":["C2"],
		"import_prior":import_prior,
		"check":[{"source":"E3","use":"watches","version":1,"fields":["watches"],"request":_exterior_request},{"source":"E2","version":1,"use":"exterior","fields":["loads"],"request":_exterior_request}],
		"projections":{"flight_match":{"to":["H5"],"version":2,"fields":["direct","releases"],"select":_flight_match}},
		"give":{"operation_power":[["H2"],gear.operation_power],"tool_use":[["D2","E3"],gear.tool_use],"withdrawal":[["E3"],gear.withdrawal],"carriers":[["D4"],_carriers],"receipt":[["E2"],gear.layer_receipt],
			"media_protection":[["H4"],gear.media_protection],
			"medical":[["E3"],gear.medical],
			"vehicle_supply":[["H3"],vehicle_supply],
			"equipment":[["C4","H3"],gear.consumer,1,true],
			"release_proof":[["H5"],release_proof],
			"support_window":[["H5"],gear.defense.window],
			"occupied":[["G3"],gear.occupied],
			"samples":[["B1"],gear.attach_samples],
			"endpoint":[["B1","E3"],endpoint],
			"profiles":[["E3"],gear.falling_profiles],
			"fieldwork":[["E3"],gear.fieldwork]}}

const Gear = preload("equipment.gd")
var gear = Gear.new()
var _selection := {}

func _scope() -> Dictionary:
	return _selection.duplicate(true)

var _storage

func begin(_content: Dictionary, storage) -> String:
	gear.propagation = take("G6.propagation")
	if not gear.propagation.outputs.is_empty() and "H5" not in supplied.get("E5.release_proof",[]):
		return "missing_emission_recipient"
	_storage = storage
	return ""

func deploy(plan: Dictionary) -> String:
	var roster = plan.modules.get("E5",{}).get("originals",[])
	if not roster is Array or not plan.entities.get("E5",{}).has_all(roster): return "invalid_equipment_selection"
	var selected := {}
	for id in roster:
		if selected.has(id): return "duplicate_equipment/"+str(id)
		selected[id] = true
	var withheld: Array = take("C2.not_deployed")
	var rows: Dictionary = plan.entities.get("E5",{})
	while not withheld.is_empty():
		var host = withheld.pop_back()
		for id in rows.keys():
			if rows[id].get("placement",{}).get("host")!=host: continue
			withheld.append(id)
			roster.erase(id)
			rows.erase(id)
	var ids: Array = rows.keys()
	_selection = {"deployed":roster,"hosts":{"equipment":roster},"local_only":ids.filter(func(id): return id not in roster)}
	return gear.deploy(plan,take("E1.address"),_storage,{"owners":previous} if restoring else {},ports["G6.device_coverage"])

func mount(content: Dictionary) -> String:
	parts.E5 = gear
	gear.layer_status = ports["E2.layer"]
	gear.defense.permit = ports["E3.defense_step"]
	gear.defense.measure = ports["G3.track_measure"]
	if not preload("checkpoint.gd").compatible(content,take("E2.evidence",["initial",{}])): return "incompatible_opening"
	var error: String = gear.install(take("E2.read",[{}]),queue,ports["G3.reach"],ports["G3.device"])
	if error != "": return error
	gear.joint = ports["E2.protection"]
	gear.bind_layers(ports["H4.protection_batch"])
	queue.after_settlement(gear.deliver_samples)
	return ""

func ready() -> String:
	queue.before_observation(gear.defense)
	return ""

func vehicle_supply(id: String,revision: int,index: int,key: String,cut: Dictionary) -> Dictionary:
	if cut.get("run")!=run or not ports.has("E3.vehicle_inputs"): return {"status":"obsolete"}
	var mandate: Dictionary = take("E3.vehicle_inputs",[id,revision,index,key,cut])
	if mandate.is_empty(): return {"status":"forbidden"}
	return gear.vehicle_supply(mandate,key,cut)

func release_proof(ref: Array, slot: String) -> Dictionary:
	if not running(): return {}
	var source: Dictionary = take("E2.release_at",[ref,slot])
	if source.is_empty(): return {}
	return gear.release_proof(source)

func endpoint():
	var port = gear.endpoint(take("C2.roster"))
	port.backup = ports["D1.backup"]
	return port

func _carriers(cut: Dictionary) -> Dictionary:
	if stage!="paused" or gear.facts.cursor()!=cut: return {"error":"equipment_boundary"}
	var rows: Dictionary = gear.closing_rows(cut)
	var hosts := {}
	for id in _selection.deployed:
		var key: String = id
		var seen := {}
		while rows.has(key):
			if seen.has(key): return {"error":"cyclic_equipment"}
			seen[key] = true
			key = rows[key].placement.get("host","")
		if seen.is_empty(): return {"error":"unresolved_original/"+id}
		if key!="": hosts[key] = true
	return {"ids":hosts.keys()}

func seal(proof_data: Dictionary) -> Dictionary:
	return gear.seal(battle,branch,proof_data)

var _sources := {}
var _prior_direct := false
var _permits := []

func restore_parts() -> String:
	_prior_direct = previous.get("E5",{}).get("version")==3
	return super.restore_parts()

func _exterior_request() -> Dictionary:
	return {"point":_evidence_cut}

func _flight_match(_record: Dictionary,_caller: String,request: Dictionary) -> Dictionary:
	if not at_evidence(request.point): return {}
	var releases := {}
	for data in _evidence_own.E5.emissions.values():
		var id := JSON.stringify([data.effect,data.slot])
		if releases.has(id): return {}
		var raw: Dictionary = take("E2.evidence",["emission",data])
		if raw.is_empty() or gear.release_proof(raw).is_empty(): return {}
		var supported: bool = raw.get("supported",false) and gear.propagation.profiles[raw.profile].get("support",{}).get("source")=="device"
		if supported!=_evidence_own.E5.defense.bindings.has(id): return {}
		if supported and _evidence_own.E5.defense.bindings[id].until!=raw.until: return {}
		releases[id] = {"item":data.item,"at":data.at,"start":data.start,"direction":data.direction,
			"ordinal":data.ordinal,"mode":data.mode,"unit":data.unit,"kind":data.kind}
	for id in _evidence_own.E5.defense.bindings:
		if releases.get(id,{}).get("item")!=_evidence_own.E5.defense.bindings[id].item: return {}
	return {"direct":preload("../world/load_sources.gd").intervals(_sources.H5),"releases":releases}

func end_evidence() -> void:
	_prior_direct = false
	_sources = {}
	_permits.clear()
	super.end_evidence()

func proof(saved: Dictionary) -> Dictionary:
	if not gear.settled(): return {"error":"unsettled_equipment"}
	if not preload("checkpoint.gd").consistent(saved.E5,ports["E2.evidence"]): return {"error":"inconsistent_history"}
	var active := {}
	var rows: Dictionary = gear.snapshot(_evidence_cut)
	for id in rows:
		var service: Dictionary = rows[id].service
		_permits.append_array(service.get("backup",{}).values())
		for part in service.pressure:
			active.get_or_add(part,{})[id] = service.pressure[part]
	_sources = preload("../world/load_sources.gd").split(active,_evidence_cut)
	return _sources if _sources.has("error") else {}

func reconcile(records: Dictionary,point: Dictionary) -> String:
	var loads := {}
	var devices: Dictionary = gear.snapshot(point)
	for id in devices:
		var current: Dictionary = devices[id].service.get("drive_loads",{})
		if not current.is_empty(): loads[id] = current
	if not take("E2.operation_proof",[point,{"loads":loads}]): return "operation_charges"
	if not gear.defense.matches(records.E3.watches,point,ports["E2.evidence"]): return "unconfirmed_watch"
	for permit in _permits:
		if not take("D1.action_proof",[point,permit]): return "backup_authorization"
	var error: String = take("H2.verify_loads",[point,_sources.H2])
	if error!="": return error
	error = take("H3.verify_loads",[point,_sources.H3])
	if error!="": return error
	var exterior: Dictionary = records.E2.loads
	if _prior_direct and exterior.prior: return "unproven_prior_exposure"
	if not gear.direct_match(exterior,_sources.H5): return "different_exterior_loads"
	return ""

func schema() -> Dictionary:
	var device := S.source(S.PHYSICAL+["model","owner","functions","stock","socket","inscriptions","service"],
		S.PLACE+["model","functions","stock","service"],true)
	return S.grant(Gear.declaration(),{"exit":["device"],"creation":{"device":device},"relations":["mounted","carried"],"contact_source":true,
		"read":S.SPACE+S.LIMITS+["identity","functions","socket","model","stock","service","owner","inscriptions","mass","mobility","hull"],
		"write":["placement","geometry","stock","functions","owner","service","inscriptions"],"receive":true,"issue":true,
		"emit":S.SIGNALS,"propose":true,"evidence":true,"deliver":["D3","D4","H4","E5"],"spatial_writes":true,
		"partition":true,"accepts":"device"})

func import_prior(saved: Dictionary, _versions: Dictionary, storage) -> Dictionary:
	return preload("checkpoint.gd").migrate(saved,storage) if saved.versions.get("E5")==2 else saved
