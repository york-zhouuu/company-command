extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E4","after":["G3"],
		"needs":["G3.claim_origin","G3.geometry","G3.sweep","E2.read","D1.decision"],
		"schema":schema,
		"give":{"claim_origin":[["D2"],claim_origin],"operation":[["D2","E3"],operation,1,true],"motion":[["E3"],motion],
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

func claim_origin(cut: Dictionary, work: Dictionary) -> Dictionary:
	if not restoring or stage!="preparing": return {}
	var measured: Dictionary = take("G3.claim_origin",[cut,work])
	if measured.is_empty() or not measured.uncovered.is_empty(): return {}
	if work.has("peer"):
		return {"clear":not measured.contacts.any(func(hit):return not hit.leaving and (hit.penetration or not hit.initial))}
	return {"capacity":_crossings(measured)}

func operation(cut: Dictionary, work: Dictionary, caller: String) -> Dictionary:
	if not running() or work.get("from",0)>work.get("to",0) or work.get("actor","")=="" or work.get("roots",[]).is_empty(): return {}
	if (caller=="D2")!=(work.has("peer") or work.get("pickup",false) or work.get("allocation",false)): return {}
	var request := work.duplicate(true)
	request.point = cut
	var purpose := "overlap" if caller=="D2" else "sweep"
	var scope := {"purpose":purpose,"actor":work.actor,"since":cut.at,"until":work.to,"radius":work.get("radius",1.0),"operation":request}
	var port = _grants.acquire(_scope.bind(purpose,caller),purpose,scope)
	if port==null: return {}
	var measurement: Dictionary = port.operation(request)
	_grants.release(purpose,port)
	if measurement.is_empty(): return {}
	var answer := {"next":-1,"point":cut.duplicate(),"from":measurement.from,"to":measurement.to,"safe":measurement.to,
		"precision":measurement.precision,"covered":measurement.uncovered.is_empty(),"intervals":[]}
	if caller=="E3" or work.has("reach"): answer.reachable = measurement.get("reachable",false)
	if work.get("allocation",false):
		if measurement.get("motion_end",-1)>cut.at: answer.next = measurement.motion_end
		if not answer.covered: return answer
		answer.capacity = _crossings(measurement)
		return answer
	if caller=="E3":
		answer.clearance = measurement.widths
		answer.openings = measurement.get("openings",[])
		answer.sources = []
		answer.ranges = measurement.get("ranges",[])
	var next: int = measurement.get("motion_end",-1)
	if next>cut.at: answer.next = next
	for gap in measurement.uncovered:
		if gap.get("retry",-1)>cut.at: answer.next = mini(answer.next,gap.retry) if answer.next>cut.at else gap.retry
		answer.safe = mini(answer.safe,maxi(measurement.from,gap.from))
	for span in measurement.contacts:
		if span.leaving or (not span.penetration and span.initial): continue
		answer.intervals.append([span.from,span.to])
		if span.to>cut.at and (span.to<work.to or work.has("peer")): answer.next = mini(answer.next,span.to) if answer.next>cut.at else span.to
		if caller=="E3": answer.sources.append(span)
		answer.safe = mini(answer.safe,maxi(measurement.from,span.from))
	if caller=="E3" and work.has("passage"):
		var conditions: Dictionary = service._motion.reconsider(cut,work.passage)
		if conditions.is_empty(): return {}
		answer.condition = conditions.status
		answer.safe = mini(answer.safe,conditions.at)
		for mark in conditions.edges:
			var at: int = mark.get("at",-1) if mark is Dictionary else (mark if mark is int else -1)
			if at>cut.at and at<=work.to: answer.next = mini(at,answer.next) if answer.next>cut.at else at
	return answer

# Capacity is charged once for each crossing person or vehicle. Its
# carried objects share its footprint. No gate identifier reaches an Agent.
func _crossings(measurement: Dictionary) -> Dictionary:
	var gates := {}
	for hit in measurement.get("openings",[]):
		var tag := JSON.stringify(["aperture",hit.id])
		var entry: Dictionary = gates.get_or_add(tag,{"capacity":hit.capacity,"size":1,"uses":[]})
		var start: int = hit.from
		var end: int = mini(measurement.to,hit.to+1)
		if start<end: entry.uses.append([hit.actor,start,end])
	return gates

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
