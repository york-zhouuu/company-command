extends "../runtime/participant.gd"

func manifest() -> Dictionary:
	return {"id":"E2","after":["G6"],
		"needs":["G3.review","G3.observe","G3.cabin","H4.receipt","E5.receipt"],
		"roles":["driver"],"history":history,
		"give":{"action_proof":[["D1","D2","E3","B2"],action_proof,1,true],"read":[["E1","D1","D2","E3","E4","E5","C2","C5","G3","H4","B1"],reader,1,true],
			"point":[["B1","B2","B3","B4","C2","E3","D1","D4","D5"],point],
			"location":[["H1"],location],
			"structure":[["H2"],structure],
			"moving_load":[["G3"],moving_load],
			"senses":[["B2"],senses],
			"observation":[["B2"],observe],
			"evidence":[["B1","H4","E5"],evidence,1,true],
			"fleet":[["H3"],fleet],
			"structures":[["H1"],structures],
			"impact":[["H3"],impact],
			"portions":[["H5"],allocation,1,true],
			"contact":[["H3","H5"],contact,1,true],
			"fact":[["D3","D4"],fact],
			"surface":[["B2"],surface],
			"outward":[["B4"],outward],
			"exit":[["D4"],withdrawal]}}

const Projection = preload("projections.gd")
var _policy := {}
var rules = preload("contract.gd").new()
var _world
var _exposure
var _split = preload("portions.gd").new()
var _observer

func define(sources: Dictionary) -> String:
	var definitions := {}
	for id in sources:
		var declaration: Dictionary = sources[id].call()
		_policy[id] = declaration.rights
		definitions[id] = declaration.definition
	for id in definitions:
		var error: String = rules.declare(id,definitions[id],_policy)
		if error != "": return id + "/" + error
	return rules.freeze(_policy)

func versions() -> Dictionary:
	return rules.versions.duplicate()

func begin(_content: Dictionary, storage) -> String:
	_world = preload("world.gd").new(run,battle,rules,_policy,storage)
	return ""

func establish(plan: Dictionary, prior: Dictionary, at: int) -> String:
	return _world.recover(prior,at) if restoring else _world.establish(plan.entities)

func mount(_content: Dictionary) -> String:
	_exposure = preload("disclosure.gd").new(_world)
	parts["E2.disclosure"] = _exposure
	parts["E2.portions"] = _split
	var paths := {}
	for id in _policy:
		if _policy[id].get("partition",false):
			paths[id] = _policy[id].get("deliver",[]).filter(func(peer): return _policy.get(peer,{}).has("accepts"))
	var receivers := {}
	for name in ports:
		if name.ends_with(".receipt"):
			var id: String = name.get_slice(".",0)
			receivers[id] = {"kind":_policy[id].accepts,"read":ports[name]}
	_split.install(_world,queue,paths,receivers,ports["G3.cabin"])
	_world.bind_review(ports["G3.review"])
	_observer = preload("observation.gd").new(_world,ports["G3.observe"])
	return ""

func initialize() -> String:
	if not restoring and _world.collective != null:
		return _world.collective.initialize(point())
	return ""

func phase(next: String) -> void:
	super.phase(next)
	if _world != null: _world.running = running()

func point() -> Dictionary:
	return _world.cursor()

func checkpoint() -> Dictionary:
	return _world.checkpoint()

func proof(saved: Dictionary) -> Dictionary:
	var pending: Dictionary = saved["E2.portions"].requests
	for job in _split.pending():
		if pending.get(job.id) != job.data: return {"error":"partition_work"}
	return {"motion":preload("../runtime/edition.gd").receipt(saved["E2.disclosure"].delivery)}

func reader(scope: Dictionary, caller: String):
	return _world.access(caller,scope)

func location():
	return Projection.Location.new(_world)

func moving_load(id: String,cut: Dictionary) -> Dictionary:
	return _world.moving_load(id,cut)

func structure():
	return Projection.Structure.new(_world)

func senses():
	return Projection.Observer.new(_world)

func evidence(caller: String):
	var port = Projection.Evidence.new(_world)
	port.owner = caller
	return port

func fleet():
	return Projection.Fleet.new(_world,ports["G3.cabin"],_split)

func observe(light: Callable) -> Dictionary:
	_observer.light_at = light
	return {"reader":_observe_reader,"feedback":_observer.feedback,"observe":_observer.observe}

func _observe_reader(approved: Dictionary):
	var port = _world.access("B2",approved)
	_observer.bind(port,approved)
	return port

func structures() -> Dictionary:
	return _world.export_origins(["H1","H2"])

func impact() -> Dictionary:
	return _split.vehicle_port()

func allocation(caller: String) -> Dictionary:
	return _split.for_owner(caller)

func contact(caller: String):
	return Projection.Contact.new(_world,caller)

func fact() -> Callable:
	return _exposure.fact

func surface() -> Callable:
	return _exposure.observe

func outward() -> Callable:
	return _exposure.outward

func withdrawal() -> Dictionary:
	return {"row":_exit_row,"location":_world.location}

func _exit_row(actor: String,cut: Dictionary) -> Dictionary:
	if running() or cut != point(): return {}
	var row: Dictionary = _world.row_at(actor,cut)
	if row.is_empty(): return {}
	return {"present":row.present,"identity":row.identity,"placement":row.placement,"injuries":{"dead":row.injuries.dead}}

func history(seq: int,ids: Array) -> Dictionary:
	return _world.structural_history(seq,ids,true,true)

func close() -> void:
	if _observer != null: _observer.close()
	super.close()
	if _world != null: _world.close()

# Only the scheduler consumes this driver. No world object goes into a module list.
var collective:
	get: return _world.collective

func persistable(data) -> bool:
	return _world.persistable(data)

func cursor() -> Dictionary:
	return point()

func open_boundary(at: int) -> void:
	_world.open_boundary(at)

func finish_boundary() -> void:
	_world.finish_boundary()

func publish(groups: Array) -> Dictionary:
	return _world.publish(groups)

# A cut-local comparison. No world log, location or pulse body leaves E2.
func action_proof(cut: Dictionary, query: Dictionary, caller: String) -> bool:
	if not at_evidence(cut): return false
	return _world.action_receipt(caller,query)
