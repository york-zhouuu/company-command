extends "../runtime/participant.gd"

func manifest() -> Dictionary:
	return {"id":"G6","after":["E1"],"deploy_after":["E5"],
		"needs":["E1.opening"],
		"give":{"propagation":[["E2","H2","H3","H4","E5","G3","H5"],_propagation.view,1,true],"model_bundle":[["X3"],model_bundle],
			"medical":[["H4"],medical],"method_terms":[["D1","D2","E3"],terms],
			"device_coverage":[["E5"],geometry.device_coverage],"vehicle_targets":[["H3"],vehicle_targets],"geometry":[["H1","H2","G3","H3"],geometry.lookup],
			"sensory_parts":[["E2"],geometry.resolve],
			"visibility":[["B1","B2","B4","D1","D4","D5","C2","E2"],settings,1,true],
			"channels":[["E3","B1"],radio]}}

var _models = preload("model_catalog.gd").new()

func model_bundle(reference: Dictionary) -> Dictionary:
	return _models.select_bundle(reference)

var _propagation = preload("propagation_catalog.gd").new()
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
	if startup_mode != "history" and supplied.has("G6.model_bundle"):
		var missing: String = _models.freeze()
		if missing != "": return missing
	var modules: Dictionary = content.get("modules",{})
	var error: String = geometry.install(Callable(),null,modules.get("G6",{}),restoring)
	if error != "": return error
	error = _medical.freeze(modules.get("G6",{}).get("medical",{}))
	if error!="": return error
	error = _methods.freeze(modules,content.get("equipment",{}),_medical)
	if error!="": return error
	parts.G6 = geometry
	var opening: Dictionary = take("E1.opening")
	error = _propagation.freeze(opening.propagation,modules.get("G6",{}),content.get("equipment",{}))
	if error!="": return error
	var frozen := preload("vehicle_catalog.gd").freeze_targets(opening)
	if frozen.has("error"): return frozen.error
	_targets = frozen
	error = _visibility.freeze(modules,opening)
	if error != "": return error
	error = _channels.freeze(modules.get("G6",{}).get("communication",{}))
	_channels.sentence_marks = _visibility.rules.terminators
	return error

func deploy(plan: Dictionary) -> String:
	return _propagation.coverage(plan,supplied.get("G6.propagation",[]),geometry.device_coverage)

func vehicle_targets() -> Dictionary:
	return _targets.duplicate(true)

func settings(caller: String) -> Dictionary:
	if caller=="B4": return _visibility.public_rules()
	if caller=="E2":
		var limits := {}
		for name in ["step","bearing","surface"]:
			if _visibility.rules.has(name): limits[name] = _visibility.rules[name]
		return limits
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
