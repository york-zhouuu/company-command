extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D2","version":2,"upgrade":{"prior":1,"world_prior":3,"call":upgrade_reservations},"opening_guard":true,"after":["D1","E4"],
		"authorize":authorize,"proof_for":["B3.memory"],
		"needs":["E4.claim_origin","E2.operation_proof","D1.action_proof","H1.contact_proof","B3.memory","H1.contact","H4.usable_parts","E4.operation","E5.tool_use","E2.action_proof","E3.action_proof","B1.action_proof","E2.read",{"name":"D1.reserve","version":2},{"name":"G6.method_terms","version":2},"D1.action_cost","E4.assessment"],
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
	parts.D2.configure_field(ports["H1.contact"],ports["H4.usable_parts"],ports["E4.operation"],ports["E5.tool_use"],_current)
	parts.D2.prior_selections(previous.get("D2",{}),_old_keys)
	return ""

var _proof := {}
var _scope := {}

func authorize(token: Dictionary) -> Dictionary:
	if _proof.is_empty() or token!=_proof or not running(): return {}
	return _scope.duplicate(true)

func _current(packet: Dictionary) -> bool:
	var issue: Callable = take("B3.memory")
	if not issue.is_valid() or not _proof.is_empty(): return false
	_proof = {"id":preload("../runtime/vault.gd").identity()}
	_scope = packet
	var permitted = issue.call(_proof.duplicate(),1)
	var answer: Dictionary = permitted.request("basis",{}) if permitted!=null else {}
	var applied: bool = answer.get("status")=="current"
	if applied: packet.through = answer.through
	_proof = {}
	_scope = {}
	return applied

func ready() -> String:
	var issue: String = parts.D2.end_import(ports["E4.claim_origin"])
	if issue!="": return issue
	parts.D2.bind_assessment(take("E4.assessment"))
	queue.before_observation(parts.D2)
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
	return parts.D2.resources(use) if use in ["E3.walk","E3.vehicle","E3.equipment","signal","E3.interact"] else {}

func assistance() -> Dictionary:
	return parts.D2.assistance()

func invalidator() -> Callable:
	return parts.D2.invalidate

var _old_keys := false

func upgrade_reservations(own: Dictionary, receipt: Dictionary, signed: bool) -> Dictionary:
	var state: Dictionary = own.get("D2",{})
	if state.is_empty() or state.has("selections") or state.has("adoptions") or state.has("decided_tools"): return {}
	if state.get("offers",{}).values().any(func(r):return r.has("tool")): return {}
	state.merge({"selections":{},"adoptions":{},"decided_tools":{},"waiting":{},"disputes":{},"generation":0})
	_old_keys = true
	return retained_fragments(own,receipt,signed)

func schema() -> Dictionary:
	return S.grant(Reservations.declaration(),{"read":S.LOCAL+S.LIMITS+["capacity","reservation","identity","passage","hull"],
		"write":["reservation","capacity"],"propose":true,"motion_receipts":true})

func opening_empty(key: String, data: Dictionary) -> bool:
	return data.get("selections",{})=={} and data.get("adoptions",{})=={} and data.get("waiting",{})=={} and data.get("disputes",{})=={} and data.get("generation",0)==0 and data.get("stops")=={} and data.get("offers",{})=={} and data.get("feedback")==parts.D2.feedback.capture()

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if not at_evidence(point): return false
	if caller=="B2": return preload("personal_feedback.gd").proves(_evidence_own.D2.feedback,request)
	if caller!="E3": return false
	if request.has("lease"):
		var held: Dictionary = _evidence_own.D2.selections.get(JSON.stringify(["E3.interact",request.id]),{})
		var physical := []
		for actor in request.team:
			for resource in preload("consent.gd").physical_resources(request.station[actor]):
				if resource not in physical: physical.append(resource)
		var origin := {"needs":request.needs,"from":request.from,"allocated":physical,"expense":request.expense,"id":request.id,"step":request.step}
		return take("D1.action_proof",[point,origin]) and held.get("generation")==request.lease and held.hands==request.hands and held.at[0]<=request.basis[0] and held.at[1]==request.basis[1] and held.window.from==request.from and held.window.to==request.due
	if request.has("grant"): return take("E2.action_proof",[point,request])
	var row: Dictionary = _evidence_own.D2.offers.get(request.id,{})
	if row.get("actor")!=request.actor or row.slot!=request.slot: return false
	return row.get("assistance",{}).get("action","")==request.get("action","")

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	if not take("D1.action_proof",[point,{"adoptions":_evidence_own.D2.adoptions}]): return "adoption_origin"
	var grants: Dictionary = parts.D2.issued()
	for slot in grants:
		var grant: Dictionary = grants[slot]
		if not take("E2.operation_proof",[point,{"slot":slot,"grant":grant}]): return "reservation_receipt"
		if grant.has("tool"):
			var order := grant.duplicate()
			order.actor = grant.holder
			order.slot = slot
			order.issued = parts.D2.facts.receipt(grant.token).get("at",-1)
			if not take("D1.action_proof",[point,{"order":order}]): return "tool_signature"
	for key in _evidence_own.D2.selections:
		var address: Array = JSON.parse_string(key)
		if address[0]!="E3.interact": continue
		var held: Dictionary = _evidence_own.D2.selections[key]
		var evidence := {"id":address[1],"lease":held.generation,"hands":held.hands,"window":held.window,"step":held.step}
		if not take("E3.action_proof",[point,evidence]): return "orphan_control_lease"
	for id in _evidence_own.D2.offers:
		var row: Dictionary = _evidence_own.D2.offers[id]
		if row.has("tool"):
			if not take("D1.action_proof",[point,{"order":row}]): return "tool_owner"
			continue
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
