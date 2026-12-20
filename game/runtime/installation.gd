extends RefCounted
## Composition belongs to the game build. No level or save can request more rights.
const PersonalAccess = preload("personal_access.gd")
const Consent = preload("../action/consent.gd")
const Reservations = preload("../action/reservations.gd")
const Occupancy = preload("../action/occupancy.gd")
const Equipment = preload("../equipment/equipment.gd")
const Transmission = preload("../communication/transmission.gd")
const Lifecycle = preload("lifecycle.gd")
const StructuralEffect = preload("../structures/transit.gd")
const Impact = preload("../people/limitations.gd")
const GeometryCatalog = preload("../resources/geometry_catalog.gd")
const Traversal = preload("../traversal/service.gd")
const Grants = preload("../traversal/grants.gd")
const Spatial = preload("../spatial/queries.gd")
var declarations := {}
var factories := {}
var _members := {}
var _world
var _queue
var _active := false
var _personal
var _inputs := {}
var _subscriptions := {}
var _authorizers := {}
var _spatial_approvals := {}
var _spatial_fault := ""

func _init() -> void:
	install_owner("G6", _new_catalog, Callable())
	install_owner("G3", _new_spatial, Spatial.authorize, ["G6"])
	var traversal = Grants.new()
	install_owner("E4", _new_traversal.bind(traversal), traversal.approve.bind("facts"), ["G3"])
	install_spatial("E4", traversal.approve.bind("clearance"))
	install_spatial("E3", traversal.approve.bind("sweep"))
	install_spatial("D2", traversal.approve.bind("overlap"))

static func _new_traversal(grants):
	return Traversal.new(grants)

static func _new_catalog():
	return GeometryCatalog.new()

static func _new_spatial():
	return Spatial.new()

# E1 installs only trusted approvers. A consumer receives a role-bound
# issuer, never the service, the global reader or authority to select a role.
func install_spatial(role: String, approve: Callable) -> void:
	if not _active and role != "B2" and Spatial.PURPOSES.has(role):
		_spatial_approvals[role] = approve

func _spatial_port(request: Dictionary, role: String):
	if not _active or not _spatial_approvals.has(role):
		return null
	return _members.G3.scope(role, _spatial_approvals[role], request)

func spatial_phase(phase: String) -> void:
	_members.G3.set_phase(phase)
	_members.E4.set_phase(phase)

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

func assemble(world, queue, content: Dictionary, restoring: bool) -> String:
	_world = world
	_queue = queue
	_active = true
	_members.D1 = Consent.new(world.access("D1"), _running)
	_attach("E1", Lifecycle.new())
	_attach("E5", Equipment.new())
	var problem: String = _members.E5.configure(content.get("equipment", {}), content.entities.get("E5", {}))
	if not problem.is_empty():
		return problem
	_attach("D2", Reservations.new())
	_members.D2.authority = _members.D1
	_attach("E3", Occupancy.new())
	_members.E3.permits = _members.D2
	problem = _members.E3.configure(content.get("modules", {}).get("E3", {}).get("methods", {}))
	if not problem.is_empty():
		return "E3/" + problem
	_attach("B1", Transmission.new())
	_members.B1.equipment = _members.E5
	for role in ["H2", "H3"]:
		if not factories.has(role):
			var effect = StructuralEffect.new(role, _port.bind(role))
			effect.channel = queue.bind(role, effect)
			_members[role] = effect
	for role in ["H4", "C5"]:
		if not factories.has(role):
			var impact = Impact.new(role, _port.bind(role))
			impact.channel = queue.bind(role, impact)
			_members[role] = impact
	for role in factories:
		if _members.has(role):
			return "duplicate_owner/" + role
		var participant = factories[role].call()
		_members[role] = participant
		if role == "G3":
			_personal = PersonalAccess.new(world, participant)
		var error: String = participant.install(_port.bind(role), queue.bind(role, participant), content.get("modules", {}).get(role, {}), restoring)
		if not error.is_empty():
			return role + "/" + error
	queue.on_boundary(_members.E4.update_time)
	world.bind_review(_members.G3.review)
	for actor in content.entities.get("C2", {}):
		_inputs[actor] = _members.D1.bind_actor(actor)
	return ""

func connect_owners() -> String:
	for role in factories:
		var service = _members[role]
		if service.has_method("connect_owners"):
			var resources := {}
			for provider in _subscriptions.get(role, []):
				if not _members.has(provider):
					return "missing_owner/" + provider
				if role == "B2" and provider in ["D2", "E3", "G3"]:
					if provider == "G3":
						resources.G3 = _personal.observe
					else:
						resources[provider] = _personal.feedback.bind(_members[provider].feedback)
					continue
				if provider == "D1" and role in ["C1", "C3"]:
					resources.D1 = _members.D1.bind_delegation
					continue
				if provider == "E4":
					if role != "C4":
						return "invalid_traversal_purpose/" + role
					resources.E4 = _members.E4.personal
					continue
				if provider == "G3":
					if not _spatial_approvals.has(role):
						return "missing_spatial_authority/" + role
					resources.G3 = _spatial_port.bind(role)
					continue
				resources[provider] = _members[provider]
			var failure: String = service.connect_owners(resources)
			if not failure.is_empty():
				return failure
	for role in ["D2", "E3"]:
		if _members[role].has_method("bind_spatial"):
			_members[role].bind_spatial(_spatial_port.bind(role))
	_members.E3.passage = _members.E4.bind_motion(_spatial_port.bind("E3"))
	_members.D2.passage = _members.E4.bind_assessment(_spatial_port.bind("D2"))
	return ""

func install_owner(role: String, factory: Callable, authorize: Callable, consumes: Array = []) -> void:
	if factories.has(role) or _active:
		return
	_authorizers[role] = authorize
	factories[role] = factory
	_subscriptions[role] = consumes.duplicate()

func consent_input(actor: String) -> Callable:
	return _inputs.get(actor, Callable())

func capture() -> Dictionary:
	var states := {}
	for role in _members:
		states[role] = _members[role].capture()
	return states

func restore(states: Dictionary) -> bool:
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
	_inputs.clear()
	if _personal != null:
		_personal.close()
	for role in _members:
		if _members[role].has_method("close"):
			_members[role].close()
	_members.clear()
	_queue = null
	_world = null
