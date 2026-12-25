extends RefCounted
## A single H1 candidate. Only restoration of this exact battle may supply an origin.
const Generator = preload("../structures/generator.gd")
const Origin = preload("../structures/origin.gd")
var generator = Generator.new()
var permit
var address = {}
var revision = 0
var run: String
var _frozen = {}
var _request = {}

func _init(instance: String) -> void:
	run = instance

func begin(plan: Dictionary, location: Dictionary, resources: Dictionary, saved: Dictionary) -> String:
	address = location.duplicate()
	_frozen = resources.get("buildings",{}).duplicate(true)
	_frozen["sensory_materials"] = resources.get("sensory",{}).get("materials",{}).duplicate(true)
	if not generator.mechanisms.is_empty(): _frozen.interactions = generator.mechanisms.duplicate(true)
	_request = plan.duplicate(true)
	if not saved.is_empty():
		return _recover(saved,resources)
	return generator.prepare(run,plan,resources)

func _recover(bundle: Dictionary, resources: Dictionary) -> String:
	if bundle.get("address") != address or bundle.get("kit") != _frozen or not bundle.get("revision") is int:
		return "incompatible_location"
	revision = bundle.revision
	var issue: String = generator.recover(run,bundle.get("origin",{}),resources)
	if issue == "" and _request.has("terrain") and generator.sites.get("terrain") != _request.terrain:
		return "changed_campaign_terrain"
	return issue

func advance(amount: int) -> String:
	return generator.continue_build(run,amount)

func initial(entities: Dictionary) -> String:
	entities.H1 = generator.adopted.rows.duplicate(true)
	for id in generator.adopted.spaces:
		if not entities.H1.has(id):
			return "missing_campaign_space/"+id
	return generator.bind_initial(entities,_request.get("bindings",[]))

func attach(world) -> String:
	var root: Dictionary = generator.adopted
	var start = world.entry(1)
	for id in root.spaces:
		if start.get("patch",{}).get(id,{}).get("origin") != "H1":
			return "unbound_origin/"+id
	for key in root.origins:
		var item: Dictionary = start.patch.get(key,{})
		if not item.is_empty() and item.origin != "H1":
			return "conflicting_origin/"+key
		if item.is_empty() and revision == 0:
			return "incomplete_origin/"+key
	# Recheck the original installation only. A supply lost later in the
	# battle must not prevent restoration of the damaged mechanism.
	for link in root.openings.values():
		if not link.has("mechanism"): continue
		var rule: Dictionary = generator.mechanisms[link.mechanism]
		if not rule.has("power"): continue
		var hinge: Dictionary = root.rows[link.leaf].structure.hinge
		var supply: Dictionary = start.patch.get(hinge.supply,{})
		var placement: Dictionary = supply.get("placement",{})
		if supply.get("origin")!="E5" or supply.get("model")!=rule.power.model or placement.get("relation")!="mounted" or placement.host!=hinge.feed_host or not root.rows.has(hinge.feed_host):
			return "missing_drive_supply/"+link.key
	permit = Origin.new(root,generator.kit.data,world)
	return ""

func capture() -> Dictionary:
	return {"address":address,"revision":revision,"kit":_frozen,"origin":generator.adopted}

func restore(saved: Dictionary) -> bool:
	# Geometry has already been rebuilt from this owner's saved origin.
	return saved == capture()

func close() -> void:
	if permit != null:
		permit.close()
	generator.cancel()
