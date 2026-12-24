extends "../runtime/participant.gd"
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"D5","empty_from":{"D5":"B4"},"opening_guard":true,"after":["D1","B1"],
		"needs":["D1.command","G6.visibility","B1.send","E2.point","D1.decision","B4.changed","B4.available","C2.directory"],
		"give":{"action_proof":[["D1"],action_proof,1,true],"action_scope":[["D1"],orders.action_scope],"receive":[["B1"],orders.receive],
			"reply":[["B1"],orders.reply],
			"board":[["B4"],orders.board],
			"restrictions":[["B4"],orders.restrictions],
			"progress":[["D4"],progress_port],
			"assessment_proof":[["D3"],assessment_proof],
			"publish":[["A1"],publish_order],
			"duty":[["C1","C3"],duty,1,true]}}

var _initial := {}
var orders = preload("orders.gd").new()

func mount(_content: Dictionary) -> String:
	parts.D5 = orders
	for mission in take("G6.visibility").missions:
		_initial[mission.id] = {"version":mission.get("version",1),"since":mission.get("since",0),"until":mission.until,"post":mission.post,"condition":mission.get("condition",{})}
	orders.clock = queue.bind("D5",orders)
	queue.after_settlement(orders.refresh_scope)
	var error: String = orders.install(take("D1.command"),take("G6.visibility"),take("B1.send"),ports["E2.point"],take("C2.directory"))
	if error == "": orders.bind_wake(ports["B4.changed"])
	return error

func assessment_proof(point: Dictionary) -> Dictionary:
	if not at_evidence(point): return {}
	var original: Dictionary = _evidence_own.D5
	var scope := {}
	for id in _initial:
		if _initial[id].condition.is_empty(): continue
		var duty: Dictionary = original.duties.get(id,{})
		for field in _initial[id]:
			if duty.get(field)!=_initial[id][field]: return {}
		var claim: Dictionary = _initial[id].duplicate()
		for field in ["active","signed","signed_seq","ended_seq"]:
			if duty.has(field): claim[field] = duty[field]
		if not claim.has_all(["active","signed"]): return {}
		scope[id] = claim
	var changes := {}
	for row in original.events:
		if not scope.has(row.order): continue
		var updates: Dictionary = changes.get_or_add(row.order,{})
		if row.duty.signed and not updates.has("signed_seq"): updates.signed_seq = row.get("seq")
		if not row.duty.active and not updates.has("ended_seq"): updates.ended_seq = row.get("seq")
	for id in scope:
		var updates: Dictionary = changes.get(id,{})
		for key in ["signed_seq","ended_seq"]:
			if scope[id].get(key)!=updates.get(key) or (updates.get(key)!=null and (not updates[key] is int or updates[key]<1 or updates[key]>point.seq)): return {}
	return {"duties":scope,"results":original.results}

func progress_port() -> Dictionary:
	return {"update":orders.update,"conclusions":orders.conclusions}

func publish_order(proof_data: Dictionary, message: Dictionary) -> Dictionary:
	if not running() or not queue.public_boundary() or not take("B4.available") or not approvals.has("A1"):
		return {"status":"unavailable"}
	var auth: Dictionary = approvals.A1.call(proof_data.duplicate(true))
	var now: int = take("E2.point").at
	var seat: Dictionary = take("C2.directory").seat.call(now)
	if seat.is_empty() or auth.get("run")!=run or auth.get("observer")!=seat.actor or auth.get("term")!=seat.term or auth.get("until",seat.until)<=now:
		return {"status":"refresh"}
	return orders.publish(seat,message.duplicate(true))

func duty(proof_data: Dictionary,id: String,revision: int,op: String,caller: String) -> Dictionary:
	if not running(): return {"status":"unavailable"}
	return orders.conduct(take("D1.decision",[proof_data,caller]),id,revision,op)

func proof(saved: Dictionary) -> Dictionary:
	return {"orders":Edition.receipt(saved.D5.edition)}

func collect() -> void:
	if running(): orders.refresh_scope(take("E2.point"),0)

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if caller!="D1" or not at_evidence(point): return false
	var history: Array = _evidence_own.D5.orders.get(request.duty,[])
	var version: int = request.version
	if history.is_empty():
		var mission: Dictionary = _initial.get(request.duty,{})
		return mission.get("version")==version and mission.since<=request.at and request.at<mission.until and mission.post in request.posts
	if version<1 or version>history.size(): return false
	var order: Dictionary = history[version-1]
	if order.attempt=="" or order.message.order!=request.duty or order.message.version!=version: return false
	for event in _evidence_own.D5.events:
		if event.get("order")!=request.duty or event.get("duty",{}).get("version")!=version: continue
		var duty: Dictionary = event.duty
		if not duty.active or duty.post not in request.posts or request.at<event.at or request.at>=duty.until: return false
		return duty.post_owned or duty.receiver=={"actor":request.actor,"term":request.term}
	return false
