extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D2","opening_guard":true,"after":["D1","E4"],
		"needs":["E2.action_proof","E3.action_proof","B1.action_proof","E2.read",{"name":"D1.reserve","version":2},{"name":"G6.method_terms","version":2},"D1.action_cost","E4.assessment"],
		"schema":schema,
		"give":{"withdrawal":[["E3"],withdrawal],"action_proof":[["E3","B2"],action_proof,1,true],"wait":[["D1"],wait_here],
			"feedback":[["B2"],feedback],
			"movement":[["E3"],movement,3],
			"media":[["B1","E3"],media,3,true],
			"resources":[["E3"],resources,2],
			"assistance":[["E3"],assistance,3],
			"invalidate":[["H3"],invalidator]}}

const Reservations = preload("reservations.gd")

func withdrawal(key: String, ids: Array, cut: Dictionary) -> bool:
	return parts.D2.withdrawal(key,ids,cut)

func mount(_content: Dictionary) -> String:
	parts.D2 = Reservations.new(take("D1.reserve"))
	parts.D2.importing = restoring
	parts.D2.configure_batch(queue.request_round,take("D1.action_cost"),take("G6.method_terms"))
	parts.D2.bind(take("E2.read",[{}]),queue.bind("D2",parts.D2))
	return ""

func ready() -> String:
	parts.D2.end_import()
	parts.D2.bind_assessment(take("E4.assessment"))
	queue.after_settlement(parts.D2.adjudicate,"assign","E3.actions",true)
	return ""

func wait_here(actor: String,action: String,vote: Dictionary) -> String:
	return parts.D2.wait_here(actor,action,vote)

func feedback():
	return parts.D2.feedback

func movement(released: Callable, notify: Callable) -> Dictionary:
	return parts.D2.movement(released,notify)

func media(use: String, caller: String):
	if caller=="B1" and use=="communication": return parts.D2.media_for("B1")
	if caller=="E3" and use in ["B3","C2"]: return parts.D2.media_for(use)
	return {}

func resources(use: String) -> Dictionary:
	return parts.D2.resources(use) if use in ["E3.walk","E3.vehicle","E3.equipment","signal"] else {}

func assistance() -> Dictionary:
	return parts.D2.assistance()

func invalidator() -> Callable:
	return parts.D2.invalidate

func schema() -> Dictionary:
	return S.grant(Reservations.declaration(),{"read":S.LOCAL+S.LIMITS+["capacity","reservation","identity","passage","hull"],
		"write":["reservation","capacity"],"propose":true,"motion_receipts":true})

func opening_empty(key: String, data: Dictionary) -> bool:
	return data.get("stops")=={} and data.get("offers",{})=={} and data.get("feedback")==parts.D2.feedback.capture()

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if not at_evidence(point): return false
	if caller=="B2": return preload("personal_feedback.gd").proves(_evidence_own.D2.feedback,request)
	if caller!="E3": return false
	if request.has("grant"): return take("E2.action_proof",[point,request])
	var row: Dictionary = _evidence_own.D2.offers.get(request.id,{})
	if row.get("actor")!=request.actor or row.slot!=request.slot: return false
	return row.get("assistance",{}).get("action","")==request.get("action","")

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	for id in _evidence_own.D2.offers:
		var row: Dictionary = _evidence_own.D2.offers[id]
		var query := {"id":id,"actor":row.actor,"slot":row.slot}
		if row.has("assistance"):
			query.action = row.assistance.action
			query.step = row.assistance.index
			query.version = row.assistance.plan.get("revision",1)
			query.paid = row.assistance.get("paid",[])
		if not take("E3.action_proof",[point,query]): return "reservation_origin"
	for owner in ["B1","B3","C2"]:
		var target := "B1" if owner=="B1" else "E3"
		if not take(target+".action_proof",[point,{"use":owner,"resources":parts.D2.media_claims(owner)}]): return "media/"+owner
	return ""
