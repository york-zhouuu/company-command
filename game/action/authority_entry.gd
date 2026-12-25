extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D1","version":3,"upgrade":{"prior":2,"call":upgrade_action,"earlier":{"prior":1,"world_prior":2,"call":upgrade_qualification_consumer}},
		"empty_from":{"D1.command":"B4","D1.feedback":"B3"},"opening_guard":true,"after":["C2"],
		"needs":["E2.operation_proof","B3.material_groups","B3.accept_handling","C2.personnelChange","C2.eligibility","C2.file_origin","G6.organization","G6.succession","B1.appointment_path","B1.send","B3.vacancy","B3.order_evidence","B1.formal","B1.letter","C2.membership","D5.constraints","D3.criteria","B1.transmission","E2.handoff_receipts","E2.action_proof","E3.action_proof","E3.paid_work","B1.action_proof","B3.action_proof",{"name":"D5.action_proof","version":2},"E2.read","E2.point",{"name":"C2.term","version":2},{"name":"C2.cooperation","version":2},"C2.skills_at","C2.skill_origin",{"name":"D5.action_scope","version":2},"B3.action_cue","B3.interaction_basis","B3.route_basis","E4.chosen_route",{"name":"G6.method_terms","version":2},{"name":"C2.roster","version":2},{"name":"C2.directory","version":2},"B2.conscious","B2.conscious_at","B2.profile","G6.visibility","E3.action_stage",{"name":"E3.changed","version":2},"D2.wait"],
		"schema":schema,
		"give":{"letter_scope":[["B1"],letter_scope],"performed":[["E3"],performed],"emergency_letter":[["B3"],emergency_letter],"personnel":[["C2"],personnel],"record":[["C1","C3","A2"],record,1,true],"can_emit":[["B1"],can_emit],"authorize_terms":[["C2"],authorize_terms],"term_proof":[["C2"],term_proof],"file_scope":[["C2"],file_scope],
			"appointment":[["C1","C3","A2","B4"],appointment,1,true],"action_proof":[["E3","B1","E5","D2"],action_proof,1,true],"backup":[["E5"],backup],"action_message":[["B1"],message_permit],"action_cost":[["E3","D2"],cost,1,true],"decision":[["E4","D5","E3"],decision],
			"choices":[["B4"],choices],
			"command":[["D5"],command,2],"standing":[["C1","C3"],standing,1,true],
			"reserve":[["D2"],reserve,2],
			"interaction_material":[["E3"],interaction_material],"vehicle_material":[["H3"],vehicle_material],"work":[["E3"],work,2],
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
	parts["D1.appointments"] = preload("appointments.gd").new(ports,rules.posts,_obtain,queue.request_round)
	parts["D1.command"] = preload("command_authority.gd").new(take("C2.directory"),roles,_authority,rules.rules.inherit_orders)
	var policy = parts["D1.command"]
	policy.rules = rules.posts
	policy.member = ports["C2.membership"]
	policy.criteria = ports["D3.criteria"]
	policy.transmission = ports["B1.transmission"]
	policy.obtain = _obtain
	parts.D1 = preload("consent.gd").new(take("E2.read",[{}]),running,decision,ports["C2.term"])
	parts.D1.personal_basis = ports["B3.interaction_basis"]
	parts.D1.route_for = _authorized_walk
	parts.D1.path_for = _route_at
	parts.D1.exit_for = _authorized_exit
	parts.D1.stage_for = ports["E3.action_stage"]
	parts.D1.attach(ports["C2.cooperation"],ports["D5.action_scope"],ports["B3.action_cue"],take("G6.method_terms"),ports["E3.changed"],queue.bind("D1",parts.D1),ports["C2.skills_at"])
	queue.on_boundary(parts.D1.expire)
	return ""

func record(proof: Dictionary, request: Dictionary, caller: String) -> Dictionary:
	var signer := decision(proof,caller)
	if signer.is_empty() or not preload("../world/contract.gd").plain(request): return {"status":"unavailable"}
	if caller=="A2" and take("C2.directory").seat.call(take("E2.point").at).get("actor")!=signer.actor: return {"status":"unavailable"}
	if caller=="C3" and request.get("op")!="self": return {"status":"unavailable"}
	return take("C2.personnelChange",[{"actor":signer.actor,"term":signer.term,"until":signer.until},request])

func personnel(signer: Dictionary, request: Dictionary, cut: Dictionary) -> bool:
	if not running() or not _confirm(signer) or take("E2.point")!=cut or signer.until<=cut.at: return false
	var subject: String = request.get("actor","")
	var op: String = request.get("op","")
	if op=="self": return subject==signer.actor and request.get("disclosure")=="private"
	if subject==signer.actor or op in ["unit","transfer","return","loan","appointment","promotion"]: return false
	var directory: Dictionary = take("C2.directory")
	var post: String = request.get("post","")
	var scope: Dictionary = directory.holder.call(post,cut.at)
	if scope.get("actor")!=signer.actor or not directory.briefing.call(scope,cut.at).people.has(subject): return false
	var office: Dictionary = parts["D1.command"]._mandate(scope,cut.at)
	var right := "record"
	if op in ["qualify","withdraw"]: right = "certify"
	elif preload("../people/career.gd").HONOUR.has(op): right = "honour"
	if right not in office.get("rights",[]): return false
	var original := _obtain(signer.actor,signer.term,{"handling":request.get("handling","")},false)
	if original.get("stance")!="accept" or original.get("file")!=request.get("source") or not original.has("file"): return false
	var terms := request.duplicate(true)
	for field in ["request","handling","source"]: terms.erase(field)
	return original.get("personnel",{})==terms

func can_emit(document: String, attempt: String, now: int) -> bool:
	return running() and parts["D1.appointments"].can_emit(document,attempt,now)

func authorize_terms(cut: Dictionary, phase_name: String, data: Dictionary) -> Array:
	if not running() or take("E2.point")!=cut: return []
	return parts["D1.appointments"].authorize(cut,phase_name,data)

func term_proof(id: String, grant: Dictionary, point: Dictionary) -> bool:
	return at_evidence(point) and parts["D1.appointments"].recorded(id,grant)

func emergency_letter(actor: String, term_id: int, post: String, reference: String, heard := false) -> bool:
	return parts["D1.appointments"].permitted(take("B1.letter",[actor,term_id,reference,heard]),actor,term_id,post)

func file_scope(actor: String, term_id: int, channel: String, post: String, emergency: bool, now: int) -> bool:
	var role: Dictionary = take("C2.term",[actor])
	if role.get("term")!=term_id or post!="" and take("C2.directory").holder.call(post,now).get("actor")!=actor: return false
	return _authority.permits(actor,term_id,channel,"emergency" if emergency else "file",now)

func _obtain(actor: String, term_id: int, query: Dictionary, historical: bool) -> Dictionary:
	var read: Dictionary = take("B3.order_evidence",[actor,term_id,query,historical])
	if read.is_empty(): return {}
	var source: Dictionary = take("C2.file_origin" if read.kind=="C2" else "B1.formal",[actor,term_id,read.items,historical])
	if source.is_empty(): return {}
	for key in ["handling","stance","at","received","refs"]: source[key] = read[key]
	source.reader = actor
	source.reader_term = term_id
	return source

func appointment(proof: Dictionary, request: Dictionary, caller: String) -> Dictionary:
	var identity := proof if caller=="B4" and running() and take("B2.conscious",[proof.actor]) else decision(proof,caller)
	if identity.is_empty(): return {"status":"unavailable"}
	if caller in ["C3","B4"] and request.get("op") not in ["designation","acknowledge","recognize"]: return {"status":"unavailable"}
	if caller=="A2" and take("C2.directory").seat.call(take("E2.point").at).get("actor")!=identity.actor: return {"status":"unavailable"}
	return parts["D1.appointments"].submit(identity,request)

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

func interaction_material(proof: Dictionary, method: String) -> Dictionary:
	var current := decision(proof,"C4")
	if current.is_empty(): return {}
	var ref: Dictionary = proof.get("ref",{})
	if ref.get("role") not in ["C1","C3"] or method not in ref.get("methods",[]): return {}
	return preload("interaction_choice.gd").signed_source(ref,current,ref.role,"target",take("E2.point").at,ports["B3.interaction_basis"])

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

func standing(proof: Dictionary, rule: Dictionary, caller: String) -> Dictionary:
	if not preload("../world/contract.gd").plain(rule): return {"status":"unavailable"}
	var signer := decision(proof,caller)
	if signer.is_empty(): return {"status":"unavailable"}
	signer.index = take("C2.cooperation",["current",signer.actor,signer.term,{}])
	signer.basis = take("C2.cooperation",["signature_basis",signer.actor,signer.term,{}])
	if signer.index<0 or signer.basis.is_empty(): return {"status":"unavailable"}
	return parts["D1.command"].standing(signer,rule,take("E2.point").at)

func _confirm(identity: Dictionary) -> bool:
	return not identity.is_empty() and take("C2.term",[identity.actor]).get("term")==identity.term and take("B2.conscious",[identity.actor])

func _agreement_basis(actor: String, term_id: int, handling: String, historical: bool) -> Dictionary:
	var basis := _obtain(actor,term_id,{"handling":handling},historical)
	if basis.get("stance")!="accept" or basis.get("role")!="D5" or basis.get("pledge","")=="": return {}
	var result := {}
	for field in ["actor","term","target","version","attempts","pledge","kind","role"]: 
		if basis.has(field): result[field] = basis[field]
	return result

func _file_match(actor: String, term_id: int, handling: String, file: String, post: String, at: int) -> bool:
	var read := _obtain(actor,term_id,{"handling":handling},true)
	return read.get("file")==file and read.post==post and read.stance=="accept" and read.at<=at

func _process(actor: String, term_id: int, choice: Dictionary, lookup: Callable) -> Dictionary:
	if take("C2.term",[actor]).get("term")!=term_id or not take("B2.conscious",[actor]): return {}
	var basis := _obtain(actor,term_id,choice,false)
	if basis.is_empty(): return {}
	var selected: Dictionary = lookup.call(basis.get("attempts",[]),basis.get("file",""))
	if selected.is_empty(): return {}
	var receipt := {}
	if selected.has("handover"):
		if basis.get("stance")!="accept" or selected.post!=basis.post or selected.handover!=basis.file: return {}
		receipt = {"actor":actor,"term":term_id,"at":take("E2.point").at,"file":basis.file,"handling":basis.handling}
	else:
		receipt = parts["D1.command"].endorsement(selected,basis,take("E2.point").at)
	if receipt.is_empty(): return {}
	if basis.handling!="": take("B3.accept_handling",[actor,term_id,basis.handling])
	receipt.address = selected.address
	return receipt

func _automatic(lookup: Callable) -> Array:
	var result := []
	for who in parts["D1.command"].watch():
		for refs in take("B3.material_groups",who):
			var row := _process(who[0],who[1],{"refs":refs},lookup)
			if not row.is_empty(): result.append(row)
	return result

func command():
	var policy = parts["D1.command"]
	return {"approves":policy.approves,"audit":policy.audit,"reject":policy.reject,"issuer":policy.issuer,"contact":policy.contact,
		"condition":policy.condition,"process":_process,"automatic":_automatic,"original":policy.original,
		"retraction":policy.retraction,"phase":policy.phase,"agreement_basis":_agreement_basis,"file_match":_file_match,"confirm":_confirm}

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
	return S.grant({"version":3,"fields":{"duties":{"type":TYPE_ARRAY,"writers":[],"retired":true}}},
		{"read":["identity","reservation","body_limits"],"propose":true,"receive":true})

func upgrade_action(own: Dictionary, receipt: Dictionary, signed: bool) -> Dictionary:
	var state: Dictionary = own.get("D1",{})
	for row in state.get("history",{}).values():
		if row.has("interaction") or row.get("action","").begins_with("E3.interact/"): return {}
	for group in state.get("joint",{}).get("records",{}).values():
		for choice in group.values():
			if choice.has("interaction") or choice.has("activation"): return {}
	return retained_fragments(own,receipt,signed)

func upgrade_qualification_consumer(fragments: Dictionary, proof_data: Dictionary, _authenticated: bool) -> Dictionary:
	var data = fragments.get("D1")
	if not data is Dictionary or not data.get("joint") is Dictionary or not data.get("history") is Dictionary:
		return {}
	var joint: Dictionary = data.joint
	if not joint.get("records",{}) is Dictionary:
		return {}
	for signed in data.history.values():
		if not signed is Dictionary or signed.has("appointment_basis"):
			return {}
		signed.legacy_appointment = true
	for action in joint.get("records",{}):
		var choices = joint.records[action]
		if not choices is Dictionary:
			return {}
		for actor in choices:
			var row: Dictionary = choices[actor]
			var address := JSON.stringify(["action",action,actor])
			var ref := JSON.stringify([address,row.term,row.revision])
			var signed: Dictionary = data.history.get(ref,{})
			if signed.get("actor")!=actor or signed.get("action")!=action or signed.get("at")!=row.at:
				return {}
			var command: Dictionary = joint.get("versions",{}).get(address,{})
			if command.get("request")!=[row.plan,row.permission] or command.get("term")!=row.term:
				return {}
			signed.qualification_choice = {"family":row.kind,"plan":row.plan.duplicate(true),
				"partners":row.permission.get("partners",{}).duplicate(true)}
	if fragments.has("D1.command"): fragments["D1.command"].merge({"standing":{},"uses":{}})
	fragments["D1.appointments"] = {"cases":{},"requests":{},"authorized":{},"reply":{},"waiting":[]}
	return {"fragments":fragments,"proof":proof_data}

func ready() -> String:
	parts.D1.listen()
	queue.after_settlement(parts.D1.refresh,"authorized","D5.apply")
	return ""

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	if not parts["D1.command"].reconcile_standing(point,ports["C2.cooperation"],ports["B2.conscious_at"]): return "unproven_standing"
	var office_issue: String = parts["D1.appointments"].reconcile(point)
	if office_issue!="": return office_issue
	if not parts.D1.reconcile(): return "appointment_basis"
	var qualification_issue: String = parts.D1.reconcile_qualification_work(point,ports["C2.skill_origin"],ports["E3.paid_work"],ports["D5.action_proof"],startup_mode=="history")
	if qualification_issue!="": return qualification_issue
	var state: Dictionary = _evidence_own.D1
	for key in state.history:
		var signed: Dictionary = state.history[key]
		if key!=JSON.stringify([JSON.stringify(["action",signed.action,signed.actor]),signed.term,signed.revision]): return "wrong_signer"
		var appointment := {"at":signed.at,"index":signed.index,"posts":signed.posts}
		if signed.has("appointment_basis"):
			appointment.basis = signed.appointment_basis
		elif not signed.get("legacy_appointment",false):
			return "missing_signature_term"
		if not take("C2.cooperation",["original",signed.actor,signed.term,appointment]): return "signature_term"
		if signed.has("interaction"):
			if not _field_origin(signed,point): return "field_basis"
		elif signed.has("adoption") or signed.get("qualification_choice",{}).get("family")=="interaction": return "missing_field_basis"
		if signed.action.begins_with("E3.walk/") or signed.has("walk"):
			if not signed.action.begins_with("E3.walk/") or not signed.has("walk"): return "missing_walk"
			if not _authorized_walk(signed.walk,signed.actor,signed.term,signed.walk.role,signed.at,point): return "invalid_walk_origin"
		if signed.has("vehicle_exit") or signed.has("rescue_exit"):
			var origin: Dictionary = signed.get("vehicle_exit",signed.get("rescue_exit"))
			if not _authorized_exit(origin.basis,origin.zone,signed.actor,signed.term,origin.role,signed.at,point):
				return "invalid_vehicle_exit_origin"
		if signed.has("promise") and not take("D5.action_proof",[point,{"promise":signed.promise,"at":signed.at,"actor":signed.actor,"term":signed.term,"action":signed.qualification_choice.plan.work if signed.has("tool_origin") else signed.action}]): return "missing_promise"
		if signed.duty!="":
			var duty := {"duty":signed.duty,"version":signed.duty_version,"at":signed.at,"actor":signed.actor,"term":signed.term,"posts":signed.posts}
			if signed.has("duty_reference"): duty.reference = signed.duty_reference
			if not take("D5.action_proof",[point,duty]): return "duty_version"
	var transfers: Dictionary = take("E2.handoff_receipts",[point])
	if transfers.has("error"): return transfers.error
	for exchange in transfers.exchanges:
		var payment: Dictionary = state.attempts.get(exchange,{})
		if payment.get("effect")!=transfers.exchanges[exchange] or not payment.get("scope",{}).get("qualification_use",{}).has("exchange_from"):
			return "unpaid_exchange"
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
			if row.get("activation")!=signature.get("activation"): return "changed_activation"
			if row.get("interaction")!=signature.get("interaction") or row.has("interaction") and row.interaction.get("start")!=row.start: return "changed_selection"
			if row.has("interaction") and (row.get("root_plan",row.plan)!=signature.qualification_choice.plan or row.at!=signature.at): return "changed_root"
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
		if ref.get("qualification_use",{}).get("method",{}).get("family")=="rescue" or (not ref.has("qualification_use") and ref.action.begins_with("rescue/")):
			var span: Dictionary = transfers.transports.get(key,{})
			if not span.is_empty() and (span.work!=ref.action or span.step!=ref.step or span.start<ref.began or span.through>ref.until):
				return "transport_payment"
			var durations := {}
			for item in ref.items.values():
				if item.unit=="us": durations[item.actor] = item.amount
			query.transport = {"start":ref.began,"until":ref.until,"durations":durations,"span":span}
		if not take("E3.action_proof",[point,query]): return "orphan_expense"
	var totals := {}
	var closed := []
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
			if key.begins_with("interaction/"):
				if result.effect.is_empty():
					if not result.actual.is_empty(): return "unconfirmed_control"
				else:
					var event: Dictionary = result.participation
					var query := {"expense":key,"id":ref.action,"effect":result.effect,"step":ref.step,"start":ref.began,
						"end":result.at,"result":event.result,"operator":event.operator,"actual":result.actual,"revisions":ref.signature_revisions,"physical":ref.physical,
						"signers":ref.signers,"plan":ref.qualification_use.plan}
					for actor in result.actual:
						for unit in result.actual[actor]:
							if result.actual[actor][unit]!=0 and not ref.items.has(JSON.stringify([ref.action,actor,ref.signers.get(actor),unit])): return "unquoted_input"
					closed.append(key)
					if not take("E2.operation_proof",[point,query]): return "control_payment"
			elif paid>0 or not result.effect.is_empty():
				var original := {"effect":result.effect,"attempt":key,"charge":paid}
				var use_data: Dictionary = ref.get("qualification_use",{})
				if use_data.has("exchange_from"):
					var elapsed: int = result.at-ref.began
					var expected := {}
					for actor in use_data.exchange_from.team+use_data.plan.team:
						expected[actor] = {"us":elapsed}
					if result.actual!=expected: return "exchange_payment"
					original.exchange = {"old":use_data.exchange_from.team,"new":use_data.plan.team,"work":ref.action,
						"patient":use_data.plan.patient,"method":use_data.method.method,"step":ref.step,"from":ref.began,"to":result.at}
				if not take("E2.action_proof",[point,original]): return "unconfirmed_input"
			for item in ref.items.values():
				var amount = result.actual.get(item.actor,{}).get(item.unit,0)
				if amount<0 or amount>item.amount: return "expense_quantity"
				totals[item.key] = totals.get(item.key,0)+amount
		elif not result is int or result>point.at: return "trigger_cut"
	if not take("E2.operation_proof",[point,{"closed":closed}]): return "unpaid_control"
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
		"D2":
			if request.has("adoptions"):
				var authorized := {}
				for signed in state.history.values():
					if not signed.has("adoption"): continue
					var key := JSON.stringify([signed.action,signed.actor,signed.term,signed.revision])
					authorized[key] = {"at":signed.adoption.at,"seq":signed.adoption.seq}
				return authorized==request.adoptions
			if request.has("allocated"):
				var ref: Dictionary = state.pending.get(request.expense,{})
				if ref.get("action")!=request.id or ref.step!=request.step or ref.get("physical")!=request.allocated or ref.began!=request.from: return false
				var quoted := {}
				for item in ref.items.values(): quoted.get_or_add(item.actor,{})[item.unit] = item.amount
				return request.needs==quoted
			var order: Dictionary = request.order
			var row: Dictionary
			var plan: Dictionary
			if order.has("issued"):
				var key := JSON.stringify([JSON.stringify(["action",order.source,order.actor]),order.term,order.revision])
				row = state.history.get(key,{})
				if row.get("qualification_choice",{}).get("family")!="tool" or row.at>order.issued: return false
				plan = row.qualification_choice.plan
			else:
				row = state.joint.records.get(order.source,{}).get(order.actor,{})
				if row.get("kind")!="tool" or row.revision!=order.revision: return false
				plan = row.plan
			if plan.slot!=order.slot: return false
			return order.until<=row.until and order.reference==plan.reservation and order.tool.work==plan.work and order.tool.revision==plan.root_revision and order.tool.step==plan.index and order.tool.model==plan.model and order.tool.function==plan.function
		"B1": return state.attempts.get("send/"+request.key)==request.attempt
		"E3":
			if request.has("field"): return _field_work(state,request)
			if request.has("signal_wait"):
				var item: Dictionary = request.signal_wait
				var row: Dictionary = state.joint.records.get(item.id,{}).get(item.actor,{})
				if row.get("term")!=item.term or row.plan!=item.plan or row.kind!=item.kind: return false
				if request.has("began"):
					var held: Dictionary = state.pending.get(item.key,{})
					if held.get("action")!=item.id or held.step!=item.payload.step or held.began!=request.began or held.get("purpose")!="signal": return false
					if held.signers!={item.actor:item.term} or held.items.size()!=1: return false
					var use: Dictionary = held.items.values().front()
					if use.actor!=item.actor or use.unit!="us" or use.amount!=request.duration or use.revision!=row.revision: return false
				for index in row.permission.after.size():
					if JSON.stringify([item.id,item.actor,item.term,row.revision,index])!=item.key: continue
					return row.permission.after[index]==item.payload and row.get("triggers",{}).get(index)==item.basis
				return false
			if request.has("preparation"):
				return _preparation_charge(state,request)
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
				if row.get("term")!=request.term or row.role!=ref.get("role"): return false
				if request.get("approach",false):
					if row.kind!="interaction" or not preload("consent.gd")._signed_segment(row,{"family":"walk"},request.plan): return false
				elif row.kind!="walk" or row.plan!=request.plan: return false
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
			if request.get("approach",false): return entry.get("segment")=="approach" and entry.signers=={request.actor:request.term}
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
			var operation_basis: Dictionary = ref.get("rear_basis",{}) if stage_id==0 else grant.get("bases",{})
			if operation_basis.has(actor):
				query.basis = operation_basis[actor]
			elif not row.get("legacy_appointment",false):
				return false
			if actor==grant.actor:
				if grant.term!=sig[0]: return false
				query.merge({"person":grant.person,"item":grant.item,"operator":grant.operator,"post":grant.post})
				if take("C2.cooperation",["rear_original",actor,sig[0],query])!=true: return false
			elif not take("C2.cooperation",["original",actor,sig[0],query]): return false
	return true

func _preparation_charge(state: Dictionary, request: Dictionary) -> bool:
	var payment: Dictionary = request.preparation
	var result: Dictionary = state.attempts.get(payment.expense,{})
	var scope: Dictionary = state.pending.get(payment.expense,{}) if request.pending else result.get("scope",{})
	if scope.get("action")!=request.id or scope.get("step")!=request.index or scope.get("began")!=payment.start:
		return false
	if scope.get("qualification_use",{}).get("method")!=request.method or not scope.signers.has(request.actor):
		return false
	if not request.pending:
		return result.at<=request.through and result.actual.get(request.actor,{}).get("us",0)>=payment.us
	for item in scope.items.values():
		if item.actor==request.actor and item.unit=="us":
			return item.amount>=payment.us
	return false

func _expense_origin(state: Dictionary, ref: Dictionary, point: Dictionary) -> bool:
	if ref.get("began",point.at+1)>point.at or not ref.has_all(["signers","items","step","attempt","action"]): return false
	if ref.has("qualification_use") and not _expense_allocations(ref,point): return false
	for tag in ref.items:
		var item: Dictionary = ref.items[tag]
		if tag!=item.key: return false
		var term = ref.signers.get(item.actor)
		var key := JSON.stringify([JSON.stringify(["action",ref.action,item.actor]),term,item.revision])
		var signed: Dictionary = state.history.get(key,{})
		if signed.is_empty() or signed.at>ref.began or signed.until<ref.began: return false
		var cap = signed.limits.get(item.unit,9223372036854775807)
		if item.key!=JSON.stringify([ref.action,item.actor,term,item.unit]) or item.limit!=min(cap,signed.get("interaction",{}).get("limits",{}).get(item.unit,cap)): return false
		if item.amount<0 or item.amount>item.limit: return false
	return true

func _expense_allocations(ref: Dictionary, point: Dictionary) -> bool:
	if not ref.get("allocations") is Array:
		return false
	var method: Dictionary = ref.qualification_use.method
	var lookup: Callable = take("G6.method_terms")
	var terms: Dictionary = preload("interaction_choice.gd").terms(lookup,method.family,ref.qualification_use.plan,ref.step) if method.family=="interaction" else lookup.call(method.family,method.model,method.method)
	if terms.get("scope")!=method or ref.step<0 or ref.step>=terms.steps.size():
		return false
	var plan: Dictionary = ref.qualification_use.plan
	var old: Dictionary = ref.qualification_use.get("exchange_from",{})
	if _evidence_own.D1.pending.has(ref.attempt):
		var work: Dictionary = take("E3.paid_work",[point,ref.attempt,ref.action,ref.step])
		if not _matches_paid_work(work,method,plan,old): return false
	var resources := preload("consent.gd").resources_for(plan,terms.steps[ref.step])
	if method.family=="interaction":
		if not ref.has("physical"): return false
		resources.append_array(ref.physical)
	if method.family=="interaction" or ref.get("segment")=="approach":
		for actor in plan.team:
			var signature := JSON.stringify([JSON.stringify(["action",ref.action,actor]),ref.signers[actor],ref.signature_revisions[actor]])
			var adoption: Dictionary = _evidence_own.D1.history.get(signature,{}).get("adoption",{})
			if adoption.is_empty() or adoption.at>ref.began or adoption.seq>ref.began_seq: return false
	if not ref.get("began_seq") is int or ref.began_seq>point.seq:
		return false
	var claims := {}
	if not old.is_empty():
		if method.family not in ["rescue","interaction"] or old.get("patient")!=plan.get("patient") or old.get("method")!=plan.method:
			return false
		if method.family=="interaction" and old.get("handover")!=plan.team: return false
		for actor in old.get("team",[]): claims[actor] = [plan.get("patient",old.get("subject",""))]
	for actor in plan.team: claims[actor] = resources
	if claims.size()!=ref.signers.size() or not ref.signers.has_all(claims.keys()):
		return false
	var origin: Dictionary = ref.get("assignment_origin",{})
	if not origin.get("duty") is Dictionary or not origin.get("appointment") is int or origin.duty.get("seq")!=ref.began_seq:
		return false
	var checked := {}
	for allocation in ref.allocations:
		if not allocation is Dictionary or not allocation.has_all(["duty","version","reference","actor","holder","term","post","index","basis","resource","use","work","until"]):
			return false
		if allocation.work!=ref.action or allocation.reference.get("at")!=ref.began or allocation.use!=method.method or allocation.until<=ref.until:
			return false
		if not claims.has(allocation.actor) or allocation.resource not in claims[allocation.actor]:
			return false
		var key := [allocation.actor,allocation.resource,allocation.duty]
		if checked.has(key) or allocation.basis.get("seq")!=ref.began_seq or allocation.reference!=origin.duty or allocation.basis.get("through")!=origin.appointment:
			return false
		checked[key] = true
		var authority := {"at":ref.began,"index":allocation.index,"basis":allocation.basis,"post":allocation.post}
		if not take("C2.cooperation",["original",allocation.holder,allocation.term,authority]):
			return false
		var query := {"duty":allocation.duty,"at":ref.began,"reference":allocation.reference,"allocation":allocation}
		if not take("D5.action_proof",[point,query]):
			return false
	var request := {"at":ref.began,"reference":origin.duty,"appointment":origin.appointment,
		"work":ref.action,"use":method.method,"resource_claims":claims,"evidence":checked}
	return take("D5.action_proof",[point,request])

static func _matches_paid_work(work: Dictionary, method: Dictionary, plan: Dictionary, old: Dictionary) -> bool:
	if work.get("family")!=method.family:
		return false
	if work.has("motion"):
		var motion: Dictionary = work.motion
		return motion.actor==plan.get("actor") and motion.method==plan.get("method") \
			and motion.team.size()==plan.team.size() and motion.team.all(func(actor): return actor in plan.team)
	return work.get("plan")==plan and work.get("exchange_from",{})==old

func letter_scope(document: String, actor: String, term_id: int, post: String) -> bool:
	return running() and parts["D1.appointments"].permitted(document,actor,term_id,post)

func performed(cut: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary() or take("E2.point")!=cut: return {"error":"unsettled_payments"}
	return parts.D1.performed()

# Historical decisions never request a live packet or renew an appointment.
func _field_origin(signed: Dictionary,point: Dictionary) -> bool:
	var selection: Dictionary = signed.interaction
	var plan: Dictionary = selection.get("opening",signed.qualification_choice.plan)
	if not selection.has_all(["basis","view","approach","sides","limits"]) or selection.sides!=plan.sides or selection.limits!=plan.get("limits",{}): return false
	var source: Dictionary = selection.basis
	if source.get("label")!=plan.label or source.get("model")!=plan.model or source.get("subject")!=plan.subject: return false
	var query := {"actor":signed.actor,"term":signed.term,"at":signed.at,"material":source,"view":selection.view}
	if not take("B3.action_proof",[point,query]): return false
	var leg: Dictionary = selection.approach
	if not leg.is_empty() and _route_at(leg.route,signed.at,point)!=leg.path: return false
	if selection.has("invitation"):
		var ref: Dictionary = selection.invitation
		var invitation: Dictionary = take("B3.interaction_basis",[ref,signed.at,point])
		if ref.actor!=signed.actor or ref.term!=signed.term or invitation.is_empty(): return false
		var valid := false
		for issuer in _evidence_own.D1.history.values():
			if issuer.actor!=invitation.author or issuer.action!=signed.action or issuer.at>invitation.sent_at or issuer.until<signed.at: continue
			if issuer.get("qualification_choice",{}).get("family")!="interaction": continue
			var original: Dictionary = issuer.qualification_choice.plan
			if original.actor!=issuer.actor or not preload("consent.gd").invitation_matches(original,plan): continue
			if invitation.text==preload("interaction_choice.gd").text(signed.action,original,signed.actor):
				valid = true
				break
		if not valid: return false
	elif signed.qualification_choice.family=="interaction" and (signed.actor!=plan.actor or not signed.action.begins_with("E3.interact/") or JSON.parse_string(signed.action.trim_prefix("E3.interact/"))[0]!=signed.actor):
		var key := JSON.stringify([JSON.stringify(["action",signed.action,signed.actor]),signed.term,signed.get("prior_issuer",-1)])
		var issuer: Dictionary = _evidence_own.D1.history.get(key,{}).get("qualification_choice",{}).get("plan",{})
		if issuer.get("actor")!=signed.actor or issuer.get("handover")!=plan.team or not preload("consent.gd").invitation_matches(issuer,plan): return false
	if signed.has("activation"):
		var terms := preload("interaction_choice.gd").terms(take("G6.method_terms"),"interaction",plan)
		if not plan.has("then") or terms.is_empty(): return false
		var found := false
		for paid in _evidence_own.D1.attempts.values():
			if not paid is Dictionary or paid.get("effect")!=signed.activation: continue
			if paid.get("participation",{}).get("result")!="completed": continue
			var ref: Dictionary = paid.scope
			if ref.action==signed.action and ref.step==terms.steps.size()-1 and ref.qualification_use.plan==plan and ref.signature_revisions.get(signed.actor)==signed.revision and ref.signers.get(signed.actor)==signed.term: found = true
		if not found: return false
	if signed.has("search_start"):
		if selection.search==null or signed.search_start.at<signed.at or signed.search_start.at>point.at or signed.search_start.seq>point.seq: return false
		var items: Array = signed.get("previous",[]).duplicate()
		if signed.has("bound"): items.append(signed.bound)
		var previous: int = signed.search_start.at
		var after: int = selection.start
		for entry in items:
			var request: Dictionary = entry.query
			if request.get("after")!=after: return false
			after = entry.view.revision
			if request.actor!=signed.actor or request.term!=signed.term or request.use!="later" or request.arrived!=signed.search_start.at or request.get("arrival_seq")!=signed.search_start.seq: return false
			if entry.at<previous or entry.at>signed.until or request.area!=selection.search or request.label!=plan.label: return false
			if not take("B3.action_proof",[point,{"actor":signed.actor,"term":signed.term,"material":request,"view":entry.view,"at":entry.at}]): return false
			previous = entry.view.until
	elif signed.has("bound") or signed.has("previous"): return false
	if not signed.has("adoption"): return true
	var adopted: Dictionary = signed.adoption
	if adopted.action!=signed.action or adopted.actor!=signed.actor or adopted.term!=signed.term or adopted.revision!=signed.revision: return false
	if adopted.at<signed.at or adopted.at>signed.until or adopted.seq>point.seq: return false
	var sources := [source]
	if selection.has("invitation"): sources.append(selection.invitation)
	if not leg.is_empty(): sources.append(leg.route)
	if signed.has("walk"): sources.append(signed.walk.route)
	return take("B3.action_proof",[point,{"actor":signed.actor,"term":signed.term,"sources":sources,"at":adopted.at,"packets":adopted.packets}])

func _field_work(state: Dictionary,request: Dictionary) -> bool:
	var rows: Dictionary = state.joint.records.get(request.field,{})
	var plan: Dictionary = request.plan
	var issuer: Dictionary = rows.get(plan.actor,{})
	if issuer.get("plan")!=plan and issuer.has("retaining"): issuer = issuer.retaining
	if not issuer.has("interaction"): return false
	if request.child:
		if issuer.interaction.get("opening")!=plan or issuer.interaction.during!=request.during: return false
	elif issuer.plan!=plan: return false
	for actor in request.signatures:
		var signature: Array = request.signatures[actor]
		var key := JSON.stringify([JSON.stringify(["action",request.field,actor]),signature[0],signature[1]])
		var signed: Dictionary = state.history.get(key,{})
		if not signed.has("adoption") or signed.interaction.get("opening",signed.qualification_choice.plan)!=plan: return false
	return request.signatures.is_empty() or request.signatures.size()==plan.team.size() and request.signatures.has_all(plan.team)

