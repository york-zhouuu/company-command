extends "../runtime/participant.gd"

func manifest() -> Dictionary:
	return {"id":"G6","after":["E1"],
		"needs":["E1.opening"],
		"give":{"medical":[["C2"],medical],"method_terms":[["D1","D2","E3"],terms],
			"device_coverage":[["E5"],geometry.device_coverage],"vehicle_targets":[["H3"],vehicle_targets],"geometry":[["H1","H2","B2","G3","H3"],geometry.lookup],
			"visibility":[["B1","B2","B4","D1","D4","D5","C2"],settings,1,true],
			"channels":[["E3","B1"],radio]}}

var _targets := {}
var _medical = preload("medical_catalog.gd").new()
var _methods = preload("action_methods.gd").new()

func medical():
	return _medical

func terms() -> Callable:
	return _methods.lookup

var geometry = preload("geometry_catalog.gd").new()
var _visibility = preload("visibility_catalog.gd").new()
var _channels = preload("communication_catalog.gd").new()

func begin(content: Dictionary, _storage) -> String:
	var modules: Dictionary = content.get("modules",{})
	var error: String = geometry.install(Callable(),null,modules.get("G6",{}),restoring)
	if error != "": return error
	error = _medical.freeze(modules.get("G6",{}).get("medical",{}))
	if error!="": return error
	error = _methods.freeze(modules,content.get("equipment",{}),_medical)
	if error!="": return error
	parts.G6 = geometry
	var opening: Dictionary = take("E1.opening")
	var frozen := preload("vehicle_catalog.gd").freeze_targets(opening)
	if frozen.has("error"): return frozen.error
	_targets = frozen
	error = _visibility.freeze(modules,opening)
	if error != "": return error
	error = _channels.freeze(modules.get("G6",{}).get("communication",{}))
	_channels.sentence_marks = _visibility.rules.terminators
	return error

func vehicle_targets() -> Dictionary:
	return _targets.duplicate(true)

func settings(caller: String) -> Dictionary:
	if caller=="B4": return _visibility.public_rules()
	var result := {"rules":_visibility.rules.duplicate(true)}
	if caller=="B1": result.stations = _visibility.stations.duplicate(true)
	if caller in ["C2","D5"]: result.posts = _visibility.posts.duplicate(true)
	if caller=="D4": result.objectives = _visibility.objectives.duplicate(true)
	if caller in ["D4","D5"]: result.missions = _visibility.missions.duplicate(true)
	if caller=="C2":
		result.seat = _visibility.seat
		result.side = _visibility.side
	return result

func radio() -> Dictionary:
	return {"revision":_channels.revision,"channels":_channels.channels.duplicate(true),
		"sentence_marks":_channels.sentence_marks,"sentences":_channels.sentences}
