extends RefCounted
## These interfaces never expose issuance, publication or another owner's raw reader.
class AtPoint:
	var _source: WeakRef
	func _init(source) -> void:
		_source = weakref(source)
	func cursor() -> Dictionary:
		return _source.get_ref().cursor()
	func valid_point(cut: Dictionary) -> bool:
		return _source.get_ref().valid_point(cut)
	func row_at(id: String, cut: Dictionary) -> Dictionary:
		return _source.get_ref().row_at(id,cut)
	func location(id: String, cut: Dictionary) -> Dictionary:
		return _source.get_ref().location(id,cut)

class Observer extends AtPoint:
	func missing() -> bool:
		return _source.get_ref().missing()
	func interval(a: Dictionary,b: Dictionary) -> bool:
		return _source.get_ref().interval(a,b)
	func entry(seq: int) -> Dictionary:
		return _source.get_ref().entry(seq)

class Location extends AtPoint:
	func entry(seq: int) -> Dictionary:
		return _source.get_ref().entry(seq) if seq == 1 else {}
	func derived_from(id: String, cut: Dictionary) -> Array:
		return _source.get_ref().derived_from(id,cut)

class Structure extends AtPoint:
	var now: int:
		get: return _source.get_ref().now
	var run: String:
		get: return _source.get_ref().run
	func subject_present(id: String) -> bool:
		return _source.get_ref().subject_present(id)
	func register_physics(solver, catalog, precision: float) -> void:
		_source.get_ref().register_physics("H2",solver,catalog,precision)
	func matches(motion) -> bool:
		var solver = _source.get_ref().collective
		return motion.is_empty() if solver == null else solver.matches_motion(motion)
	func stop(reason: String) -> void:
		_source.get_ref().collective.fault = reason

class Fleet:
	var _source: WeakRef
	var now: int:
		get: return _source.get_ref().now
	func _init(source) -> void:
		_source = weakref(source)
	func cursor() -> Dictionary:
		return _source.get_ref().cursor()
	func export_origins(_names: Array) -> Dictionary:
		return _source.get_ref().export_origins(["H3"])

class Evidence extends AtPoint:
	var owner: String
	var now: int:
		get: return _source.get_ref().now
	func entry(seq: int) -> Dictionary:
		return _source.get_ref().entry(seq)
	func mail(role: String) -> Array:
		return _source.get_ref().mail(owner) if role == owner else []
	func owned_effect(role: String, actor: String, ref: Array) -> bool:
		return role == owner and _source.get_ref().owned_effect(owner,actor,ref)

class Contact:
	var _source: WeakRef
	var _owner: String
	var running: bool:
		get: return _source.get_ref().running
	func _init(world, owner: String) -> void:
		_source = weakref(world)
		_owner = owner
	func physical_source(role: String) -> bool:
		return role == _owner and _source.get_ref().physical_source(role)
	func owned_effect(role: String, subject: String, ref: Array) -> bool:
		return role == _owner and _source.get_ref().owned_effect(role,subject,ref)
	func accepts(data: Dictionary) -> bool:
		var world = _source.get_ref()
		return world.persistable(data) and world.collective != null and world.collective.accepts(data)
	func access(role: String, scope: Dictionary):
		return _source.get_ref().access(role,scope) if role == _owner else null
