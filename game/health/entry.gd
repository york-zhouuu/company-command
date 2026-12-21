extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"H4","after":["E5"],
		"needs":["C2.people","C2.actors","E2.read","E2.evidence","E5.medical"],
		"schema":schema,"check":["H2"],"history":service.history,"register":"people","seal":seal,
		"import_prior":import_prior,
		"give":{"layers":[["E5"],service.layer_demands],
			"care":[["E3"],service.care_part],
			"receipt":[["E2"],service.receipt],
			"prior":[["C2"],prior],
			"station":[["H3"],service.station],
			"occupied":[["H3"],service.occupied],
			"options":[["C4"],options]}}

var service = preload("service.gd").new()
var _holds := {}

func prior() -> Dictionary:
	return previous.get("H4",{}).get("prior",{}).duplicate(true)

func mount(_content: Dictionary) -> String:
	parts.H4 = service
	var actors: Dictionary = take("C2.actors")
	return service.install(take("C2.people"),take("E2.read",[{"ids":actors.keys()}]),take("E5.medical"),queue)

func options() -> Callable:
	return take("C2.people").medical.options

func seal(conclusion: Dictionary) -> Dictionary:
	return service.seal(conclusion)

func proof(saved: Dictionary) -> Dictionary:
	_holds.clear()
	return {} if preload("checkpoint.gd").same_boundary(saved.H4,take("E2.evidence"),_holds) else {"error":"inconsistent_history"}

func reconcile(records: Dictionary,_point: Dictionary) -> String:
	for part in _holds:
		for actor in _holds[part]:
			if records.H2.holds.get(part,{}).get(actor,{}).get("since") != _holds[part][actor]:
				return "pressure_history"
	return ""

func schema() -> Dictionary:
	return S.grant(preload("body.gd").declaration(),{"read":S.LOCAL+["pose","injuries","body_limits"],"write":["injuries","body_limits"],
		"bounded":true,"evidence":true,"propose":true,"emit":S.SIGNALS,"receive":true,"issue":true,"accepts":"person",
		"deliver":["C2","D3","D4","D1","H4","E5"]})

func import_prior(saved: Dictionary, _versions: Dictionary, storage) -> Dictionary:
	return preload("checkpoint.gd").empty_upgrade(saved,storage) if saved.versions.get("H4")==2 else saved
