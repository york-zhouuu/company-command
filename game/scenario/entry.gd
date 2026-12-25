extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E1","after":[],
		"needs":["E2.read"],
		"schema":schema,
		"give":{"departure":[["C2"],departure],
			"opening":[["C2","G6","D3","D4","H3","B4","E3","E4","E2"],opening,1,true],
			"address":[["H1","C2","E5","H3","D4"],address,1,true],
			"layout":[["H1"],layout],"scene":[["G6"],scene]}}

var _scene := ""

static func scene_key(definition: Dictionary) -> String:
	return var_to_bytes(definition).hex_encode().sha256_text()

static func describe(definition: Dictionary) -> Dictionary:
	if not preload("../world/contract.gd").plain(definition) or not definition.has("version") or not definition.get("entities") is Dictionary:
		return {}
	var modules = definition.get("modules")
	if not modules is Dictionary or not modules.get("E1") is Dictionary or not modules.get("C2",{}) is Dictionary: return {}
	var address := address_of(definition)
	if address.has("error") or public_title(definition).strip_edges().is_empty(): return {}
	var modes := ["independent"]
	if not address.is_empty():
		modes = ["point"]
		if modules.E1.get("interval_us",0)==0: modes.append("new")
	return {"title":public_title(definition),"version":definition.version,"modes":modes,"key":scene_key(definition)}

func scene() -> Dictionary:
	return {"key":_scene,"mode":startup_mode}

var _formation := {}
var _extraction := {}
var _scenario := {}
var _objectives := {}
var _tasks := {}
var _address := {}
var _sites := {}
var _environment = preload("environment.gd").new()

# Used before attachment to restrict a legacy save to this battle.
static func address_of(content: Dictionary) -> Dictionary:
	var modules: Dictionary = content.get("modules",{})
	var mission: Dictionary = modules.get("E1",{})
	var place = mission.get("campaign",{})
	if not place is Dictionary: return {"error":"invalid_campaign_address"}
	var people: Dictionary = modules.get("C2",{})
	var id = people.get("campaign","") if place.is_empty() else place.get("id")
	var location = place.get("location","")
	if not id is String or not location is String or (not place.is_empty() and id==""):
		return {"error":"invalid_campaign_address"}
	if people.get("campaign",id)!=id: return {"error":"campaign_mismatch"}
	return {} if id=="" else {"id":id,"location":location}

static func new_decision_seed() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

static func public_title(content: Dictionary) -> String:
	var title = content.get("modules",{}).get("E1",{}).get("public_title","")
	return title if title is String else ""

func begin(content: Dictionary, storage) -> String:
	if content.entities.has("H1") or content.entities.has("H2"): return "foreign_structure_source"
	var modules: Dictionary = content.get("modules",{})
	var mission: Dictionary = modules.get("E1",{})
	_scene = storage.scene_key
	_scenario = mission.duplicate(true)
	_objectives = modules.get("D4",{}).duplicate(true)
	_tasks = modules.get("D5",{}).duplicate(true)
	_sites = mission.get("sites",{}).duplicate(true)
	_address = address_of(content)
	if _address.has("error"): return _address.error
	var source: Dictionary = storage.source.call()
	if source.has("error"): return source.error
	_extraction = preload("../resources/extraction_catalog.gd").freeze(mission,_objectives,modules.get("C2",{}),_tasks.get("initial",[]),_address.is_empty() or campaign_use=="local")
	if _extraction.has("error"): return _extraction.error
	var original: Dictionary = storage.decision_basis.call()
	if original.has("error"): return original.error
	_extraction.seed = original.seed
	_formation = preload("../resources/formation_catalog.gd").freeze(content,_extraction.side,source.get("initial",true))
	if _formation.has("error"): return _formation.error
	if source.has("preparation"): _formation.preparation = source.preparation.duplicate(true)
	for allegiance in _formation.sides.values():
		if allegiance!=_extraction.side and not _extraction.other_zones.has(allegiance):
			return "missing_extraction_zone/"+allegiance
	if source.is_empty(): return storage.confirm.call(_address)
	if source.id!=_address.get("id"): return "foreign_campaign"
	# A root denotes the very beginning of its frozen definition. Other
	# battles explicitly state even a zero interval. On restore the same
	# calculation proves the old origin without advancing it a second time.
	var gap = mission.get("interval_us",0 if source.initial else null)
	if not gap is int or gap<0 or (source.initial and gap!=0): return "invalid_campaign_interval"
	if gap>9223372036854775807-source.end_us: return "invalid_campaign_time"
	var opening_at: int = source.end_us+gap
	if source.has("start_us") and source.start_us!=opening_at: return "changed_start"
	return storage.confirm.call(_address,opening_at)

# The receipt verifies the hidden basis and frozen conditions together.
# It never includes the actual seed or an outcome.
static func decision_receipt(seed: String, definition: Dictionary, campaign: Dictionary) -> Dictionary:
	return {"extraction":("U1/1/"+seed+"/"+var_to_bytes([definition,campaign]).hex_encode()).sha256_text()}

func proof(_saved: Dictionary) -> Dictionary:
	return decision_receipt(_extraction.seed,_objectives,_scenario.get("campaign",{}))

func opening(caller: String) -> Dictionary:
	if caller=="C2": return _formation.duplicate(true)
	if caller=="E2":
		return {"zones":_extraction.zones.duplicate(),"side":_extraction.side,
			"declared_people":_formation.actors.keys()}
	if caller=="D3":
		var zones: Dictionary = _extraction.other_zones.duplicate(true)
		zones[_extraction.side] = _extraction.zones.duplicate()
		return {"side":_extraction.side,"zones_by_side":zones}
	if caller == "G6":
		return {"propagation":_scenario.get("propagation",{}),"seat":_scenario.get("player_post",""),"map":_scenario.get("public_map",{}).duplicate(true),
			"stations":_scenario.get("command_stations",[]).duplicate(true),
			"missions":_tasks.get("initial",[]).duplicate(true),"objectives":_objectives.get("objectives",[]).duplicate(true),
			"deployment_sides":_formation.sides.duplicate(true),"actors":_formation.actors.duplicate()}
	if caller=="D4":
		var rules := _extraction.duplicate(true)
		rules.erase("other_zones")
		rules.campaign = "" if campaign_use=="local" else _address.get("id","")
		return rules
	return {"zones":_extraction.zones.duplicate(),"side":_extraction.side}

# The issue list is frozen before the first admission, including reinforcements.
func departure(actor: String) -> Dictionary:
	if not _formation.actors.has(actor): return {}
	var side: String = _formation.sides[actor]
	var zones: Dictionary = _extraction.zones if side==_extraction.side else _extraction.other_zones[side]
	var points := {}
	for name in zones:
		points[name] = {"id":preload("../resources/extraction_catalog.gd").anchor(side,name),"point":zones[name].get_center()}
	return points

func address(caller: String) -> Dictionary:
	# A roster can continue without a persistent battlefield. Site records and
	# their D4 proof then have no address, including on same-battle restore.
	if caller not in ["C2","E5","H3"] and _address.get("location","")=="": return {}
	return _address.duplicate()

func layout() -> Dictionary:
	return _sites.duplicate(true)

func mount(_content: Dictionary) -> String:
	_environment.bind(take("E2.read",[{}]),queue.bind("E1",_environment))
	parts.E1 = _environment
	return ""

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
