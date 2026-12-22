extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D1","opening_guard":true,"after":["C2"],
		"needs":["E2.action_proof","E3.action_proof","B1.action_proof","B3.action_proof","D5.action_proof","E2.read","E2.point","C2.term","C2.cooperation","D5.action_scope","B3.action_cue","G6.method_terms","C2.roster","C2.directory","B2.conscious","B2.profile","G6.visibility","E3.action_stage",{"name":"E3.changed","version":2},"D2.wait"],
		"schema":schema,
		"give":{"action_proof":[["E3","B1","E5"],action_proof,1,true],"backup":[["E5"],backup],"action_message":[["B1"],message_permit],"action_cost":[["E3","D2"],cost,1,true],"decision":[["E4","D5","E3"],decision],
			"choices":[["B4"],choices],
			"command":[["D5"],command],
			"reserve":[["D2"],reserve,2],
			"vehicle_material":[["H3"],vehicle_material],"work":[["E3"],work,2],
			"personal":[["B3","E3"],personal,1,true],
			"agreement":[["E3"],agreement,2],
			"consent":[["C1","C3"],consent,2,true],
			"eligibility":[["C4"],decision,1,true]}}

var _authority

func mount(_content: Dictionary) -> String:
	var roles = take("C2.roster")
	_authority = preload("personal_authority.gd").new(roles)
	parts["D1.feedback"] = _authority
	var rules = take("G6.visibility")
	parts["D1.command"] = preload("command_authority.gd").new(take("C2.directory"),roles,_authority,rules.rules.inherit_orders)
	parts.D1 = preload("consent.gd").new(take("E2.read",[{}]),running,decision,ports["C2.term"])
	parts.D1.stage_for = ports["E3.action_stage"]
	parts.D1.attach(ports["C2.cooperation"],ports["D5.action_scope"],ports["B3.action_cue"],take("G6.method_terms"),ports["E3.changed"],queue.bind("D1",parts.D1))
	queue.on_boundary(parts.D1.expire)
	return ""

func decision(proof: Dictionary,caller: String) -> Dictionary:
	if not running() or not approvals.has(caller): return {}
	var permit = approvals[caller].call(proof.duplicate(true))
	if not permit is Dictionary or permit.get("run") != run: return {}
	var actor: String = permit.get("observer","")
	var term: Dictionary = take("C2.term",[actor])
	if term.is_empty() or term.term != permit.get("term") or not take("B2.conscious",[actor]) or take("B2.profile",[actor]).is_empty(): return {}
	if not permit.get("until") is int or not permit.get("known",[]) is Array: return {}
	var limit := mini(term.get("until",9223372036854775807),permit.until)
	if not preload("../core/deadlines.gd").before(take("E2.point").at,limit): return {}
	return {"actor":actor,"term":term.term,"until":limit,"run":run,"evidence":permit.get("evidence",{}).duplicate(true),"known":permit.get("known",[]).duplicate()}

func vehicle_material(proof: Dictionary) -> Dictionary:
	var current := decision(proof,"C4")
	if current.is_empty(): return {}
	for material in current.known:
		if not material is Dictionary or material.get("kind")!="vehicle" or material.get("version")!=1: continue
		if material.get("ref")!=proof.get("ref") or not material.has("ref"): continue
		if material.get("actor")!=current.actor or material.get("term")!=current.term: return {}
		if not material.get("until") is int or material.until<=take("E2.point").at: return {}
		var result: Dictionary = material.duplicate(true)
		result.until = mini(result.until,current.until)
		return result
	return {}

func consent(proof: Dictionary, caller: String) -> Dictionary:
	return parts.D1.bind_decisions(proof,caller,ports["E3.changed"],ports["D2.wait"])

func choices() -> Callable:
	return parts["D1.command"].choices

func command():
	var policy = parts["D1.command"]
	return {"approves":policy.approves,"audit":policy.audit,"reject":policy.reject,"applicable":policy.applicable}

func reserve() -> Dictionary:
	return parts.D1.reservation_authority()

func work() -> Dictionary:
	return parts.D1.work_authority()

func personal(caller: String) -> Dictionary:
	if caller=="E3": return {"permits":_authority.permits}
	return {"collect":_authority.collect,"disclose":_authority.disclose}

func agreement() -> Callable:
	return parts.D1.agreement

func schema() -> Dictionary:
	return S.grant({"version":2,"fields":{"duties":{"type":TYPE_ARRAY}}},
		{"read":["identity","duties","reservation","body_limits"],"write":["duties"],"propose":true,"receive":true})

func ready() -> String:
	parts.D1.listen()
	queue.after_settlement(parts.D1.refresh,"authorized","B3.memory")
	return ""

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	if not parts.D1.reconcile(): return "appointment_basis"
	var state: Dictionary = _evidence_own.D1
	for key in state.history:
		var signed: Dictionary = state.history[key]
		if key!=JSON.stringify([JSON.stringify(["action",signed.action,signed.actor]),signed.term,signed.revision]): return "wrong_signer"
		if not take("C2.cooperation",["original",signed.actor,signed.term,{"at":signed.at,"index":signed.index,"posts":signed.posts}]): return "signature_term"
		if signed.duty!="" and not take("D5.action_proof",[point,{"duty":signed.duty,"version":signed.duty_version,"at":signed.at,"actor":signed.actor,"term":signed.term,"posts":signed.posts}]): return "duty_version"
	for id in state.joint.records:
		for row in state.joint.records[id].values():
			var key := JSON.stringify([JSON.stringify(["action",id,row.actor]),row.term,row.revision])
			if not state.history.has(key) or not take("B3.action_proof",[point,{"actor":row.actor,"term":row.term,"start":row.start}]): return "individual_basis"
			for trigger in row.get("triggers",{}).values():
				if not _recognized(point,row,trigger): return "missing_condition"
	for key in state.pending:
		var ref: Dictionary = state.pending[key]
		if key!=ref.get("attempt") or state.attempts.has(key) or not _expense_origin(state,ref,point): return "expense_origin"
		if not take("E3.action_proof",[point,{"attempt":key,"id":ref.action,"index":ref.step}]): return "orphan_expense"
	var totals := {}
	for key in state.attempts:
		var result = state.attempts[key]
		if key.begins_with("send/"):
			if not take("B1.action_proof",[point,{"key":key.trim_prefix("send/"),"attempt":result}]): return "send_attempt"
		elif result is Dictionary:
			var ref: Dictionary = result.get("scope",{})
			if ref.get("attempt")!=key or not _expense_origin(state,ref,point) or result.at>point.at or result.at<ref.began: return "expense_cut"
			var paid := 0
			for actor in result.actual: paid += result.actual[actor].get("charge",0)
			if paid>0 or not result.effect.is_empty():
				if not take("E2.action_proof",[point,{"effect":result.effect,"attempt":key,"charge":paid}]): return "unconfirmed_input"
			for item in ref.items.values():
				var amount = result.actual.get(item.actor,{}).get(item.unit,0)
				if amount<0 or amount>item.amount: return "expense_quantity"
				totals[item.key] = totals.get(item.key,0)+amount
		elif not result is int or result>point.at: return "trigger_cut"
	return "" if totals==state.spent else "payment_total"

func cost(caller: String):
	return parts.D1.cost_port(caller)

func message_permit(key: String, attempt: String) -> Dictionary:
	return parts.D1.send_permit(key,attempt)

func backup(permit: Dictionary, at: int) -> bool:
	return parts.D1.check_backup(permit,at)

func opening_empty(key: String, data: Dictionary) -> bool:
	if key!="D1": return super.opening_empty(key,data)
	for field in ["votes","delegations","history","spent","pending","attempts"]:
		if data.get(field,{})!={}: return false
	var joint: Dictionary = data.get("joint",{})
	return joint.get("records",{})=={} and joint.get("versions",{})=={}

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if not at_evidence(point): return false
	var state: Dictionary = _evidence_own.D1
	match caller:
		"B1": return state.attempts.get("send/"+request.key)==request.attempt
		"E3":
			var entry: Dictionary = state.pending.get(request.expense,{})
			return entry.get("action")==request.id and entry.step==request.index and entry.attempt==request.expense
		"E5":
			var key := JSON.stringify([request.get("authorization",""),request.get("term"),request.get("revision")])
			var signed: Dictionary = state.history.get(key,{})
			if signed.get("actor")!=request.get("actor") or signed.until<request.until: return false
			var original: Dictionary = signed.backup
			if original.is_empty() or original.until<request.until: return false
			for field in ["channel","target","modes","risk"]:
				if original.get(field)!=request.get(field): return false
			return request.remaining>=0 and request.time>=0 and request.remaining<=original.remaining and request.time<=original.time
	return false

func _recognized(point: Dictionary, row: Dictionary, proof_data: Dictionary) -> bool:
	if proof_data.has("ref"):
		return take("B3.action_proof",[point,{"actor":row.actor,"term":row.term,"ref":proof_data.ref,"revision":proof_data.revision}])
	for part in proof_data.get("parts",[]):
		if not _recognized(point,row,part): return false
	return true

func _expense_origin(state: Dictionary, ref: Dictionary, point: Dictionary) -> bool:
	if ref.get("began",point.at+1)>point.at or not ref.has_all(["signers","items","step","attempt","action"]): return false
	for item in ref.items.values():
		var term = ref.signers.get(item.actor)
		var key := JSON.stringify([JSON.stringify(["action",ref.action,item.actor]),term,item.revision])
		var signed: Dictionary = state.history.get(key,{})
		if signed.is_empty() or signed.at>ref.began or signed.until<ref.began: return false
		if item.key!=JSON.stringify([ref.action,item.actor,term,item.unit]) or item.limit!=signed.limits.get(item.unit,9223372036854775807): return false
		if item.amount<0 or item.amount>item.limit: return false
	return true
