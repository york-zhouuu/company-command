extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E5","after":["B2","H2","C2"],
		"needs":["E1.address","E2.read","E2.evidence","C2.roster","G3.reach","G3.device","H4.layers","B1.instruments"],
		"schema":schema,"register":"equipment","seal":seal,"deploy_after":["H3"],
		"import_prior":import_prior,
		"give":{"receipt":[["E2"],gear.layer_receipt],
			"medical":[["H4","E3"],gear.medical],
			"equipment":[["C4","H5","H3"],gear.consumer,1,true],
			"occupied":[["H3"],gear.occupied],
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
	return gear.deploy(plan,take("E1.address"),_storage,{"owners":previous} if restoring else {})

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

func endpoint():
	return gear.endpoint(take("C2.roster"))

func seal(proof_data: Dictionary) -> Dictionary:
	return gear.seal(battle,branch,proof_data)

func proof(saved: Dictionary) -> Dictionary:
	return {} if preload("checkpoint.gd").consistent(saved.E5,take("E2.evidence")) else {"error":"inconsistent_history"}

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
