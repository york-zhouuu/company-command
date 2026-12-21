extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"H1","after":["E1","G6"],
		"needs":["E1.layout","E1.address","E2.location","E2.structures","H2.evolution"],
		"schema":schema,"import_prior":import_prior,"register":"place","seal":finalize,
		"give":{"structure":[["H2"],structure]}}

var _site

func begin(content: Dictionary, storage) -> String:
	if restoring and previous.get("H1",{}).is_empty(): return "missing_location"
	_site = preload("site.gd").new(storage,run)
	parts.H1 = _site
	return _site.begin(take("E1.layout"),take("E1.address"),content.get("modules",{}).get("G6",{}),previous.get("H1",{}))

func progress(amount: int) -> String:
	return _site.advance(amount)

func deploy(plan: Dictionary) -> String:
	return "" if restoring else _site.initial(plan.entities)

func mount(_content: Dictionary) -> String:
	return _site.attach(take("E2.location"))

func structure() -> Dictionary:
	return {"kit":_site.generator.kit,"origin":_site.generator.adopted,"prior":_site.prior_state(),
		"previous":_site.previous,"revision":_site.revision,"permit":_site.permit}

func phase(next: String) -> void:
	super.phase(next)
	if _site != null and _site.permit != null: _site.permit.phase(next)

func import_prior(saved: Dictionary, _versions: Dictionary, _storage) -> Dictionary:
	if saved.owners.has("H1") or not saved.get("buildings") is Dictionary: return {}
	saved.owners.H1 = saved.buildings
	return saved

func finalize(_proof: Dictionary) -> Dictionary:
	return _site.campaign(take("E2.structures"),take("H2.evolution"))

static func _passage(v: Dictionary) -> bool:
	return v.get("open") is bool and v.get("directions") is Array and v.get("methods") is Array

static func _support(v: Dictionary) -> bool:
	return v.get("active") is bool and v.get("span") is String and (v.get("bearing") is float or v.get("bearing") is int) and v.bearing >= 0 and v.get("sample_limit",0)>0

static func _provider(role: String,row: Dictionary,_v,_contributors: Array) -> bool:
	return role == ("H3" if row.kind in ["vehicle","component"] else "H2")

static func _fits(surface: Dictionary,load: Dictionary) -> bool:
	return surface.active and surface.span == load.get("span") and load.get("mass") != null and (surface.get("structural",false) or surface.bearing >= load.mass)

func schema() -> Dictionary:
	return S.grant({"version":4,"fields":{
		"support":{"type":TYPE_DICTIONARY,"writers":["H2","H3"],"authorize":_provider,"accept":_support,"acquire":{"E3":_fits}},
		"passage":{"type":TYPE_DICTIONARY,"writers":["H2","H3"],"authorize":_provider,"accept":_passage}},
		"relations":{"structure":{"writer":"H2","fits":S.positioned}}},
		{"relations":["structure"],"read":[],"creation":{"building":S.source(S.RESOURCE+["structure"],S.PLACE),
		"fixture":S.source(S.RESOURCE+["structure"],S.PLACE+["structure"])}})
