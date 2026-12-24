extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E4","after":["G3"],
		"needs":["G3.geometry","G3.sweep","E2.read","D1.decision"],
		"schema":schema,
		"give":{"motion":[["E3"],motion],
			"assessment":[["D2"],assessment],
			"position":[["E3"],service.work_position],
			"vehicle":[["E3"],vehicle],
			"chosen_route":[["D1"],chosen_route],"personal":[["C4"],personal,1,true]}}

var _grants = preload("grants.gd").new()
var service = preload("service.gd").new(_grants)
var _book = preload("../runtime/credentials.gd").new()

func mount(content: Dictionary) -> String:
	parts.E4 = service
	queue.on_boundary(service.update_time)
	return service.install(_read,queue.bind("E4",service),content.get("modules",{}).get("E4",{}),restoring)

func _read(request: Dictionary):
	var grant = _grants.approve(request,"facts")
	return take("E2.read",[grant]) if grant is Dictionary else null

func _scope(request: Dictionary, purpose: String, caller: String):
	return take("G3.geometry",[caller,_grants.approve.bind(purpose),request])

func ready() -> String:
	return service.connect_owners({"G3":_scope.bind("clearance","E4")})

func motion():
	return service.bind_motion(_scope.bind("sweep","E3"))

func assessment():
	return service.bind_assessment(_scope.bind("overlap","D2"))

func vehicle() -> Callable:
	return service.vehicle_motion.bind(ports["G3.sweep"])

func chosen_route(ref: Dictionary, packet: Dictionary, at: int, original: Dictionary) -> Dictionary:
	if original.is_empty():
		if not running(): return {}
	elif not at_evidence(original): return {}
	return service.chosen_route(ref,packet,at)

func personal(proof: Dictionary, caller: String):
	var current: Callable = ports["D1.decision"].bind(proof.duplicate(true),caller)
	var grant: Dictionary = current.call()
	var permit = _book.issue("E4",caller,1,grant,["personal"],current)
	if permit == null: return null
	return service.personal(grant.actor,func(): return grant.actor if permit.current() else "")

func phase(next: String) -> void:
	super.phase(next)
	if parts.has("E4") and next!="closed": service.set_phase(next)

func close() -> void:
	_book.close()
	super.close()

func schema() -> Dictionary:
	return S.grant({"version":3},{"read":S.SPACE+S.LIMITS+["capacity","mobility","mass","support","passage","functions","stock","hull"],"bounded":true})
