extends RefCounted
## A single H1 candidate. Campaign state is separate from a battle checkpoint.
const Generator = preload("../structures/generator.gd")
const Origin = preload("../structures/origin.gd")
var generator = Generator.new()
var permit
var address = {}
var revision = 0
var previous = {}
var run: String
var _store
var _frozen = {}
var _request = {}
var _prior = {}

func _init(vault, instance: String) -> void:
	run = instance
	_store = vault

func begin(plan: Dictionary, location: Dictionary, resources: Dictionary, saved: Dictionary) -> String:
	address = location.duplicate()
	_frozen = resources.get("buildings",{}).duplicate(true)
	_frozen["sensory_materials"] = resources.get("sensory",{}).get("materials",{}).duplicate(true)
	_request = plan.duplicate(true)
	if not saved.is_empty():
		return _recover(saved,resources)
	if not address.is_empty():
		var slot: Dictionary = _store.place.call(address)
		if slot.has("error"):
			return slot.error
		if not slot.is_empty():
			var issue = _recover(slot,resources)
			if not issue.is_empty():
				return issue
			previous = slot.get("sources",{})
			if not previous.has("H1") or not slot.get("evolution") is Dictionary:
				return "incomplete_location"
			_prior = slot.evolution
			for owner in previous:
				for key in previous[owner]:
					var p: Dictionary = previous[owner][key].get("structure",{})
					if _prior.get("accrued",{}).has(key):
						p.wear += _prior.accrued[key]
					if p.has("resting"):
						for host in p.resting.keys():
							if p.resting[host].kind not in ["terrain","fixture","ground","building"]:
								p.resting.erase(host)
			return ""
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
	if not previous.is_empty():
		for owner in previous:
			if owner not in ["H1","H2"]:
				return "foreign_campaign_owner"
			entities[owner] = previous[owner].duplicate(true)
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
	permit = Origin.new(root,generator.kit.data,world)
	return ""

func capture() -> Dictionary:
	return {"address":address,"revision":revision,"kit":_frozen,"origin":generator.adopted}

func restore(saved: Dictionary) -> bool:
	# Geometry has already been rebuilt from this owner's saved origin.
	return saved == capture()

func campaign(sources: Dictionary, evolution: Dictionary) -> Dictionary:
	if address.is_empty(): return {}
	if not sources.has("H1"): return {"error":"unconfirmed_location"}
	var bundle := capture()
	bundle.sources = sources
	bundle.evolution = evolution
	return bundle

func prior_state() -> Dictionary:
	return _prior.duplicate(true)

func close() -> void:
	if permit != null:
		permit.close()
	generator.cancel()
