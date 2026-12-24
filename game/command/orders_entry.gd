extends "../runtime/participant.gd"
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"D5","version":2,"upgrade":{"prior":1,"call":upgrade,"purpose":true},"empty_from":{"D5":"B4"},"opening_guard":true,"after":["D1","B1"],
		"proof_for":["B1.message"],"authorize":progress_authority,
		"needs":["B1.progress_proof","B1.progressScope",{"name":"B1.message","version":2},{"name":"D1.command","version":2},"C2.term_change","C2.membership","B1.transmission","B1.resend","G6.visibility","B1.send","E2.point","D1.decision","B4.changed","B4.available",{"name":"C2.directory","version":2},"C2.held_for_duty"],
		"give":{"responsibility":[["D3"],orders.responsibility],"result":[["C1","C3","A1"],result,1,true],"progressValid":[["B1"],orders.progress_valid],"promise":[["C1","C3"],promise,1,true],"action_proof":[["D1"],action_proof,2,true],"action_scope":[["D1"],orders.action_scope,2],"emit":[["B1"],orders.emit],"constraints":[["D1"],orders.constraints],"handover":[["C2"],orders.handover],
			"qualification":[["D3"],orders.qualifications],
			"reply":[["B1"],orders.reply],
			"board":[["B4"],orders.board],
			"restrictions":[["B4"],orders.restrictions],
			"progress":[["D4"],progress_port,2],
			"assessment_proof":[["D3"],assessment_proof,2],
			"publish":[["A1","C1"],publish_order,2,true],"assignMember":[["C1"],assign_member],
			"process":[["C1","C3"],process_order,1,true],"mine":[["C1","C3","C4"],mine,1,true],"sent":[["C1"],sent],
			"sign":[["C1","C3"],sign,1,true],"phase":[["C1","C3"],duty_phase,1,true],
			"release":[["C1","C3"],release,1,true]}}

var _initial := {}
var _initial_allocations := {}
var orders = preload("orders.gd").new()

func mount(_content: Dictionary) -> String:
	parts.D5 = orders
	for mission in take("G6.visibility").missions:
		_initial[mission.id] = {"version":mission.get("version",1),"since":mission.get("since",0),"until":mission.until,"post":mission.post,"condition":mission.get("condition",{})}
		if mission.has("allocation"): _initial_allocations[mission.id] = mission.allocation.duplicate(true)
	orders.clock = queue.bind("D5",orders)
	orders.terms = ports["C2.term_change"]
	orders.membership = ports["C2.membership"]
	orders.resend = ports["B1.resend"]
	orders.send_status = ports["B1.transmission"]
	orders.successor = queue.request_round
	orders.subscriptions = ports["B1.progressScope"]
	orders.message_port = ports["B1.message"]
	queue.after_settlement(orders.refresh_scope,"apply","C2.terms")
	var error: String = orders.install(take("D1.command"),take("G6.visibility"),take("B1.send"),ports["E2.point"],take("C2.directory"))
	if error == "": orders.bind_wake(ports["B4.changed"])
	return error

func assessment_proof(point: Dictionary) -> Dictionary:
	if not at_evidence(point): return {}
	var original: Dictionary = _evidence_own.D5
	var scope := {}
	for id in original.duties:
		var duty: Dictionary = original.duties[id]
		if duty.condition.is_empty(): continue
		if _initial.has(id):
			for field in ["version","until","post","condition"]:
				if duty[field]!=_initial[id][field]: return {}
		scope[id] = duty.duplicate(true)
	return {"duties":scope,"results":original.results.duplicate(true)}

func progress_port() -> Dictionary:
	return {"update":orders.update,"conclusions":orders.conclusions}

func _person(proof: Dictionary, caller: String) -> Dictionary:
	if not running() or not approvals.has(caller): return {}
	var signed: Dictionary = approvals[caller].call(proof.duplicate(true))
	if signed.get("run")!=run or signed.get("until",0)<=take("E2.point").at: return {}
	var person := {"actor":signed.observer,"term":signed.term,"until":signed.until,"known":signed.get("known",[])}
	return person if orders.law.confirm.call(person) else {}

func publish_order(proof_data: Dictionary, message: Dictionary, caller: String) -> Dictionary:
	var identity := _person(proof_data,caller)
	if identity.is_empty(): return {"status":"unavailable"}
	var at: int = take("E2.point").at
	var issuer := {}
	if caller=="A1":
		if not queue.public_boundary() or not take("B4.available"): return {"status":"unavailable"}
		issuer = take("C2.directory").seat.call(at)
	else: issuer = orders.law.issuer.call(identity,message.get("post",""),at)
	if issuer.is_empty() or issuer.actor!=identity.actor or issuer.term!=identity.term: return {"status":"refresh"}
	if message.get("target",{}).get("kind")=="person" and message.get("kind") in ["order","amend","cancel"]: return {"status":"unavailable"}
	if issuer.is_empty(): return {"status":"unavailable"}
	issuer.known = identity.known
	issuer.credential_until = identity.until
	return orders.enqueue(issuer,"publish",message)

func result(proof: Dictionary, ticket: String, caller: String) -> Dictionary:
	return orders.result(_person(proof,caller),ticket)

func assign_member(proof: Dictionary, message: Dictionary) -> Dictionary:
	var identity := _person(proof,"C1")
	if identity.is_empty() or message.get("target",{}).get("kind")!="person" or not message.has("parent"): return {"status":"unavailable"}
	var issuer: Dictionary = orders.law.issuer.call(identity,message.get("post",""),take("E2.point").at)
	if issuer.is_empty(): return {"status":"unavailable"}
	issuer.known = identity.known
	issuer.credential_until = identity.until
	return orders.enqueue(issuer,"publish",message)

func process_order(proof: Dictionary, handling: String, caller: String) -> Dictionary:
	return orders.enqueue(_person(proof,caller),"process",{"handling":handling})

func sent(proof: Dictionary, post: String) -> Array:
	var scope: Dictionary = orders.law.issuer.call(_person(proof,"C1"),post,take("E2.point").at)
	return orders.sent(scope)

func mine(proof: Dictionary, caller: String) -> Array:
	return orders.mine(_person(proof,caller))

func sign(proof: Dictionary, id: String, version: int, segment: String, caller: String) -> Dictionary:
	return orders.enqueue(_person(proof,caller),"sign",{"id":id,"version":version,"segment":segment})

func duty_phase(proof: Dictionary, id: String, version: int, segment: String, hidden: bool, request_id: String, caller: String) -> Dictionary:
	if request_id=="": return {"status":"unavailable"}
	return orders.enqueue(_person(proof,caller),"covert" if hidden else "open",{"request":request_id,"id":id,"version":version,"segment":segment})

func release(proof: Dictionary, id: String, version: int, segment: String, caller: String) -> Dictionary:
	return orders.enqueue(_person(proof,caller),"release",{"id":id,"version":version,"segment":segment})

func progress_authority(proof_data: Dictionary) -> Dictionary:
	if not running() or not orders.progress_valid(proof_data,take("E2.point").at): return {}
	return {"observer":proof_data.actor,"term":proof_data.term,"run":run,"until":proof_data.until,"uses":["sample"]}

func promise(proof_data: Dictionary, request: Dictionary, caller: String) -> Dictionary:
	return orders.enqueue(_person(proof_data,caller),"promise",request)

func upgrade(fragments: Dictionary, proof_data: Dictionary, _authenticated: bool, history: bool) -> Dictionary:
	var old: Dictionary = fragments.get("D5",{})
	if old.is_empty(): return {"fragments":fragments,"proof":proof_data}
	# Legacy deliveries have no human processing receipt. Never turn one
	# into a valid responsibility by creating a synthetic acknowledgement.
	if not old.get("orders",{}).is_empty() and not history: return {}
	old.merge({"initial":{},"inbox":{},"dispatch_results":{},"progress":{},"cursor":0,"withdrawals":{},"agreements":{},"decisions":{},"segments":{},"files":{},"legacy":true})
	for id in old.duties:
		var duty: Dictionary = old.duties[id]
		duty.merge({"segment":JSON.stringify(["legacy",id]),"initial":true,"channel":"","goal":"","constraints":[],"methods":[],"targets":[]})
	for event in old.events:
		var base: Dictionary = old.duties[event.order]
		event.duty.merge({"segment":base.segment,"initial":true,"channel":"","goal":"","constraints":[],"methods":[],"targets":[]})
	return {"fragments":fragments,"proof":proof_data}

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	for item in _evidence_own.D5.progress.values():
		if item.submitted and not item.scope.revoked and not take("B1.progress_proof",[point,item.sample]): return "missing_progress_basis"
	return orders.reconcile(point,startup_mode=="history")

func proof(saved: Dictionary) -> Dictionary:
	return {"orders":Edition.receipt(saved.D5.edition)}

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if caller!="D1" or not at_evidence(point) or request.at>point.at: return false
	var snapshot: Dictionary = _evidence_own.D5
	var events: Array = snapshot.events
	if request.has("legacy_resources"):
		return _old_work_without_allocation(request.legacy_resources,request.at,events)
	if request.has("resource_claims"):
		return _complete_resource_scope(request,point,snapshot)
	if request.has("promise"): return orders.original_promise(request)
	var original: Dictionary = snapshot.initial.get(request.duty,{}).duplicate()
	var reference: Dictionary = request.get("reference",{})
	if not reference.is_empty():
		if not _valid_reference(events,reference,request.at,point):
			return false
		var effective := _responsibility_at(request.duty,original,events,reference.sequence)
		if request.has("allocation"):
			return _matches_allocation(effective,request.allocation,snapshot)
		return _matches_responsibility(effective,request,snapshot)

	# A pre-cutover signature has a time only. It is usable when the legal
	# answer is the same at all possible positions within that time.
	for event in events:
		if event.order==request.duty and event.at<request.at:
			original = event.duty
	var allowed := _matches_responsibility(original,request,snapshot)
	var possible := allowed
	var ambiguous := false
	for event in events:
		if event.order==request.duty and event.at==request.at:
			var applicable := _matches_responsibility(event.duty,request,snapshot)
			possible = possible or applicable
			ambiguous = ambiguous or applicable!=allowed
	if ambiguous:
		return startup_mode=="history" and possible
	return allowed

func _complete_resource_scope(request: Dictionary, point: Dictionary, snapshot: Dictionary) -> bool:
	var original: Dictionary = request.reference
	if not _valid_reference(snapshot.events,original,request.at,point):
		return false
	var ids := _initial_allocations.duplicate()
	ids.merge(snapshot.orders)
	var expected := {}
	for id in ids:
		var base: Dictionary = snapshot.initial.get(id,{}).duplicate()
		var row := _responsibility_at(id,base,snapshot.events,original.sequence)
		var allocation: Dictionary = row.get("allocation",{})
		if allocation.is_empty() or row.get("waiting",false) or not row.active or row.since>request.at or request.at>=row.until or request.at>=allocation.until:
			continue
		var holder: Dictionary = take("C2.held_for_duty",[row.post,original,request.appointment,point])
		if holder.has("error"):
			return false
		if holder.is_empty() or not row.receiver.is_empty() and row.receiver!=holder:
			continue
		if allocation.get("actor",holder.actor)!=holder.actor:
			continue
		for actor in request.resource_claims:
			if allocation.resource not in request.resource_claims[actor]:
				continue
			if allocation.get("actor",actor)!=actor or allocation.get("work",request.work)!=request.work or allocation.use!=request.use:
				return false
			expected[[actor,allocation.resource,id]] = true
	return expected==request.evidence

func _old_work_without_allocation(resources: Array, at: int, events: Array) -> bool:
	# No original resource receipt survives in this version. Look at the
	# preceding state and every applicable state within the old time.
	var earlier := {}
	for id in _initial_allocations:
		var duty: Dictionary = _initial[id].duplicate()
		duty.active = true
		duty.allocation = _initial_allocations[id]
		earlier[id] = duty
	for event in events:
		if event.at<at:
			earlier[event.order] = event.duty
		elif event.at==at and _allocated_through(event.duty,resources,at):
			return false
	for duty in earlier.values():
		if _allocated_through(duty,resources,at):
			return false
	return true

static func _allocated_through(duty: Dictionary, resources: Array, at: int) -> bool:
	if not duty.get("active",false) or at<duty.since or at>=duty.until:
		return false
	var item: Dictionary = duty.get("allocation",{})
	return at<item.get("until",0) and item.get("resource") in resources

func _valid_reference(events: Array, reference: Dictionary, at: int, point: Dictionary) -> bool:
	if reference.get("at")!=at or not reference.get("sequence") is int or not reference.get("seq") is int:
		return false
	if reference.sequence<0 or reference.sequence>events.size() or reference.seq<1 or reference.seq>point.seq:
		return false
	for index in reference.sequence:
		var event: Dictionary = events[index]
		if event.at>at or event.get("seq",reference.seq)>reference.seq:
			return false
	for index in range(reference.sequence,events.size()):
		var event: Dictionary = events[index]
		var later_seq: int = event.get("seq",reference.seq)
		if event.at<at or (event.at==at and later_seq<reference.seq):
			return false
	return true

static func _responsibility_at(id: String, initial: Dictionary, events: Array, frontier: int) -> Dictionary:
	for index in range(frontier-1,-1,-1):
		if events[index].order==id:
			return events[index].duty
	return initial

func _matches_allocation(duty: Dictionary, allocation: Dictionary, snapshot: Dictionary) -> bool:
	var origin := {"duty":allocation.duty,"version":allocation.version,"at":allocation.reference.at,
		"actor":allocation.holder,"term":allocation.term,"posts":[allocation.post]}
	if not _matches_responsibility(duty,origin,snapshot):
		return false
	var item: Dictionary = duty.get("allocation",{})
	if item.get("resource")!=allocation.resource or item.get("use")!=allocation.use or item.get("until")!=allocation.until:
		return false
	if item.has("actor"): return item.actor==allocation.actor and allocation.actor==allocation.holder
	return item.get("work")==allocation.work

func _matches_responsibility(duty: Dictionary, request: Dictionary, snapshot: Dictionary) -> bool:
	if duty.is_empty() or duty.get("version")!=request.version or not duty.get("active",false):
		return false
	if duty.since>request.at or request.at>=duty.until or duty.get("waiting",false) or (not duty.get("member",false) and duty.post not in request.posts):
		return false
	if not duty.receiver.is_empty() and duty.receiver!={"actor":request.actor,"term":request.term}:
		return false
	var history: Array = snapshot.orders.get(request.duty,[])
	if history.is_empty():
		return _initial.has(request.duty)
	if request.version<1 or request.version>history.size():
		return false
	var order: Dictionary = history[request.version-1]
	return order.attempt!="" and order.message.order==request.duty and order.message.version==request.version
