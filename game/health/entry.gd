extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"H4","after":["E5"],
		"needs":["E2.amended_shares","E2.protection","E2.protection_receipt","E2.layer","G6.propagation","C2.deployment","C2.unresolved","G6.medical","E2.read",{"name":"E2.evidence","version":2},"E5.media_protection","H3.verify_loads","H2.verify_loads"],
		"schema":schema,"history":service.history,"registrations":{"people":{"scope":_deployment.scope,"version":1,"seal":seal}},
		"import_prior":import_prior,
		"check":[{"source":"E2","version":1,"use":"exterior","fields":["loads"],"request":_exterior_request}],
		"projections":{"flight_match":{"to":["H5"],"version":1,"fields":["direct"],"select":_flight_match}},
		"give":{"consequences":[["D3"],consequences],"protection_batch":[["E5"],protection_batch,2],
			"care":[["E3"],service.care_part],
			"usable_parts":[["D2","E3"],usable_parts,1,true],
			"receipt":[["E2"],service.receipt],
			"admission":[["C2"],admission],"people":[["E3"],people],"attendance":[["D4"],attendance,2],
			"station":[["H3"],service.station],
			"occupied":[["G3"],service.occupied],
			"options":[["C4"],options]}}

var service = preload("service.gd").new()

var _deployment = preload("deployment.gd").new()
var _source: Callable

func begin(_content: Dictionary, storage) -> String:
	if campaign_use=="campaign": _source = storage.people
	return ""

func deploy(plan: Dictionary) -> String:
	return _deployment.open(plan,take("C2.deployment"),take("G6.medical"),_source,previous.get("H4",{}),restoring)

func admission() -> Dictionary:
	return {"absent":_deployment.absence(),"eligible":_deployment.actors.duplicate(),"issue":_deployment.issue,"valid":_deployment.valid}

func people() -> Dictionary:
	return {"medical":_deployment.medical,"bindings":_deployment.bindings.duplicate(),"actors":_deployment.actors.duplicate()}

func mount(_content: Dictionary) -> String:
	parts.H4 = service
	service.joint = ports["E2.protection"]
	service.layer_status = ports["E2.layer"]
	var actors: Dictionary = _deployment.actors
	return service.install(_deployment.book(ports["C2.unresolved"]),take("E2.read",[{"ids":actors.keys()}]),ports["E2.protection_receipt"],ports["E5.media_protection"],queue)

func protection_batch(operation: String, cut: Dictionary, batch: Dictionary) -> Dictionary:
	if not running(): return {"error":"obsolete_protection"}
	return service.protection_batch(operation,cut,batch)

func options() -> Callable:
	return _deployment.medical.options

func attendance(cut: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary(): return {"error":"unsettled_bodies"}
	return service.attendance(cut)

func seal(conclusion: Dictionary) -> Dictionary:
	if stage!="settling" or conclusion.battle!=battle or conclusion.branch!=branch: return {"error":"foreign_conclusion"}
	return service.seal(conclusion)

var _sources := {}
var _prior_direct := false

func usable_parts(actor: String,function: String,cut: Dictionary,permitted: Array,required: bool,caller: String) -> Dictionary:
	service.recovering_parts = caller=="D2" and restoring and stage not in ["running","paused","closed"] and cut.get("run")==run
	var answer: Dictionary = service.usable_parts(actor,function,cut,permitted,required)
	service.recovering_parts = false
	return answer

func restore_parts() -> String:
	_prior_direct = previous.get("H4",{}).get("version")==3
	return super.restore_parts()

func _exterior_request() -> Dictionary:
	return {"point":_evidence_cut}

func _flight_match(_record: Dictionary,_caller: String,request: Dictionary) -> Dictionary:
	if not at_evidence(request.point): return {}
	return {"direct":preload("../world/load_sources.gd").intervals(_sources.H5)}

func end_evidence() -> void:
	_prior_direct = false
	_sources = {}
	super.end_evidence()

func proof(saved: Dictionary) -> Dictionary:
	if not service.settled(): return {"error":"unsettled_bodies"}
	var active := {}
	if not preload("checkpoint.gd").same_boundary(saved.H4,ports["E2.evidence"],active,service.expected):
		return {"error":"inconsistent_history"}
	_sources = preload("../world/load_sources.gd").split(active,_evidence_cut)
	return _sources if _sources.has("error") else {}

func reconcile(records: Dictionary,point: Dictionary) -> String:
	var error: String = take("H2.verify_loads",[point,_sources.H2])
	if error!="": return error
	error = take("H3.verify_loads",[point,_sources.H3])
	if error!="": return error
	var exterior: Dictionary = records.E2.loads
	if _prior_direct and exterior.prior: return "unproven_prior_exposure"
	if not service.direct_match(exterior,_sources.H5): return "different_exterior_loads"
	return ""

func schema() -> Dictionary:
	return S.grant(preload("body.gd").declaration(),{"read":S.LOCAL+["pose","injuries","body_limits"],"write":["injuries","body_limits"],
		"bounded":true,"evidence":true,"propose":true,"emit":S.SIGNALS,"receive":true,"issue":true,"accepts":"person",
		"deliver":["C2","D3","D4","D1","H4","E5"]})

func import_prior(saved: Dictionary, _versions: Dictionary, storage) -> Dictionary:
	return preload("checkpoint.gd").empty_upgrade(saved,storage) if saved.versions.get("H4")==2 else saved

func consequences(cut: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary() or service.attendance(cut).has("error"): return {"error":"unsettled_bodies"}
	var changes: Dictionary = take("E2.amended_shares",[cut])
	if changes.has("error"): return changes
	return {"rows":service.consequences(changes.rows)}
