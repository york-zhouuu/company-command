extends RefCounted
## A single E1 candidate. Campaign state is separate from a battle checkpoint.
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

# A pre-damage slot can be upgraded only with a complete H1 origin and
# no accepted or pending legacy structural transaction. Never rewrite it.
func migrate_unoccupied(saved: Dictionary, versions: Dictionary) -> Dictionary:
	var envelope = saved.get("buildings",{})
	var origin = envelope.get("origin",{})
	if not origin.get("origins") is Dictionary or not origin.origins.is_empty() or not envelope.get("address",{}).is_empty():
		return {"error":"missing_lossless_structure_history"}
	var prior = saved.versions.duplicate()
	prior.H2 = versions.H2
	if prior!=versions or not saved.has("owners") or not saved.has("agenda"):
		return {"error":"incompatible_versions"}
	for job in saved.agenda.get("jobs",{}).values():
		if job.owner=="H2":
			return {"error":"unsupported_legacy_work"}
	var converted = saved.duplicate(true)
	converted.versions = prior
	converted.owners.H2 = {"format":3,"kit":origin.revision,"initial":{},
		"work":{"revision":envelope.revision,"at":0,"rates":{},"since":{},"air":{},"loads":{},"held":{},"last":[]}}
	for role in ["E3","H3","E5"]:
		converted.owners[role+".material"] = {"version":1,"owner":role,"received":{}}
	return converted

func begin(content: Dictionary, saved: Dictionary) -> String:
	var modules: Dictionary = content.get("modules",{})
	var scenario: Dictionary = modules.get("E1",{})
	var plan: Dictionary = scenario.get("sites",{})
	var resources: Dictionary = modules.get("G6",{})
	address = scenario.get("campaign",{}).duplicate(true)
	if not address.is_empty():
		for field in ["id","location"]:
			if not address.get(field) is String or address[field].is_empty():
				return "invalid_campaign_address"
		address = {"id":address.id,"location":address.location}
	_frozen = resources.get("buildings",{}).duplicate(true)
	_frozen["sensory_materials"] = resources.get("sensory",{}).get("materials",{}).duplicate(true)
	_request = plan.duplicate(true)
	if not saved.is_empty():
		return _recover(saved.get("buildings",{}),resources)
	if not address.is_empty():
		var slot: Dictionary = _store.place(address)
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

func commit(world, evolution: Dictionary, health: Dictionary, equipment: Dictionary) -> String:
	if address.is_empty():
		return _store.commit_campaign({},health,equipment)
	var bundle = capture()
	bundle.sources = world.export_origins(["H1","H2"])
	if not bundle.sources.has("H1"):
		return "unconfirmed_location"
	bundle.evolution = evolution
	return _store.commit_campaign(bundle,health,equipment)

func prior_state() -> Dictionary:
	return _prior.duplicate(true)

func close() -> void:
	if permit != null:
		permit.close()
	generator.cancel()
