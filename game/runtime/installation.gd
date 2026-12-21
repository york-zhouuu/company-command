extends RefCounted
## Composition belongs to the game build. No level or save can request more rights.
const PersonalAccess = preload("personal_access.gd")
const Perception = preload("../perception/service.gd")
const ObservationAccess = preload("observation_access.gd")
const Gaze = preload("../action/observation.gd")
const Consent = preload("../action/consent.gd")
const Reservations = preload("../action/reservations.gd")
const Occupancy = preload("../action/occupancy.gd")
const Equipment = preload("../equipment/equipment.gd")
var _gear = Equipment.new()
const Lifecycle = preload("lifecycle.gd")
const VehicleEffect = preload("../structures/vehicle_transit.gd")
const Destruction = preload("../structures/destruction.gd")
const Impact = preload("../people/limitations.gd")
const GeometryCatalog = preload("../resources/geometry_catalog.gd")
const Traversal = preload("../traversal/service.gd")
const Grants = preload("../traversal/grants.gd")
const Spatial = preload("../spatial/queries.gd")
var sites
var attendance
var catalog = GeometryCatalog.new()
var declarations := {}
var factories := {}
var _members := {}
var _world
var _queue
var _active := false
var _personal
var _observation = ObservationAccess.new()
var _subscriptions := {}
var _communication_approvers := {}
var _memory_approvers := {}
var _registration_error := ""
var _appointments = preload("../people/appointments.gd").new()
var archive_store
var _authorizers := {}
var _spatial_approvals := {}
var _spatial_fault := ""

func _init() -> void:
	install_owner("G3", _new_spatial, Spatial.authorize, ["G6"])
	install_owner("B2", _new_perception, _observation.approve, ["G3", "D2", "E3"])
	var traversal = Grants.new()
	install_owner("E4", _new_traversal.bind(traversal), traversal.approve.bind("facts"), ["G3"])
	install_spatial("E4", traversal.approve.bind("clearance"))
	install_spatial("E3", traversal.approve.bind("sweep"))
	install_spatial("D2", traversal.approve.bind("overlap"))

static func _new_perception():
	return Perception.new()

static func _new_traversal(grants):
	return Traversal.new(grants)

func freeze(content: Dictionary, restoring: bool) -> String:
	return catalog.install(Callable(), null, content, restoring)

static func _new_spatial():
	return Spatial.new()

# E1 installs only trusted approvers. A consumer receives a role-bound
# issuer, never the service, the global reader or authority to select a role.
func _register_approval(approvals: Dictionary, role: String, approve: Callable) -> void:
	if _active or not _registration_error.is_empty():
		return
	if role.is_empty() or approvals.has(role) or not approve.is_valid():
		_registration_error = "invalid_approval/" + role
		return
	approvals[role] = approve

func install_spatial(role: String, approve: Callable) -> void:
	if role != "B2" and Spatial.PURPOSES.has(role):
		_register_approval(_spatial_approvals,role,approve)
	elif not _active:
		_registration_error = "invalid_spatial_use/" + role

func _spatial_port(request: Dictionary, role: String):
	if not _active or not _spatial_approvals.has(role):
		return null
	return _members.G3.scope(role, _spatial_approvals[role], request)

func spatial_phase(phase: String) -> void:
	sites.permit.phase(phase)
	_members.G3.set_phase(phase)
	_members.E4.set_phase(phase)
	_members.B2.set_phase(phase)
	_members.B1.phase = phase
	_members.B3.phase = phase

func _settled(cut: Dictionary, serial: int) -> String:
	_spatial_fault = _members.G3.synchronize()
	if not _spatial_fault.is_empty():
		return "G3/" + _spatial_fault
	var issue: String = _observation.refresh()
	if not issue.is_empty():
		return issue
	return _members.B2.observe_boundary(cut, serial)

func memory_history() -> Dictionary:
	return _members.B3.history()

func seal_memory(battle: String) -> String:
	return _members.B3.seal(battle)

func _memory_approval(proof: Dictionary) -> Dictionary:
	var actor: String = proof.get("observer","")
	if _observation.profile(actor).is_empty():
		return {}
	return {"observer":actor,"term":proof.term}

func _current_attendance() -> Array:
	return _observation.attendance().keys()

func _conscious(actor: String) -> bool:
	return _observation.conditions(actor,_world.cursor()).get("awake",false)

func _feeling_reader(actor: String):
	return _world.access("C5",{"observer":actor})

func _person_reader(actor: String):
	return _world.access("C2",{"ids":[actor]})

func _install_memory(content: Dictionary, appointments, channels) -> String:
	var modules: Dictionary = content.get("modules",{})
	var files = preload("../people/personal_files.gd").new()
	var problem: String = files.configure(modules.get("C2",{}),_person_reader,appointments,archive_store)
	if not problem.is_empty():
		return "C2/"+problem
	var auth = preload("../action/personal_authority.gd").new(appointments)
	var physical
	var owners := ["B3"]
	if "E3.media" in _subscriptions.get("C2",[]):
		owners.append("C2")
	for owner in owners:
		var work = preload("../action/reading_work.gd").new()
		problem = work.configure(owner,_world,_queue,_members.D2.media,_members.B2.bind_reading,files,auth,_gear.endpoint(files.appointments),channels)
		if not problem.is_empty():
			return problem
		if owner == "B3":
			physical = work
		else:
			_members["E3.media"] = work
	var memory = preload("../memory/service.gd").new()
	_members.B3 = memory
	var issuers := _authorizers.duplicate()
	issuers.merge(_memory_approvers,true)
	return memory.configure(modules,issuers,{
		"point":_world.cursor,"channel":_queue.bind("B3",memory),
		"attendance":_current_attendance,"conscious":_conscious,
		"feelings":preload("../people/felt_response.gd").new(_feeling_reader),
		"files":files,"authority":auth,"reading":physical,
		"personal":_bind_personal.bind("B3"),"messages":_members.B1.input_for("B3")})

func install_memory(role: String, approve: Callable) -> void:
	_register_approval(_memory_approvers,role,approve)

func memory_input(role: String) -> Callable:
	if _active and _memory_approvers.has(role):
		return _members.B3.input_for(role)
	return Callable()

func communication_history() -> Dictionary:
	return _members.B1.history()

func _visible_structure(request: Dictionary) -> Dictionary:
	if not _running() or not _authorizers.has("B4") or not _authorizers.B4.is_valid():
		return {"status":"unavailable"}
	var grant = _authorizers.B4.call(request.duplicate(true))
	if not grant is Dictionary or grant.get("run")!=_world.run or not grant.get("ids") is Array or grant.get("until",-1)<_world.now or not grant.get("seq") is int:
		return {"status":"forbidden"}
	return _world.structural_history(grant.seq,grant.ids,grant.get("precision")=="surface",false)

func seal_equipment(battle: String, branch: String, proof: Dictionary) -> Dictionary:
	return _gear.seal(battle,branch,proof)

func seal_attendance() -> Dictionary:
	return _members.H4.seal()

func casualty_history() -> Dictionary:
	return _members.H4.history()

func site_evolution() -> Dictionary:
	return _members.H2.campaign()

func perception_history() -> Dictionary:
	return _members.B2.history()

func synchronize() -> String:
	if _running():
		_members.E4.set_phase("running")
	_spatial_fault = _members.G3.synchronize()
	return _spatial_fault

func spatial_fault() -> String:
	return _spatial_fault

func _running() -> bool:
	return _active and _world.running

func _attach(role: String, worker) -> void:
	_members[role] = worker
	worker.bind(_world.access(role), _queue.bind(role, worker))

func _port(scope: Dictionary, role: String):
	if not _active:
		return null
	if factories.has(role):
		var approval: Callable = _authorizers[role]
		if not approval.is_valid():
			return null
		var approved = approval.call(scope.duplicate(true))
		if not approved is Dictionary:
			return null
		var reader = _world.access(role, approved)
		if role == "B2":
			_personal.bind(reader, approved)
		return reader
	return _world.access(role, scope)

func deploy_equipment(content: Dictionary, address: Dictionary, store, saved: Dictionary) -> String:
	return _gear.deploy(content,address,store,saved)

func assemble(world, queue, content: Dictionary, restoring: bool) -> String:
	if not _registration_error.is_empty():
		return _registration_error
	_world = world
	_queue = queue
	_active = true
	_members.G6 = catalog
	_members.D1 = Consent.new(world.access("D1"), _running, _decision_grant, _term_for)
	queue.on_boundary(_members.D1.expire)
	_attach("E1", Lifecycle.new())
	_members.E5 = _gear
	var problem := ""
	problem = _observation.open(world, content)
	if not problem.is_empty():
		return problem
	var gaze = Gaze.new()
	gaze.bind(world.access("E3"), queue.bind("E3.attention", gaze))
	gaze.configure(_observation.profile)
	_members["E3.attention"] = gaze
	_attach("D2", Reservations.new())
	_members.D2.authority = _members.D1
	_attach("E3", Occupancy.new())
	_members.E3.permits = _members.D2
	problem = _members.E3.configure(content.get("modules", {}).get("E3", {}).get("methods", {}),_members.D1.agreement)
	if not problem.is_empty():
		return "E3/" + problem
	if not factories.has("H3"):
		var vehicle = VehicleEffect.new(_port.bind("H3"))
		vehicle.channel = queue.bind("H3", vehicle)
		_members.H3 = vehicle
	_members.H2 = Destruction.new()
	if not factories.has("C5"):
		var impact = Impact.new(_port.bind("C5"))
		impact.channel = queue.bind("C5", impact)
		_members.C5 = impact
	for role in factories:
		var participant = factories[role].call()
		if not participant is Object or not participant.has_method("install") or not participant.has_method("capture") or not participant.has_method("restore"):
			return "invalid_owner/" + role
		_members[role] = participant
		var channel = queue.bind(role,participant)
		if channel == null:
			return "duplicate_owner/" + role
		if role == "G3":
			_personal = PersonalAccess.new(world, participant)
			_personal.light_at = _observation.light_at
		var error: String = participant.install(_port.bind(role), channel, content.get("modules", {}).get(role, {}), restoring)
		if not error.is_empty():
			return role + "/" + error
	problem = _gear.install(world.access("E5"),queue,_members.G3.reachable,_members.G3.device_measure)
	if problem!="":
		return problem
	var channels = preload("../resources/communication_catalog.gd").new()
	_attach("B1", preload("../communication/service.gd").new(_appointments,channels))
	_authorizers.B3 = _memory_approval
	var issuers := _authorizers.duplicate()
	issuers.merge(_communication_approvers,true)
	problem = _members.B1.configure(content,_members.D2.media,_gear.endpoint(_appointments),_members.B2.bind_reading,issuers,restoring)
	if not problem.is_empty():
		return problem
	problem = _observation.bind_geometry(_members.G6)
	if not problem.is_empty():
		return problem
	queue.on_boundary(_members.E4.update_time)
	queue.after_settlement(_settled)
	queue.after_settlement(_members.E3.continue_joint)
	_gear.attach_samples(_members.B1.bind_instruments)
	queue.after_settlement(_gear.deliver_samples)
	queue.after_settlement(_members.B1.advance)
	problem = _install_memory(content,_appointments,channels)
	if not problem.is_empty():
		return problem
	queue.after_settlement(_members.B3.advance)
	world.bind_review(_members.G3.review)
	problem = _members.H2.install(world,sites,catalog,restoring)
	if not problem.is_empty():
		return "H2/"+problem
	_members.E3.constraint = _members.H2.constraints
	var medical = _members.E5.medical()
	var people: Array = attendance.actors.keys()
	_members["C2.attendance"] = attendance
	attendance.install(world.access("C2",{"ids":people}),queue)
	_members.H4 = preload("../health/service.gd").new()
	problem = _members.H4.install(attendance,world.access("H4",{"ids":people}),medical,queue)
	if problem!="":
		return "H4/"+problem
	_gear.bind_layers(_members.H4.layer_demands)
	var falling = preload("../action/falling.gd").new()
	_members["E3.gravity"] = falling
	var equipment_bodies: Dictionary = _gear.falling_profiles()
	falling.install(queue,world.access("E3",{"ids":people+equipment_bodies.keys()}),_members.G3.body_sweep,attendance,equipment_bodies)
	var jobs = preload("../action/equipment_work.gd").new()
	_members["E3.equipment"] = jobs
	jobs.install(world.access("E3"),queue,_members.D1.work_authority(),_members.D2.assistance(),_gear.fieldwork(),_members.E4.work_position)
	var rescue = preload("../action/rescue.gd").new()
	_members["E3.rescue"] = rescue
	rescue.install(world.access("E3"),queue,attendance.medical,_members.H4.care_part,medical.supply,
		_members.D1.rescue_authority(),_members.D2.assistance(),_members.H2.constraints,_members.G3.reachable)
	var portions = preload("../world/portions.gd").new()
	_members["E2.portions"] = portions
	var routes := {}
	for producer in ["E3","E5","H3","H5"]:
		if _members.has(producer):
			routes[producer] = ["H4","E5"]
	portions.install(world,queue,routes,{"H4":{"kind":"person","read":_members.H4.receipt},"E5":{"kind":"device","read":_gear.layer_receipt}})
	for producer in ["E3","E5","H3"]:
		var contact = preload("../action/structural_contact.gd").new(world,queue,producer)
		_members[producer+".material"] = contact
		if not factories.has(producer):
			_members[producer].material = contact.port()
	return ""

func connect_owners() -> String:
	for role in factories:
		var service = _members[role]
		if not service.has_method("connect_owners") and not _subscriptions.get(role,[]).is_empty():
			return "missing_consumer/"+role
		if service.has_method("connect_owners"):
			var resources := {}
			if role == "B2":
				resources.attendance = _observation.attendance
				resources.conditions = _observation.conditions
				resources.windows = _observation.windows
				resources.point = _world.cursor
			for provider in _subscriptions.get(role, []):
				if provider == "E3.media":
					if role != "C2" or not _members.has(provider):
						return "invalid_reading_use/" + role
					resources[provider] = _members[provider].file_access()
					continue
				if not _members.has(provider):
					return "missing_owner/" + provider
				if provider=="E3.equipment" and role in ["C1","C3"]:
					resources[provider] = _members[provider].input_for.bind(role)
					continue
				if provider=="E3.rescue" and role in ["C1","C3"]:
					resources[provider] = _members["E3.rescue"].input_for.bind(role)
					continue
				if provider in ["H4","E2.portions"] and role in ["H3","H5"]:
					resources[provider] = _members["E2.portions"].for_owner(role)
					continue
				if provider=="E5":
					if role not in ["C4","H3","H5"]:
						return "unauthorized_equipment_use/"+role
					resources.E5 = _gear.consumer(role)
					continue
				if provider=="H4" and role=="C4":
					resources.H4 = attendance.medical.options
					continue
				if provider=="H2" and role=="B4":
					resources.H2 = _visible_structure
					continue
				if provider=="H2":
					if role != "H3":
						return "invalid_material_producer"
					var endpoint = _members[role+".material"]
					resources.H2 = endpoint.port()
					continue
				if provider == "B3":
					var memory_port: Callable = _members.B3.input_for(role)
					if not memory_port.is_valid():
						return "invalid_memory_use/"+role
					resources.B3 = memory_port
					continue
				if provider == "B1":
					var issue_port: Callable = _members.B1.input_for(role)
					if not issue_port.is_valid():
						return "invalid_communication_use/" + role
					resources.B1 = issue_port
					continue
				if provider == "B2":
					if not role in ["C5", "D3"]:
						return "invalid_perception_use/" + role
					resources.B2 = _bind_personal.bind(role)
					continue
				if provider == "E3.attention":
					if not role in ["C1", "C3"]:
						return "invalid_attention_use/" + role
					resources[provider] = _bind_focus.bind(role)
					continue
				if role == "B2" and provider in ["D2", "E3", "G3"]:
					if provider == "G3":
						resources.G3 = _observation.observe.bind(_personal.observe)
					else:
						resources[provider] = _personal.feedback.bind(_members[provider].feedback)
					continue
				if provider == "D1" and role in ["C1", "C3"]:
					resources.D1 = _members.D1.bind_decisions.bind(role,_members.E3.joint_changed)
					continue
				if provider == "E4":
					if role != "C4":
						return "invalid_traversal_purpose/" + role
					resources.E4 = _bind_route.bind(role)
					continue
				if provider == "G3":
					if not _spatial_approvals.has(role):
						return "missing_spatial_authority/" + role
					resources.G3 = _spatial_port.bind(role)
					continue
				if provider == "G6" and role == "G3":
					resources.G6 = catalog.lookup()
					continue
				return "undeclared_use/" + role + "/" + provider
			var failure: String = service.connect_owners(resources)
			if not failure.is_empty():
				return failure
	var passage = _members.E4.bind_motion(_spatial_port.bind("E3"))
	_members.E3.passage = passage
	_members["E3.rescue"].bind_motion(passage)
	_members.D2.passage = _members.E4.bind_assessment(_spatial_port.bind("D2"))
	return ""

# Consumer approvers bind a deployment, not a caller-selected actor ID.
func _attending(proof: Dictionary, role: String) -> String:
	if not _active or not _authorizers.has(role) or not _authorizers[role].is_valid():
		return ""
	var approved = _authorizers[role].call(proof.duplicate(true))
	if not approved is Dictionary:
		return ""
	var actor: String = approved.get("observer", "")
	return actor if not _observation.profile(actor).is_empty() else ""

func _term_for(actor: String) -> Dictionary:
	return _appointments.active(actor,_world.now) if _active else {}

func _decision_grant(proof: Dictionary, role: String) -> Dictionary:
	if not _active or not _authorizers.has(role) or not _authorizers[role].is_valid():
		return {}
	var approval = _authorizers[role].call(proof.duplicate(true))
	if not approval is Dictionary or not approval.get("observer") is String:
		return {}
	var actor: String = approval.observer
	var current := _term_for(actor)
	if current.is_empty() or not _conscious(actor) or _observation.profile(actor).is_empty() or approval.get("term") != current.term:
		return {}
	if approval.get("run",_world.run) != _world.run or not approval.get("until",0) is int or not approval.get("known",[]) is Array:
		return {}
	var limit := mini(approval.get("until",9223372036854775807),current.get("until",9223372036854775807))
	if limit <= _world.now:
		return {}
	return {"actor":actor,"term":current.term,"until":limit,"known":approval.get("known",[]).duplicate()}

func _bind_route(proof: Dictionary, role: String):
	var grant := _decision_grant(proof,role)
	if grant.is_empty():
		return null
	return _members.E4.personal(grant.actor, _route_actor.bind(proof.duplicate(true),role,grant))

func _route_actor(proof: Dictionary, role: String, grant: Dictionary) -> String:
	var current := _decision_grant(proof,role)
	if current.get("term") != grant.term or current.get("actor") != grant.actor or _world.now >= grant.until:
		return ""
	return grant.actor

func _bind_personal(proof: Dictionary, version: int, role: String):
	var actor := _attending(proof, role)
	if actor.is_empty():
		return null
	return _members.B2.bind_use(actor, role, version, _attending.bind(proof.duplicate(true), role))

func _bind_focus(proof: Dictionary, role: String) -> Callable:
	var actor := _attending(proof, role)
	if actor.is_empty():
		return Callable()
	return _focus.bind(actor, proof.duplicate(true), role)

func _focus(id: String, intent: Dictionary, prior: int, actor: String, proof: Dictionary, role: String) -> Dictionary:
	if not _running() or _attending(proof, role) != actor:
		return {"status": "obsolete"}
	return _members["E3.attention"].direct(actor, id, intent, prior)

func install_owner(role: String, factory: Callable, authorize: Callable, consumes: Array = []) -> void:
	if _active or not _registration_error.is_empty():
		return
	if factories.has(role) or role in ["E1","E5","G6","D1","D2","E3","H2","H4","B1","B3"]:
		_registration_error = "duplicate_owner/" + role
		return
	if role.is_empty() or role.contains(".") or not factory.is_valid() or not authorize.is_valid():
		_registration_error = "invalid_owner/" + role
		return
	var uses := {}
	for provider in consumes:
		if not provider is String or provider.is_empty() or uses.has(provider):
			_registration_error = "invalid_subscription/" + role
			return
		uses[provider] = true
	_authorizers[role] = authorize
	factories[role] = factory
	_subscriptions[role] = consumes.duplicate()

# Built-in owners and future factories use the same proof check. No
# registration by map data, runtime commands or loaded state.
func install_communication(role: String, approve: Callable) -> void:
	_register_approval(_communication_approvers,role,approve)

func communication_input(role: String) -> Callable:
	if _active and _communication_approvers.has(role):
		return _members.B1.input_for(role)
	return Callable()

func capture() -> Dictionary:
	var states := {}
	for role in _members:
		states[role] = _members[role].capture()
	return states

func restore(states: Dictionary) -> bool:
	if not states.has("B2") and not states.has("E3.attention") and _queue.predates_observers():
		states = states.duplicate()
		states["E3.attention"] = {}
		states.B2 = {"legacy_boundary": true}
	elif states.get("B2", {}).has("legacy_boundary"):
		return false
	if states.size() != _members.size():
		return false
	for role in _members:
		if not states.get(role) is Dictionary or not _members[role].restore(states[role]):
			return false
	return true

func activate() -> void:
	for worker in _members.values():
		if worker.has_method("collect"):
			worker.collect()

func close() -> void:
	_active = false
	_observation.close()
	if _personal != null:
		_personal.close()
	for role in _members:
		if _members[role].has_method("close"):
			_members[role].close()
	_members.clear()
	_queue = null
	_world = null
