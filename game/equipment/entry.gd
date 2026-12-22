extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E5","after":["B2","H2","C2"],
		"needs":["D1.action_proof","D1.backup","G6.device_coverage","E1.address","E2.read","E2.evidence","C2.roster","G3.reach","G3.device","H4.layers","B1.instruments","E3.vehicle_inputs","H3.verify_loads","H2.verify_loads"],
		"schema":schema,"register":"equipment","seal":seal,"deploy_after":["H3"],
		"import_prior":import_prior,
		"give":{"receipt":[["E2"],gear.layer_receipt],
			"media_protection":[["H4"],gear.media_protection],
			"medical":[["H4","E3"],gear.medical],
			"vehicle_supply":[["H3"],vehicle_supply],
			"equipment":[["C4","H5","H3"],gear.consumer,1,true],
			"occupied":[["G3"],gear.occupied],
			"endpoint":[["B1","E3"],endpoint],
			"profiles":[["E3"],gear.falling_profiles],
			"fieldwork":[["E3"],gear.fieldwork]}}

const Gear = preload("equipment.gd")
var gear = Gear.new()
var _storage

func begin(_content: Dictionary, storage) -> String:
	_storage = storage
	return ""

func deploy(plan: Dictionary) -> String:
	return gear.deploy(plan,take("E1.address"),_storage,{"owners":previous} if restoring else {},ports["G6.device_coverage"])

func mount(content: Dictionary) -> String:
	parts.E5 = gear
	if not preload("checkpoint.gd").compatible(content,take("E2.evidence")): return "incompatible_opening"
	var error: String = gear.install(take("E2.read",[{}]),queue,ports["G3.reach"],ports["G3.device"])
	if error != "": return error
	gear.bind_layers(ports["H4.layers"])
	queue.after_settlement(gear.deliver_samples)
	return ""

func ready() -> String:
	gear.attach_samples(ports["B1.instruments"])
	return ""

func vehicle_supply(id: String,revision: int,index: int,key: String,cut: Dictionary) -> Dictionary:
	if cut.get("run")!=run or not ports.has("E3.vehicle_inputs"): return {"status":"obsolete"}
	var mandate: Dictionary = take("E3.vehicle_inputs",[id,revision,index,key,cut])
	if mandate.is_empty(): return {"status":"forbidden"}
	return gear.vehicle_supply(mandate,key,cut)

func endpoint():
	var port = gear.endpoint(take("C2.roster"))
	port.backup = ports["D1.backup"]
	return port

func seal(proof_data: Dictionary) -> Dictionary:
	return gear.seal(battle,branch,proof_data)

func proof(saved: Dictionary) -> Dictionary:
	return {} if preload("checkpoint.gd").consistent(saved.E5,take("E2.evidence")) else {"error":"inconsistent_history"}

func reconcile(_records: Dictionary,point: Dictionary) -> String:
	var vehicles := {}
	var buildings := {}
	var rows: Dictionary = gear.snapshot(point)
	for id in rows:
		for permit in rows[id].service.get("backup",{}).values():
			if not take("D1.action_proof",[point,permit]): return "backup_authorization"
		var active: Dictionary = rows[id].service.pressure
		for part in active:
			var bucket: Dictionary = vehicles if part is String and part.begins_with("[\"H3\",") else buildings
			bucket.get_or_add(part,{})[id] = active[part].since
	var error: String = take("H2.verify_loads",[point,buildings])
	if error!="": return error
	return take("H3.verify_loads",[point,vehicles])

func schema() -> Dictionary:
	var device := S.source(S.PHYSICAL+["model","owner","functions","stock","socket","inscriptions","service"],
		S.PLACE+["model","functions","stock","service"],true)
	return S.grant(Gear.declaration(),{"creation":{"device":device},"relations":["mounted","carried"],"contact_source":true,
		"read":S.SPACE+S.LIMITS+["identity","functions","socket","model","stock","service","owner","inscriptions","mass","mobility","hull"],
		"write":["placement","geometry","stock","functions","owner","service","inscriptions"],"receive":true,"issue":true,
		"emit":S.SIGNALS,"propose":true,"evidence":true,"deliver":["D3","D4","H4","E5"],"spatial_writes":true,
		"partition":true,"accepts":"device"})

func import_prior(saved: Dictionary, _versions: Dictionary, storage) -> Dictionary:
	return preload("checkpoint.gd").migrate(saved,storage) if saved.versions.get("E5")==2 else saved
