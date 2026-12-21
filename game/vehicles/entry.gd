extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"H3","after":["H4"],
		"needs":["E1.address","E1.opening","E2.read","E2.fleet","E2.contact","E2.impact","G6.geometry","H4.station","H4.occupied","E5.equipment","E5.medical","E5.occupied","D2.invalidate","G3.reach"],
		"schema":schema,"register":"vehicles","seal":seal,"before_end":fleet.before_end,
		"import_prior":import_prior,
		"give":{"hosts":[["E3"],fleet.component_hosts],
			"profiles":[["E3"],fleet.falling_profiles],
			"constraints":[["E3"],fleet.constraints],
			"fieldwork":[["E3"],fleet.fieldwork],
			"options":[["C4"],fleet.options],
			"requirements":[["H5"],fleet.requirements],
			"evacuation":[["D4"],evacuation]}}

var fleet = preload("service.gd").new()
var _storage

func begin(_content: Dictionary, storage) -> String:
	_storage = storage
	return ""

func deploy(plan: Dictionary) -> String:
	return fleet.deploy(plan,take("E1.address"),_storage,{"owners":previous} if restoring else {})

func mount(content: Dictionary) -> String:
	var contact = preload("../action/structural_contact.gd").new(take("E2.contact"),queue,"H3")
	parts["H3.material"] = contact
	parts.H3 = fleet
	var targets: Array = fleet.subjects(content.entities.get("E5",{}).keys())
	return fleet.install(take("E2.read",[{"ids":targets}]),queue,take("E2.impact"),{
		"catalog":take("G6.geometry"),"body":ports["H4.occupied"],"station":ports["H4.station"],
		"device":ports["E5.occupied"],"capacity":take("E5.equipment").capacity,"material":contact.port(),
		"reach":ports["G3.reach"],"supply":take("E5.medical").supply,"reservation":take("D2.invalidate"),
		"exits":take("E1.opening").exits})

func evacuation() -> Dictionary:
	var rows: Dictionary = take("E2.fleet").export_origins(["H3"]).get("H3",{})
	var result := {}
	for id in rows:
		var item: Dictionary = rows[id]
		result[id] = {"kind":item.kind,"placement":item.placement,"hull":{"recovery":item.hull.get("recovery",{}),"trapped":item.hull.get("trapped",false)}}
	return result

func seal(proof_data: Dictionary) -> Dictionary:
	return fleet.seal(take("E2.fleet"),proof_data)

func schema() -> Dictionary:
	var hull := S.RESOURCE+["hull"]
	return S.grant({"version":3,"fields":{"hull":{"type":TYPE_DICTIONARY}},"relations":{"component":{"writer":"H3","fits":S.positioned}}},
		{"relations":["component"],"read":S.SPACE+["support","passage","hull","functions","socket","mass","capacity","body_limits"],
		"write":["geometry","placement","hull","support","passage"],"bounded":true,"evidence":true,"propose":true,"contact_source":true,
		"spatial_writes":true,"receive":true,"issue":true,"emit":S.SIGNALS,"deliver":["D3","D4","E3","H4","E5"],"partition":true,
		"creation":{"vehicle":S.source(hull+["pose"],S.PLACE+["pose"],true),"component":S.source(hull,S.PLACE,true)}})

func import_prior(saved: Dictionary, versions: Dictionary, _storage) -> Dictionary:
	if saved.versions.get("H3")!=2: return saved
	var modules: Dictionary = saved.content.get("modules",{})
	if saved.owners.get("H3")!={"role":"H3"} or not saved.content.entities.get("H3",{}).is_empty(): return {}
	if not modules.get("H3",{}).get("fleet",{}).is_empty(): return {}
	for job in saved.agenda.jobs.values():
		if job.owner=="H3" or job.owner=="E3.vehicle": return {}
	var address: Dictionary = saved.buildings.get("address",{})
	saved.versions.H3 = versions.H3
	saved.owners.H3.opening = {"address":address,"models":modules.get("G6",{}).get("vehicles",{}),"prior":{},"rows":{}}
	return saved

func restore_parts() -> String:
	if previous.get("H3",{}).get("role")=="H3" and fleet.falling_profiles().is_empty():
		previous.H3 = fleet.capture()
	return super.restore_parts()
