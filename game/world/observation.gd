extends RefCounted
## E2 keeps the approved observation scope separate from the B2 request.
## An observer never receives the world, G3 service, or an action owner.
const Reader = preload("../world/reader.gd")
const Data = preload("../world/contract.gd")
var _world
var _geometry: Callable
var light_at: Callable
var _grants := {}

func _init(world, geometry) -> void:
	_world = world
	_geometry = geometry

func bind(reader, approved: Dictionary) -> void:
	if reader == null:
		return
	for id in _grants.keys():
		if _grants[id].port.get_ref() == null:
			_grants.erase(id)
	_grants[reader.get_instance_id()] = {"port": weakref(reader), "scope": approved.duplicate(true)}

func _scope(reader) -> Dictionary:
	if _world == null or not reader is Reader or not _world.issued(reader):
		return {}
	var record: Dictionary = _grants.get(reader.get_instance_id(), {})
	if record.is_empty() or record.port.get_ref() != reader:
		return {}
	var scope: Dictionary = record.scope
	return scope if reader.permits(_world, scope.observer, _world.cursor()) else {}

func _active(port: WeakRef) -> bool:
	return _world != null and _world.accepting_receipts() and not _scope(port.get_ref()).is_empty()

func feedback(reader, outbox):
	var scope := _scope(reader)
	if scope.is_empty() or not "body" in scope.senses:
		return null
	return outbox.personal(scope.observer, scope.get("since", 0), _world.run, _active.bind(weakref(reader)))

func observe(reader, request: Dictionary) -> Dictionary:
	if _scope(reader).is_empty():
		return {"status": "obsolete"}
	if not Data.plain(request):
		return {"status": "invalid_request"}
	var port: WeakRef = weakref(reader)
	var approval := _approve(request, port)
	if approval.has("status"):
		return approval
	var endpoint = _geometry.call(_approve.bind(port), request)
	if endpoint == null:
		return {"status": "forbidden"}
	return {"status": "ok", "port": endpoint}

# Called again by G3 on every continuation. Never trust the request with
# a coordinate, observer identity, direction, time limit or source table.
func _approve(request: Dictionary, port: WeakRef) -> Dictionary:
	var reader = port.get_ref()
	var scope := _scope(reader)
	if scope.is_empty():
		return {"status": "obsolete"}
	var sense = request.get("sense")
	if not sense in scope.senses or sense == "body" or scope.range <= 0:
		return {"status": "forbidden"}
	var grant := {"purpose": "observe", "actor": scope.observer, "senses": [sense],
		"radius": scope.range, "since": scope.get("since", 0), "until": scope.get("until", 9223372036854775807)}
	var view: Dictionary = scope.get("observation", {}).get(sense, {})
	for key in ["direction", "half_angle", "offset"]:
		if view.has(key):
			grant[key] = view[key]
	if request.has("ref"):
		if request.size() != 3 or not request.ref is Array or not request.get("basis") is Dictionary:
			return {"status": "invalid_request"}
		var result: Dictionary = _world.stimulus_source(reader, scope.observer, request.ref, request.basis)
		if result.status != "ok":
			return {"status": result.status}
		if result.source.sense != sense:
			return {"status": "forbidden"}
		if sense == "light" and light_at.is_valid():
			var sight: Dictionary = light_at.call(scope.observer, request.basis)
			if sight.is_empty():
				return {"status": "missing_basis"}
			grant.merge(sight, true)
		grant.sources = {"signal": result.source}
		grant.source_only = true
	elif request.size() != 1 or not sense in scope.get("discovery", []):
		return {"status": "forbidden"}
	return grant

func close() -> void:
	_grants.clear()
	_geometry = Callable()
	_world = null
