extends "../runtime/participant.gd"
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"D5","after":["D1","B1"],
		"needs":["D1.command","G6.visibility","B1.send","E2.point","D1.decision","B4.changed","B4.available","C2.directory"],
		"give":{"receive":[["B1"],orders.receive],
			"reply":[["B1"],orders.reply],
			"board":[["B4"],orders.board],
			"restrictions":[["B4"],orders.restrictions],
			"progress":[["D4"],progress_port],
			"publish":[["A1"],publish_order],
			"duty":[["C1","C3"],duty,1,true]}}

var orders = preload("orders.gd").new()

func mount(_content: Dictionary) -> String:
	parts.D5 = orders
	var error: String = orders.install(take("D1.command"),take("G6.visibility"),take("B1.send"),ports["E2.point"],take("C2.directory"))
	if error == "": orders.bind_wake(ports["B4.changed"])
	return error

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
