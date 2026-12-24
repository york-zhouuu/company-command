extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D1","empty_from":{"D1.command":"B4","D1.feedback":"B3"},"opening_guard":true,"after":["C2"],
		"needs":["E2.handoff_receipts","E2.action_proof","E3.action_proof","B1.action_proof","B3.action_proof","D5.action_proof","E2.read","E2.point","C2.term","C2.cooperation","D5.action_scope","B3.action_cue","B3.route_basis","E4.chosen_route","G6.method_terms","C2.roster","C2.directory","B2.conscious","B2.profile","G6.visibility","E3.action_stage",{"name":"E3.changed","version":2},"D2.wait"],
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
	parts.D1.route_for = _authorized_walk
	parts.D1.exit_for = _authorized_exit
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

# The executor can resolve only a specific selection from a live
# personal decision. This does not issue an action or pay for travel.
func chosen_route(proof: Dictionary, role: String, ref: Dictionary) -> Dictionary:
	var grant: Dictionary = parts.D1.work_authority().grant.call(proof,role)
	if grant.is_empty() or ref not in grant.known: return {}
	if ref.get("actor")!=grant.actor or ref.get("term")!=grant.term or ref.get("role")!=role: return {}
	return _route_at(ref,take("E2.point").at,{})

func _route_at(ref: Dictionary,at: int,original: Dictionary) -> Dictionary:
	if ref.get("kind")!="personal_route" or ref.get("version")!=1 or not ref.get("until") is int or at>=ref.until: return {}
	var packet: Dictionary = take("B3.route_basis",[ref,at,original])
	if packet.is_empty(): return {}
	return take("E4.chosen_route",[ref,packet,at,original])

# Drivers and other active collaborators each name a source in their own
# decision. The crew plan carries only the agreed name, never a shared packet.
func _authorized_exit(ref: Dictionary, zone: String, actor: String, term: int, role: String, at: int, original: Dictionary) -> bool:
	if ref.get("kind")!="personal_exit" or ref.get("version")!=1 or zone.is_empty(): return false
	if ref.get("actor")!=actor or ref.get("term")!=term or ref.get("role")!=role: return false
	if ref.get("exit_zone")!=zone or not ref.get("until") is int or ref.until<=at: return false
	var packet: Dictionary = take("B3.route_basis",[ref,at,original])
	if packet.is_empty(): return false
	var node: Dictionary = packet.material.nodes.get(ref.get("anchor"),{})
	return node.get("exit_zone")==zone and node.source==ref.get("source")

func _authorized_walk(plan: Dictionary, actor: String, term: int, role: String, at: int, original: Dictionary) -> bool:
	var ref: Dictionary = plan.get("route",{})
	if ref.get("actor")!=actor or ref.get("term")!=term or ref.get("role")!=role: return false
	var path := _route_at(ref,at,original)
	if path.is_empty() or path.method!=plan.get("method") or path.formation!=plan.get("formation"): return false
	if plan.has("exit_zone"):
		return path.has("exit_zone") and path.exit_zone==plan.exit_zone and path.usable==path.legs.size()
	return path.usable>0

func work() -> Dictionary:
	var scope: Dictionary = parts.D1.work_authority()
	scope.chosen_route = chosen_route
	return scope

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
		if signed.action.begins_with("E3.walk/") or signed.has("walk"):
			if not signed.action.begins_with("E3.walk/") or not signed.has("walk"): return "missing_walk"
			if not _authorized_walk(signed.walk,signed.actor,signed.term,signed.walk.role,signed.at,point): return "invalid_walk_origin"
		if signed.has("vehicle_exit") or signed.has("rescue_exit"):
			var origin: Dictionary = signed.get("vehicle_exit",signed.get("rescue_exit"))
			if not _authorized_exit(origin.basis,origin.zone,signed.actor,signed.term,origin.role,signed.at,point):
				return "invalid_vehicle_exit_origin"
		if signed.duty!="" and not take("D5.action_proof",[point,{"duty":signed.duty,"version":signed.duty_version,"at":signed.at,"actor":signed.actor,"term":signed.term,"posts":signed.posts}]): return "duty_version"
	var transfers: Dictionary = take("E2.handoff_receipts",[point])
	if transfers.has("error"): return transfers.error
	var prefixes := {}
	for attempt in transfers.walks:
		var walk: Dictionary = transfers.walks[attempt]
		var bill: Dictionary = state.attempts.get(attempt,{})
		var cost: Dictionary = state.pending.get(attempt,bill.get("scope",{}))
		if not attempt.begins_with("walk/") or cost.get("action")!=walk.id or cost.began!=walk.from or cost.items.size()!=1: return "walk_payment"
		var item: Dictionary = cost.items.values().front()
		if item.unit!="us" or walk.actor!=item.actor or walk.to>cost.until: return "walk_actor"
		if not cost.signers.has(item.actor): return "walk_term"
		var owner := JSON.stringify([walk.id,item.actor,cost.signers[item.actor],item.revision])
		var previous: Dictionary = prefixes.get(owner,{})
		var elapsed: int = walk.to-walk.from
		if previous.is_empty() or previous.done:
			if walk.offset!=0 or (not previous.is_empty() and walk.edge<=previous.edge): return "walk_edge"
		elif walk.edge!=previous.edge or walk.offset!=previous.offset+(previous.to-previous.from): return "walk_offset"
		if previous.get("to",0)>walk.from: return "walk_overlap"
		if state.pending.has(attempt):
			if walk.to!=point.at or walk.done: return "walk_pending"
		elif bill.effect!=walk.last.effect or bill.actual.get(item.actor,{}).get("us")!=elapsed or bill.at<walk.to:
			return "walk_paid"
		prefixes[owner] = walk
	var arrivals := {}
	for arrival in transfers.arrivals:
		if not _arrived(state,arrival): return "vehicle_arrival_basis"
		if not arrival.get("rescue",false): arrivals[arrival.effect] = arrival
	for exit in transfers.departures:
		var act: Dictionary = exit.action
		if act.work.begins_with("E3.vehicle/") and act.has("zone"):
			var reached: Dictionary = arrivals.get(act.effect,{})
			if reached.get("action")!=act.work or reached.zone!=act.zone: return "missing_vehicle_arrival"
			if not preload("consent.gd").covers_arrival(state.attempts[reached.expense],act.effect,exit.at): return "expired_vehicle_exit"
		if not act.work.begins_with("E3.walk/"): continue
		var actor: String = act.roots.front()
		var label := JSON.stringify([JSON.stringify(["action",act.work,actor]),act.term,act.revision])
		var walker: Dictionary = state.history.get(label,{})
		if walker.get("walk",{}).get("exit_zone")!=act.zone or walker.at>exit.at or walker.until<exit.at: return "walk_exit_origin"
	for transfer in transfers.receipts:
		if not _received(state,transfer): return "rear_receipt_basis"
	for id in state.joint.records:
		for row in state.joint.records[id].values():
			var key := JSON.stringify([JSON.stringify(["action",id,row.actor]),row.term,row.revision])
			if not state.history.has(key) or not take("B3.action_proof",[point,{"actor":row.actor,"term":row.term,"start":row.start}]): return "individual_basis"
			var signature: Dictionary = state.history[key]
			var vehicle_exit: Dictionary = signature.get("vehicle_exit",signature.get("rescue_exit",{}))
			if row.kind in ["vehicle","rescue"] and row.plan.has("exit_zone"):
				if not signature.has("vehicle_exit" if row.kind=="vehicle" else "rescue_exit"): return "exit_role"
				if row.at!=state.history[key].at or vehicle_exit.is_empty(): return "missing_vehicle_exit"
				if vehicle_exit.role!=row.role or vehicle_exit.zone!=row.plan.exit_zone or vehicle_exit.basis!=row.permission.get("exit_basis"):
					return "changed_vehicle_exit"
			elif not vehicle_exit.is_empty(): return "unexpected_vehicle_exit"
			if row.kind=="walk" or row.plan.has("route") or id.begins_with("E3.walk/"):
				if row.kind!="walk" or row.plan.get("team")!=[row.actor] or row.plan.get("actor")!=row.actor or row.at!=signature.at: return "wrong_walker"
				if not signature.has("walk") or signature.walk.role!=row.role or row.until!=signature.until: return "wrong_route_owner"
				if not row.get("ended",false):
					var owner := JSON.stringify([id,row.actor,row.term,row.revision])
					var basis := {"walk":id,"actor":row.actor,"term":row.term,"revision":row.revision,
						"paused":row.get("paused",false),"paid":prefixes.get(owner,{})}
					if not take("E3.action_proof",[point,basis]): return "missing_walk_work"
				for field in ["method","route","formation","exit_zone"]:
					if row.plan.get(field)!=signature.walk.get(field): return "changed_route"
			for trigger in row.get("triggers",{}).values():
				if not _recognized(point,row,trigger): return "missing_condition"
	for key in state.pending:
		var ref: Dictionary = state.pending[key]
		if key!=ref.get("attempt") or state.attempts.has(key) or not _expense_origin(state,ref,point): return "expense_origin"
		var query := {"attempt":key,"id":ref.action,"index":ref.step}
		if ref.action.begins_with("rescue/"):
			var span: Dictionary = transfers.transports.get(key,{})
			if not span.is_empty() and (span.work!=ref.action or span.step!=ref.step or span.start<ref.began or span.through>ref.until):
				return "transport_payment"
			var durations := {}
			for item in ref.items.values():
				if item.unit=="us": durations[item.actor] = item.amount
			query.transport = {"start":ref.began,"until":ref.until,"durations":durations,"span":span}
		if not take("E3.action_proof",[point,query]): return "orphan_expense"
	var totals := {}
	for key in state.attempts:
		var result = state.attempts[key]
		if key.begins_with("send/"):
			if not take("B1.action_proof",[point,{"key":key.trim_prefix("send/"),"attempt":result}]): return "send_attempt"
		elif result is Dictionary:
			var ref: Dictionary = result.get("scope",{})
			if ref.get("attempt")!=key or not _expense_origin(state,ref,point) or result.at>point.at or result.at<ref.began: return "expense_cut"
			if key.begins_with("walk/") and not transfers.walks.has(key):
				if not result.effect.is_empty() or result.actual.values().any(func(value): return value.get("us",0)!=0): return "walk_unpaid"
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
			if request.has("spent"):
				var paid = state.attempts.get(request.spent)
				return paid is Dictionary and paid.scope.action==request.id and paid.scope.step==request.index and paid.effect==request.effect and paid.actual==request.demands
			if request.has("watch"):
				var authority: Dictionary = parts.D1.step(request.id,request.watch,request.index,point.at)
				if authority.is_empty() or not authority.appointments.has(request.operator) or point.at>=request.until: return false
				if not request.has("expense"): return true
				var reserved: Dictionary = state.pending.get(request.expense,{})
				if reserved.get("signers")!=authority.appointments or reserved.action!=request.id or reserved.step!=request.index: return false
				if request.due<=point.at or request.due>=request.until or request.due>mini(reserved.until,authority.until): return false
				var amounts := {}
				for item in reserved.items.values(): amounts.get_or_add(item.actor,{})[item.unit] = item.amount
				return amounts==request.demands
			if request.has("route"):
				var ref: Dictionary = request.route
				var row: Dictionary = state.joint.records.get(request.id,{}).get(ref.get("actor"),{})
				if row.get("kind")!="walk" or row.term!=request.term or row.role!=ref.get("role") or row.plan!=request.plan: return false
				if row.get("ended",false) or request.actor!=row.actor or request.revision!=row.revision or row.until<point.at: return false
				var selected := _route_at(ref,row.at,point)
				if selected.is_empty() or selected!=request.path: return false
				if request.state!="working": return not request.has("expense")
			var entry: Dictionary = state.pending.get(request.expense,{})
			if entry.get("action")!=request.id or entry.step!=request.index or entry.attempt!=request.expense: return false
			if not request.has("drive") and not request.has("route"): return true
			if entry.began!=request.began or request.due>entry.until or request.due<=entry.began: return false
			var plan: Dictionary = request.plan if request.has("route") else request.drive
			var paid_time := {}
			for item in entry.items.values():
				if item.unit!="us": continue
				if request.has("route") and item.revision!=request.revision: return false
				if paid_time.has(item.actor) or item.actor not in plan.team or item.amount!=request.due-entry.began: return false
				paid_time[item.actor] = true
			if paid_time.size()!=plan.team.size(): return false
			var scope: Dictionary = parts.D1.step(request.id,plan,request.index,point.at)
			if scope.is_empty() or scope.appointments!=entry.signers or scope.until<request.due: return false
			if request.has("route"): return true
			return preload("../resources/action_methods.gd").vehicle_operator(plan,request.index)==request.operator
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

# An expired choice drops from the current team. Its original signature
# remains addressable by the revision charged for that person's time.
func _arrived(state: Dictionary, arrival: Dictionary) -> bool:
	var paid: Dictionary = state.attempts.get(arrival.expense,{})
	if paid.get("at")!=arrival.at: return false
	if not arrival.get("rescue",false) and paid.get("effect")!=arrival.effect: return false
	var ref: Dictionary = paid.scope
	if ref.action!=arrival.action or ref.step!=arrival.step or ref.until<arrival.at: return false
	var remaining: Array = arrival.team.duplicate()
	if remaining.is_empty() or ref.signers.size()!=remaining.size(): return false
	for item in ref.items.values():
		if item.unit!="us": continue
		if item.actor not in remaining or not ref.signers.has(item.actor): return false
		remaining.erase(item.actor)
		var key := JSON.stringify([JSON.stringify(["action",ref.action,item.actor]),ref.signers[item.actor],item.revision])
		var signed: Dictionary = state.history.get(key,{})
		var rescue: bool = arrival.get("rescue",false)
		if signed.get("rescue_exit" if rescue else "vehicle_exit",{}).get("zone")!=arrival.zone: return false
		var used: int = paid.actual.get(item.actor,{}).get("us",-1)
		if used<0 or used>arrival.at-ref.began or (not rescue and used!=arrival.at-ref.began): return false
	return remaining.is_empty()

func _received(state: Dictionary, transfer: Dictionary) -> bool:
	var grant: Dictionary = transfer.grant
	var attempt: Dictionary = state.attempts.get(transfer.expense,{})
	if attempt.get("effect")!=transfer.effect or attempt.get("at")!=grant.at: return false
	var ref: Dictionary = attempt.scope
	if ref.action!=grant.action or ref.step!=grant.step or grant.operator==grant.actor: return false
	for actor in [grant.operator,grant.actor]:
		var began: Array = ref.get("rear",{}).get(actor,[])
		var final_sig: Array = grant.signatures.get(actor,[])
		if began.size()!=2 or final_sig.size()!=2 or began[0]!=final_sig[0] or began[1]>final_sig[1]: return false
		if ref.signers.get(actor)!=began[0]: return false
		for stage_id in 2:
			var sig: Array = began if stage_id==0 else final_sig
			var at: int = ref.began if stage_id==0 else grant.at
			var key := JSON.stringify([JSON.stringify(["action",grant.action,actor]),sig[0],sig[1]])
			var row: Dictionary = state.history.get(key,{})
			if row.is_empty() or row.at>at or row.until<at: return false
			var chosen: Dictionary = row.get("receipt",{})
			if chosen.get("post")!=grant.post or chosen.item!=grant.item or chosen.recipient!=grant.actor: return false
			if chosen.operators.get(grant.step,chosen.operator)!=grant.operator: return false
			var query := {"at":at,"index":row.index}
			if actor==grant.actor:
				if grant.term!=sig[0]: return false
				query.merge({"person":grant.person,"item":grant.item,"operator":grant.operator,"post":grant.post})
				if take("C2.cooperation",["rear_original",actor,sig[0],query])!=true: return false
			elif not take("C2.cooperation",["original",actor,sig[0],query]): return false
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
