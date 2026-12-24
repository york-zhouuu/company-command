extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"H3","after":["H4"],
		"needs":["E2.layer","E2.field","G6.propagation","D1.vehicle_material","E1.address","E1.opening","E2.fleet","H2.verify_loads","E2.contact","E2.impact","G6.vehicle_targets","H4.station","E5.equipment","E5.vehicle_supply","D2.invalidate","G3.reach"],
		"schema":schema,"registrations":{"vehicles":{"version":1,"seal":seal,"scope":_scope}},"before_end":fleet.before_end,
		"import_prior":import_prior,
		"check":[{"source":"E2","use":"cabin_balance","version":1,"fields":["tracks"],"request":_travel_request}],
		"give":{"withdrawal":[["E3"],fleet.withdrawal],"withdrawn":[["E3"],fleet.withdrawn],"verify_loads":[["H4","E5"],verify_loads,1,true],"hosts":[["E3"],fleet.component_hosts],
			"profiles":[["E3"],fleet.falling_profiles],
			"constraints":[["E3"],fleet.constraints],
			"fieldwork":[["E3"],fleet.fieldwork],
			"options":[["C4"],options],
			"requirements":[["H5"],fleet.requirements],
			"evacuation":[["D4"],evacuation]}}

var fleet = preload("service.gd").new()
var _selection := {}
var _driving := {}

func _scope() -> Dictionary:
	return _selection.duplicate(true)

var _storage

func begin(_content: Dictionary, storage) -> String:
	_storage = storage
	return ""

func deploy(plan: Dictionary) -> String:
	var fleet_rows: Dictionary = plan.modules.get("H3",{}).get("fleet",{})
	var side: String = take("E1.opening").side
	var deployed := []
	for id in fleet_rows:
		if fleet_rows[id].get("side")==side: deployed.append(id)
		var model: Dictionary = plan.modules.get("G6",{}).get("vehicles",{}).get(fleet_rows[id].get("model"),{})
		var uses := []
		for method in model.get("methods",{}).values():
			for step in method.steps:
				if step.effect=="drive": uses.append(step.get("use","drive"))
		_driving[id] = uses
	_selection = {"deployed":deployed,"hosts":{},"local_only":fleet_rows.keys().filter(func(id): return id not in deployed)}
	return fleet.deploy(plan,take("G6.vehicle_targets"),take("E1.address"),_storage,{"owners":previous} if restoring else {})

func mount(_content: Dictionary) -> String:
	var contact = preload("../action/structural_contact.gd").new(take("E2.contact"),queue,"H3")
	parts["H3.material"] = contact
	parts.H3 = fleet
	fleet.layer = ports["E2.layer"]
	var authority = take("E2.fleet")
	return fleet.install(authority.fixed(),queue,take("E2.impact"),{
		"authority":authority,"station":ports["H4.station"],
		"field":ports["E2.field"],"profiles":take("G6.propagation").profiles,
		"capacity":take("E5.equipment").capacity,"material":contact.port(),
		"reach":ports["G3.reach"],"supply":ports["E5.vehicle_supply"],"reservation":take("D2.invalidate"),
		"zones":take("E1.opening").zones,"own":_selection.deployed})

var _point := {}
var _loads := {}
var _external := {}

func proof(saved: Dictionary) -> Dictionary:
	_point.clear()
	_external.clear()
	_loads = {"H4":{},"E5":{}}
	var snapshot: Dictionary = saved.get("H3",{})
	var world = take("E2.fleet")
	var cut: Dictionary = world.cursor()
	if snapshot.get("at")!=cut.at or snapshot.get("seq")!=cut.seq: return {"error":"vehicle_cut"}
	var receipt: Dictionary = saved.get("H3.material",{})
	if receipt.get("owner")!="H3" or not receipt.get("received") is Dictionary: return {"error":"missing_material"}
	var claims := {}
	for key in receipt.received:
		var pair = receipt.received[key]
		if not pair is Array or pair.size()!=2 or not pair[1] is Dictionary: return {"error":"invalid_return"}
		var data: Dictionary = pair[1]
		if not data.get("source") is Array or not data.get("actor") is String: return {"error":"missing_source"}
		var identity = JSON.parse_string(key)
		if not identity is Array or identity.size()!=3 or key!=JSON.stringify([data.source,data.actor,identity[2]]): return {"error":"invalid_return_key"}
		var transfer := {"target":data.get("target"),"measure":data.get("measure"),"slot":identity[2]}
		if data.get("correction")!="" or not world.returned(data.actor,data.source,pair[0],transfer): return {"error":"material_source"}
		var answer: Dictionary = parts["H3.material"].receipt(key)
		if answer.status not in ["applied","already_applied"] or not world.delivered(key,data,answer): return {"error":"unsettled_return"}
		claims[key] = {"generation":1,"at":pair[0],"payload":data}
	if not queue.matches_work("H3.material",claims): return {"error":"material_history"}
	for paths in snapshot.get("travel",{}).values():
		for track in paths:
			if track.start>cut.at or track.due<=cut.at or track.source[0]>cut.seq: return {"error":"motion_cut"}
	var rows: Dictionary = world.export_origins([]).get("H3",{})
	for root in rows:
		if rows[root].kind!="vehicle": continue
		for key in rows[root].hull.pressure:
			var pair = JSON.parse_string(key)
			var pressure: Dictionary = rows[root].hull.pressure[key]
			if not pair is Array or pair.size()!=2 or _external.has(key): return {"error":"pressure_identity"}
			var face: Dictionary = rows.get(pair[0],{})
			if pair[0]!=root and (face.get("placement",{}).get("host")!=root or face.get("hull",{}).get("interface",{}).get("part")!=pressure.get("part")):
				return {"error":"pressure_subject"}
			if not rows[root].hull.parts.has(pressure.get("part")): return {"error":"pressure_part"}
			_external[key] = {"from":pressure.get("from"),"point":pressure.get("point"),"normal":pressure.get("normal"),"load":pressure.get("load")}
		for part in rows[root].hull.loads:
			var load_record: Dictionary = rows[root].hull.loads[part]
			var subject: String = load_record.subject
			var kind: String = load_record.to
			if kind not in ["H4","E5"] or part!=load_record.part or load_record.since>cut.at: return {"error":"invalid_segment"}
			var bucket: Dictionary = _loads.get_or_add(kind,{})
			if bucket.has(part): return {"error":"duplicate_segment"}
			bucket[part] = {subject:load_record.since}
	_point = cut.duplicate()
	return {}

func _travel_request() -> Dictionary:
	return {"point":_evidence_cut}

func reconcile(records: Dictionary,point: Dictionary) -> String:
	if point!=_point or not at_evidence(point): return "obsolete_vehicle_point"
	var outstanding: Dictionary = records.E2.tracks
	var travel: Dictionary = _evidence_own.H3.travel
	for root in travel:
		for track in travel[root]:
			var key := JSON.stringify([track.source,track.slot])
			var proof: Dictionary = outstanding.get(key,{})
			if proof.get("root")!=root: return "different_vehicle_track"
			proof.erase("root")
			if proof!=track: return "different_vehicle_interval"
			outstanding.erase(key)
	if not outstanding.is_empty(): return "unclaimed_vehicle_balance"
	var issue: String = take("H2.verify_loads",[point,_external])
	_external.clear()
	return issue

func verify_loads(cut: Dictionary,segments: Dictionary,role: String) -> String:
	if ports.is_empty() or _point!=cut or take("E2.fleet").cursor()!=cut: return "obsolete_vehicle_point"
	if not _loads.has(role): return "unknown_recipient"
	var expected: Dictionary = _loads.get(role,{})
	_loads.erase(role)
	return "" if expected==segments else "vehicle_pressure_history"

func options(proof: Dictionary) -> Dictionary:
	if not running(): return {"status":"obsolete"}
	var known: Dictionary = take("D1.vehicle_material",[proof])
	if known.is_empty(): return {"status":"forbidden"}
	return {"status":"ok","ref":known.ref,"version":known.version,"until":known.until,"choices":fleet.options(known)}

func evacuation(cut: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary() or cut!=take("E2.fleet").cursor(): return {"error":"outside_end"}
	var rows: Dictionary = fleet.closing_rows()
	var result := {}
	for id in rows:
		var item: Dictionary = rows[id]
		if item.kind=="component":
			result[id] = {"kind":"component","root":item.placement.host,"trapped":item.hull.get("trapped",false)}
			continue
		var drivers := []
		var operators := []
		for name in item.hull.uses:
			var use: Dictionary = item.hull.uses[name]
			if not use.available or use.operator=="": continue
			operators.append(use.operator)
			if name in _driving[id]: drivers.append(use.operator)
		var custody: Dictionary = item.hull.get("recovery",{})
		var proven: bool = not item.has("departure") and (custody.get("completed","")!="" or custody.get("source")=="tow") and take("E2.fleet").current_recovery(id,custody)
		result[id] = {"kind":"vehicle","own":id in _selection.deployed,"drivers":drivers,"operators":operators,
			"receipt":custody.duplicate(true) if proven else {}}
		if item.has("departure"): result[id].departure = item.departure
	return {"rows":result}

func seal(proof_data: Dictionary) -> Dictionary:
	return fleet.seal(take("E2.fleet"),proof_data)

func schema() -> Dictionary:
	var hull := S.RESOURCE+["hull"]
	return S.grant({"version":3,"fields":{"hull":{"type":TYPE_DICTIONARY}},"relations":{"component":{"writer":"H3","fits":S.positioned}}},
		{"relations":["component"],"read":S.SPACE+["support","passage","hull"],
		"write":["geometry","placement","hull","support","passage"],"bounded":true,"evidence":true,"propose":true,"contact_source":true,
		"spatial_writes":true,"receive":true,"issue":true,"emit":S.SIGNALS,"deliver":["D3","D4","E3","H4","E5"],"partition":true,
		"exit":["vehicle","component"],"creation":{"vehicle":S.source(hull+["pose"],S.PLACE+["pose"],true),"component":S.source(hull,S.PLACE,true)}})

func import_prior(saved: Dictionary, versions: Dictionary, _storage) -> Dictionary:
	if saved.versions.get("H3")!=2: return saved
	var modules: Dictionary = saved.content.get("modules",{})
	if saved.owners.get("H3")!={"role":"H3"} or not saved.content.entities.get("H3",{}).is_empty(): return {}
	if not modules.get("H3",{}).get("fleet",{}).is_empty(): return {}
	for job in saved.agenda.jobs.values():
		if job.owner in ["H3","H3.material","E3.vehicle"]: return {}
	if not saved.owners.has("E3.vehicle"): saved.empty_evidence["E3.vehicle"] = "H3"
	if not saved.owners.has("H3.material"):
		if not preload("../runtime/agenda.gd").WorkScope.matches("H3.material",{},saved.agenda.generation,saved.agenda.jobs,saved.agenda.results): return {}
		saved.owners["H3.material"] = preload("../action/structural_contact.gd").record("H3")
	var address: Dictionary = saved.buildings.get("address",{})
	saved.versions.H3 = versions.H3
	saved.owners.H3.opening = {"address":address,"models":modules.get("G6",{}).get("vehicles",{}),"prior":{},"rows":{}}
	return saved

func restore_parts() -> String:
	if previous.get("H3",{}).get("role")=="H3" and fleet.falling_profiles().is_empty():
		previous.H3 = fleet.capture()
	return super.restore_parts()
