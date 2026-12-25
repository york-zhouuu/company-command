extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"H1","version":2,"upgrade":{"prior":1,"world_prior":4,"call":upgrade_layout},"after":["E1","G6"],
		"needs":["E1.layout","E1.address","E2.location","G6.interaction_rules"],
		"schema":schema,"import_prior":import_prior,
		"give":{"contact_proof":[["D2","E3"],contact_proof],"contact":[["D2","E3"],contact,1,true],"structure":[["H2"],structure]}}

var _site
func begin(content: Dictionary, _storage) -> String:
	if restoring and previous.get("H1",{}).is_empty(): return "missing_location"
	_site = preload("site.gd").new(run)
	_site.generator.mechanisms = take("G6.interaction_rules")
	parts.H1 = _site
	return _site.begin(take("E1.layout"),take("E1.address"),content.get("modules",{}).get("G6",{}),previous.get("H1",{}))

func progress(amount: int) -> String:
	return _site.advance(amount)

func deploy(plan: Dictionary) -> String:
	return "" if restoring else _site.initial(plan.entities)

func mount(_content: Dictionary) -> String:
	return _site.attach(take("E2.location"))

func contact(request: Dictionary, cut: Dictionary, caller: String) -> Dictionary:
	if not running() or _site.permit==null: return {"status":"obsolete"}
	return _site.permit.contact(request,cut,caller)

func contact_proof(point: Dictionary, query: Dictionary) -> bool:
	if not at_evidence(point) or _site.permit==null: return false
	var prior := {"run":point.run,"seq":query.basis[0],"at":query.basis[1]}
	if prior.seq>point.seq or prior.at>point.at or prior.seq==point.seq and not query.get("waiting",false): return false
	return _site.permit.original(query.request,prior,query.station)

func structure() -> Dictionary:
	return {"kit":_site.generator.kit,"origin":_site.generator.adopted,
		"revision":_site.revision,"permit":_site.permit.material_use}

func phase(next: String) -> void:
	super.phase(next)
	if _site != null and _site.permit != null: _site.permit.phase(next)

func import_prior(saved: Dictionary, _versions: Dictionary, _storage) -> Dictionary:
	if saved.owners.has("H1") or not saved.get("buildings") is Dictionary: return {}
	saved.owners.H1 = saved.buildings
	return saved

static func _passage(v: Dictionary) -> bool:
	return v.get("open") is bool and v.get("directions") is Array and v.get("methods") is Array

static func _support(v: Dictionary) -> bool:
	return v.get("active") is bool and v.get("span") is String and (v.get("bearing") is float or v.get("bearing") is int) and v.bearing >= 0 and v.get("sample_limit",0)>0

static func _provider(role: String,row: Dictionary,_v,_contributors: Array) -> bool:
	return role == ("H3" if row.kind in ["vehicle","component"] else "H2")

static func _fits(surface: Dictionary,load: Dictionary) -> bool:
	return surface.active and surface.span == load.get("span") and load.get("mass") != null and (surface.get("structural",false) or surface.bearing >= load.mass)

func upgrade_layout(own: Dictionary, receipt: Dictionary, signed: bool) -> Dictionary:
	var root: Dictionary = own.get("H1",{}).get("origin",{})
	if root.is_empty(): return {}
	for link in root.get("openings",{}).values():
		if link.get("operable",false) or link.has("mechanism"): return {}
	for row in root.get("rows",{}).values():
		if row.get("passage",{}).get("operable",false): return {}
		var hinge: Dictionary = row.get("structure",{}).get("hinge",{})
		if not hinge.is_empty() and (hinge.size()!=2 or not hinge.has_all(["rest","pose"])): return {}
	for ref in root.get("contacts",{}).values():
		if ref.has("controls") or ref.has("mechanism"): return {}
	return retained_fragments(own,receipt,signed)

func schema() -> Dictionary:
	return S.grant({"version":5,"fields":{
		"support":{"type":TYPE_DICTIONARY,"writers":["H2","H3"],"authorize":_provider,"accept":_support,"acquire":{"E3":_fits}},
		"passage":{"type":TYPE_DICTIONARY,"writers":["H2","H3"],"authorize":_provider,"accept":_passage}},
		"relations":{"structure":{"writer":"H2","fits":S.positioned}}},
		{"relations":["structure"],"read":[],"creation":{"building":S.source(S.RESOURCE+["structure"],S.PLACE),
		"fixture":S.source(S.RESOURCE+["structure"],S.PLACE+["structure"])}})
