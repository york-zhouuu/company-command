extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E1","after":[],
		"needs":["E2.read"],
		"schema":schema,
		"give":{"opening":[["G6","D4","H3"],opening,1,true],
			"address":[["H1","E5","H3","D4"],address],
			"layout":[["H1"],layout],
			"environment":[["G2"],_climate]}}

var _scenario := {}
var _objectives := {}
var _tasks := {}
var _address := {}
var _sites := {}
var _environment = preload("environment.gd").new()

func begin(content: Dictionary, _storage) -> String:
	if content.entities.has("H1") or content.entities.has("H2"): return "foreign_structure_source"
	var modules: Dictionary = content.get("modules",{})
	var mission: Dictionary = modules.get("E1",{})
	_scenario = mission.duplicate(true)
	_objectives = modules.get("D4",{}).duplicate(true)
	_tasks = modules.get("D5",{}).duplicate(true)
	for zone in _objectives.get("exits",[]):
		if not zone is AABB or not zone.has_volume(): return "invalid_exit"
	_sites = mission.get("sites",{}).duplicate(true)
	var place: Dictionary = mission.get("campaign",{})
	if not place.is_empty():
		for key in ["id","location"]:
			if not place.get(key) is String or place[key] == "": return "invalid_campaign_address"
			_address[key] = place[key]
	return ""

func opening(caller: String) -> Dictionary:
	if caller == "G6":
		return {"seat":_scenario.get("player_post",""),"map":_scenario.get("public_map",{}).duplicate(true),
			"stations":_scenario.get("command_stations",[]).duplicate(true),
			"missions":_tasks.get("initial",[]).duplicate(true),"objectives":_objectives.get("objectives",[]).duplicate(true)}
	var result := {"exits":_objectives.get("exits",[]).duplicate(true)}
	if caller == "D4": result.withdraw_present = _objectives.get("withdraw_present",true)
	return result

func address() -> Dictionary:
	return _address.duplicate()

func layout() -> Dictionary:
	return _sites.duplicate(true)

func mount(_content: Dictionary) -> String:
	_environment.bind(take("E2.read",[{}]),queue.bind("E1",_environment))
	parts.E1 = _environment
	return ""

func _climate() -> Callable:
	return _environment.environment

static func _geometry(value: Dictionary) -> bool:
	return value.has("version") and value.get("uses") is Array and value.get("physical") is bool

static func _mobile(value: Dictionary) -> bool:
	return value.get("methods") is Array and value.get("requirements",{}) is Dictionary

func schema() -> Dictionary:
	return S.grant({"version":2,"fields":{
		"geometry":{"type":TYPE_DICTIONARY,"writers":["H2","H3","E5"],"accept":_geometry},
		"mass":{"type":TYPE_FLOAT,"minimum":0,"writers":[]},
		"mobility":{"type":TYPE_DICTIONARY,"writers":[],"accept":_mobile},
		"environment":{"type":TYPE_DICTIONARY},"socket":{"type":TYPE_ARRAY,"writers":[]}}},
		{"propose":true,"read":S.LOCAL+["environment"],"write":["environment"],"exit":["resource"],
		"creation":{"terrain":S.source(S.PHYSICAL+["environment","support","passage"],S.PLACE),
			"resource":S.source(S.RESOURCE,S.PLACE+["capacity"],true)}})
