extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"H2","after":["H1","G3"],
		"needs":["H1.structure","E2.structure","G6.geometry"],
		"schema":schema,
		"import_prior":import_prior,
		"give":{"constraints":[["E3"],damage.constraints],
			"surface":[["B4"],damage.surface],
			"evolution":[["H1"],damage.campaign]}}

var damage = preload("destruction.gd").new()

func mount(_content: Dictionary) -> String:
	parts.H2 = damage
	return damage.install(take("E2.structure"),take("H1.structure"),take("G6.geometry"),restoring)

func proof(saved: Dictionary) -> Dictionary:
	return {"holds":saved.H2.work.held}

func schema() -> Dictionary:
	return S.grant({"version":3,"fields":{"structure":{"type":TYPE_DICTIONARY},"parent_source":{"type":TYPE_STRING,"writers":[]}}},
		{"write":["geometry","placement","structure","support","passage"],"read":S.SPACE+["support","passage","structure","parent_source","mass"],
		"collective":true,"bounded":true,"evidence":true,"emit":S.SIGNALS,"propose":true,"spatial_writes":true,
		"deliver":["D3","D4","E3","E5","H3","H4"],
		"creation":{"fixture":S.source(S.RESOURCE+["structure","parent_source"],S.PLACE+["structure","parent_source"],true)}})

func import_prior(saved: Dictionary, versions: Dictionary, _storage) -> Dictionary:
	if saved.versions.get("H2")!=2: return saved
	var bundle: Dictionary = saved.buildings
	var original: Dictionary = bundle.get("origin",{})
	if original.get("origins")!={} or bundle.get("address",{})!={}: return {}
	for job in saved.agenda.jobs.values():
		if job.owner=="H2": return {}
	saved.versions.H2 = versions.H2
	saved.owners.H2 = {"format":3,"kit":original.revision,"initial":{},"work":{"revision":bundle.revision,"at":0,
		"rates":{},"since":{},"air":{},"loads":{},"held":{},"last":[]}}
	saved.owners["H3.material"] = preload("../action/structural_contact.gd").record("H3")
	return saved
