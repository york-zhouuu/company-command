extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"H2","version":2,"upgrade":{"prior":1,"world_prior":3,"call":upgrade_drives},"after":["H1","G3"],"deploy_after":["H1"],
		"needs":["E3.control_proof","E2.operation_proof","G6.interaction_rules","E5.operation_power","G6.propagation","H1.structure","E2.structure","G6.geometry"],
		"schema":schema,
		"check":[{"source":"E2","version":1,"use":"heat","fields":["loads"],"request":_heat_request}],
		"projections":{"flight_match":{"to":["H5"],"version":1,"fields":["direct"],"select":_flight_match}},
		"import_prior":import_prior,
		"give":{"drive_proof":[["E3"],drive_proof],"operation":[["E3"],damage.operation],"verify_loads":[["H4","E5","H3"],verify_loads,1,true],"constraints":[["E3"],damage.constraints],
			"surface":[["B4"],damage.surface]},
		"before_end":_close_material,"history":_history}

var damage = preload("destruction.gd").new()
var _closing := {}

# Derive history once from the authorized frozen battle. No extra physics tick.
func _close_material() -> String:
	var record: Dictionary = damage.material_history()
	if record.has("error"): return record.error
	_closing = record
	return ""

func _history() -> Dictionary:
	return _closing.duplicate(true)

func mount(_content: Dictionary) -> String:
	parts.H2 = damage
	return damage.install(take("E2.structure"),take("H1.structure"),take("G6.geometry"),restoring,take("G6.interaction_rules"),ports["E5.operation_power"])

func phase(next: String) -> void:
	super.phase(next)
	if next=="running": damage.drive.activate()

var _segments := {}
var _point := {}

var _before_heat := false

var _legacy_format := 0
func upgrade_drives(own: Dictionary, receipt: Dictionary, signed: bool) -> Dictionary:
	var root: Dictionary = own.get("H2",{})
	if root.get("format") not in [1,2,3,4,5] or not root.get("work") is Dictionary or root.work.has("drives"): return {}
	# Preserve the original authoring format until the pressure, air and
	# thermal checks in restore. Only the next capture emits format 6.
	_legacy_format = root.format
	return retained_fragments(own,receipt,signed)

func restore_parts() -> String:
	if previous.get("H2",{}).get("format")!=(_legacy_format if _legacy_format!=0 else 6): return "unexpected_structure_work"
	_before_heat = previous.get("H2",{}).get("format",5)<5
	return super.restore_parts()

func _heat_request() -> Dictionary:
	return {"point":_evidence_cut}

func _flight_match(_record: Dictionary,_caller: String,request: Dictionary) -> Dictionary:
	if not at_evidence(request.point): return {}
	return {"direct":preload("../world/load_sources.gd").heat_intervals(_evidence_own.H2.work.heat)}

func drive_proof(point: Dictionary, query: Dictionary) -> bool:
	if not at_evidence(point): return false
	var live: Dictionary = _evidence_own.H2.work.drives
	var control: Dictionary = live.get(query.part,{}).get("control",{})
	return control.get("lease")==query.lease and control.work==query.id and control.part==query.part and control.team==query.team and control.method==query.method and control.face==query.face

func reconcile(records: Dictionary,point: Dictionary) -> String:
	var live: Dictionary = _evidence_own.H2.work.drives
	if not damage.drive.origins(live,_evidence_own.H2.work.air,point): return "invalid_joint_motion"
	if not take("E2.operation_proof",[point,{"drives":live,"motors":damage.drive.motor_loads(live)}]): return "mechanism_origin"
	for id in live:
		if not damage.drive.installations.has(id): return "unknown_mechanism"
		var next: int = damage.drive.next(live[id])
		if next>=0 and next<=point.at: return "overdue_mechanism"
		if live[id].has("control") and not take("E3.control_proof",[point,live[id].control]): return "orphan_control"
	var delivered: Dictionary = records.E2.loads
	if _before_heat and delivered.prior: return "unproven_prior_heat"
	if not at_evidence(point) or delivered.rows!=_evidence_own.H2.work.heat: return "different_material_heat"
	return ""

func end_evidence() -> void:
	_before_heat = false
	_point = {}
	_segments.clear()
	super.end_evidence()

func proof(saved: Dictionary) -> Dictionary:
	if startup_mode=="history":
		var error := _close_material()
		if error!="": return {"error":error}
	if not damage.heat_settled(_evidence_cut.at): return {"error":"unsettled_thermal_interval"}
	_segments = {"H4":{},"E5":{},"H3":{}}
	_point = take("E2.structure").cursor().duplicate()
	for part in saved.H2.work.held:
		for id in saved.H2.work.held[part]:
			var force: Dictionary = saved.H2.work.held[part][id]
			var role: String = {"person":"H4","device":"E5","component":"H3","vehicle":"H3"}.get(force.get("kind"),"")
			if role.is_empty(): continue
			if force.since>_point.at: return {"error":"future_pressure"}
			if role=="H3":
				if not force.get("point") is Vector3 or not force.get("normal") is Vector3: return {"error":"missing_contact"}
				var key := JSON.stringify([id,part])
				_segments.H3[key] = {"from":force.since,"point":force.point,"normal":-force.normal,"load":force.load}
			else:
				_segments[role].get_or_add(part,{})[id] = force.since
	return {}

func verify_loads(point: Dictionary,held: Dictionary,role: String) -> String:
	if ports.is_empty() or point!=_point or not _segments.has(role) or take("E2.structure").cursor()!=point:
		return "obsolete_structure_point"
	var expected: Dictionary = _segments[role]
	_segments.erase(role)
	return "" if held==expected else "structure_pressure_history"

func schema() -> Dictionary:
	return S.grant({"version":4,"fields":{"structure":{"type":TYPE_DICTIONARY},"parent_source":{"type":TYPE_STRING,"writers":[]}}},
		{"write":["geometry","placement","structure","support","passage"],"read":S.SPACE+["support","passage","structure","parent_source","mass"],
		"collective":true,"bounded":true,"evidence":true,"emit":S.SIGNALS,"propose":true,"spatial_writes":true,
		"deliver":["D3","D4","E3","E5","H3","H4"],
		"creation":{"fixture":S.source(S.RESOURCE+["structure","parent_source"],S.PLACE+["structure","parent_source"],true)}})

func import_prior(saved: Dictionary, versions: Dictionary, _storage) -> Dictionary:
	if saved.versions.get("H2")!=2: return saved
	if saved.owners.has("H2"): return {}
	var bundle: Dictionary = saved.buildings
	var original: Dictionary = bundle.get("origin",{})
	if original.get("origins")!={} or bundle.get("address",{})!={}: return {}
	for job in saved.agenda.jobs.values():
		if job.owner=="H2": return {}
	saved.versions.H2 = 3
	saved.owners.H2 = {"format":3,"kit":original.revision,"initial":{},"work":{"revision":bundle.revision,"at":0,
		"rates":{},"since":{},"air":{},"loads":{},"held":{},"last":[]}}
	return saved
