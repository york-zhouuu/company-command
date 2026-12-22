extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E3","opening_guard":true,"after":["B1","H3","E4"],
		"needs":["E2.action_proof","D1.action_proof","B1.action_proof","B3.action_proof","D2.action_proof","B1.action_send","B3.action_view","E2.read",{"name":"D1.agreement","version":2},"G6.method_terms","D1.action_cost","D1.personal",{"name":"D1.work","version":2},"D1.decision",{"name":"D2.media","version":3},{"name":"D2.movement","version":3},{"name":"D2.resources","version":2},{"name":"D2.assistance","version":3},"E4.position","E4.vehicle","E4.motion","B2.profile","B2.register","C2.actors","C2.people","C2.files","E5.medical","E5.endpoint","E5.profiles","E5.fieldwork","H3.hosts","H3.profiles","H3.constraints","H3.fieldwork","H4.care","H2.constraints","G3.basis","G3.vehicle_limits","G3.carried","G3.sweep","G3.reach","G6.channels"],
		"schema":schema,
		"import_prior":import_prior,
		"give":{"action_proof":[["D1","B3","D2","B2"],action_proof,1,true],"action_stage":[["D1"],action_stage],"action_status":[["C1","C3"],action_status,1,true],"changed":[["D1"],decision_changed,2],
			"feedback":[["B2"],feedback],
			"reading":[["B3"],reading,2],"media":[["C2"],file_access,2],
			"focus":[["C1","C3"],focus,1,true],
			"rescue":[["C1","C3"],rescue,2,true],
			"equipment":[["C1","C3"],equipment,2,true],
			"curves":[["G3"],curves],
			"vehicle_inputs":[["E5"],vehicle_inputs],
			"vehicle":[["C1","C3"],vehicle,2,true]}}

const Occupancy = preload("occupancy.gd")
var movement = Occupancy.new()
var _reading = preload("reading_work.gd").new()
var _focus = preload("observation.gd").new()
var _book = preload("../runtime/credentials.gd").new()

func mount(content: Dictionary) -> String:
	var follow = preload("followups.gd").new()
	parts["E3.followups"] = follow
	follow.cost = take("D1.action_cost")
	follow.stage_for = action_stage
	follow.install(take("E2.read",[{}]),queue,take("D1.work"),take("D2.resources",["signal"]),take("G6.method_terms"),ports["B3.action_view"],ports["G3.reach"])
	parts.E3 = movement
	queue.before_observation(movement)
	movement.bind(take("E2.read",[{}]),queue.bind("E3",movement))
	var methods: Dictionary = content.get("modules",{}).get("E3",{}).get("methods",{})
	movement.cost = take("D1.action_cost")
	var error: String = movement.configure(methods,take("D1.agreement"),take("D2.movement",[movement.movement_released,movement.resource_changed]))
	if error != "": return error
	parts["E3.attention"] = _focus
	_focus.bind(take("E2.read",[{}]),queue.bind("E3.attention",_focus))
	_focus.configure(ports["B2.profile"])
	parts["E3.reading"] = _reading
	error = _configure_reading(_reading,"B3")
	if error != "": return error
	if supplied.has("E3.media"):
		parts["E3.media"] = preload("reading_work.gd").new()
		error = _configure_reading(parts["E3.media"],"C2")
		if error != "": return error
	var falling = preload("falling.gd").new()
	parts["E3.gravity"] = falling
	var profiles: Dictionary = take("E5.profiles")
	profiles.merge(take("H3.profiles"))
	var hosts: Dictionary = take("H3.hosts")
	var ids: Array = take("C2.actors").keys() + profiles.keys() + hosts.keys()
	falling.install(queue,take("E2.read",[{"ids":ids}]),ports["G3.sweep"],take("C2.people"),profiles)
	falling.vehicle_parts(hosts,ports["G3.carried"])
	var care = preload("rescue.gd").new()
	parts["E3.rescue"] = care
	care.available = take("E5.medical").available
	care.view = ports["B3.action_view"]
	care.cost = take("D1.action_cost")
	care.install(take("E2.read",[{}]),queue,take("C2.people").medical,ports["H4.care"],take("E5.medical").supply,
		take("D1.work"),take("D2.assistance"),_constraints,ports["G3.reach"])
	_install_work("E3.equipment",take("E5.fieldwork"),Callable())
	_install_work("E3.vehicle",take("H3.fieldwork"),take("E4.vehicle"))
	return ""

func _install_work(key: String, purpose: Dictionary, path: Callable) -> void:
	var job = preload("equipment_work.gd").new()
	parts[key] = job
	job.physical = take("E5.fieldwork").physical
	job.view = ports["B3.action_view"]
	job.cost = take("D1.action_cost")
	job.install(take("E2.read",[{}]),queue,take("D1.work"),take("D2.resources",[key]),purpose,ports["E4.position"],path)

func ready() -> String:
	var lookup: Callable = take("G6.method_terms")
	for name in take("C2.people").medical.methods:
		var terms: Dictionary = lookup.call("rescue","",name)
		if terms.get("version")!=take("C2.people").medical.version: return "E3/method_revision"
	var passage = take("E4.motion")
	movement.bind_motion(passage,ports["G3.basis"],_constraints)
	parts["E3.rescue"].bind_motion(passage)
	queue.after_settlement(collect_actions,"actions","D1.authorized")
	return ""

func collect_actions(cut: Dictionary, serial: int) -> String:
	var issue: String = movement.continue_joint(cut,serial)
	if issue!="": return issue
	for key in ["E3.equipment","E3.vehicle","E3.rescue"]: parts[key].collect(cut)
	var sends: Array = parts["E3.followups"].collect(cut,serial)
	var result: Dictionary = take("B1.action_send",[cut,serial,sends,parts["E3.followups"].withdrawals])
	parts["E3.followups"].acknowledge(result.receipts)
	return result.error

func _constraints(actor: String) -> Dictionary:
	var contact: Dictionary = take("G3.vehicle_limits",[actor])
	if contact.has("error"): return contact
	var hull: Dictionary = take("H3.constraints",[actor])
	if hull.has("error"): return hull
	return {"trapped":hull.trapped,"normals":take("H2.constraints",[actor])+hull.normals+contact.normals}

func feedback():
	return movement.feedback

func _configure_reading(worker, owner: String) -> String:
	return worker.configure(owner,take("E2.read",[{}]),queue,take("D2.media",[owner]),ports["B2.register"],
		take("C2.files"),take("D1.personal"),take("E5.endpoint"),take("G6.channels"))

func file_access() -> Dictionary:
	return parts["E3.media"].file_access()

func reading() -> Dictionary:
	return {"read_close":_reading.read_close,"accessible":_reading.accessible,"cancel":_reading.cancel,"quote":_reading.quote,"submit":_reading.submit,
		"bind_permits":_reading.bind_permits,"take_results":_reading.take_results}

func action_status(proof: Dictionary, caller: String) -> Callable:
	var current: Callable = ports["D1.decision"].bind(proof.duplicate(true),caller)
	var permit = _book.issue("E3",caller,1,current.call(),["action_status"],current)
	if permit==null: return Callable()
	return parts["E3.followups"].personal.bind(caller,permit)

func focus(proof: Dictionary,caller: String) -> Callable:
	var current: Callable = ports["D1.decision"].bind(proof.duplicate(true),caller)
	var grant: Dictionary = current.call()
	var permit = _book.issue("E3",caller,1,grant,["attention"],current)
	if permit == null: return Callable()
	return _direct.bind(permit)

func _direct(id: String,intent: Dictionary,previous_revision: int,permit) -> Dictionary:
	if not permit.current(): return {"status":"obsolete"}
	return _focus.direct(permit.scope.actor,id,intent,previous_revision)

func rescue(proof: Dictionary,caller: String) -> Callable:
	return parts["E3.rescue"].input_for(proof,caller)

func equipment(proof: Dictionary,caller: String) -> Callable:
	return parts["E3.equipment"].input_for(proof,caller)

func curves(cut: Dictionary,through: int,vehicles_only := false) -> Dictionary:
	if cut.run!=run or through<=cut.at: return {"error":"expired_motion"}
	var paths := {}
	for owner in ["E3","E3.vehicle","E3.rescue","E3.gravity"]:
		if vehicles_only and owner not in ["E3.vehicle","E3.gravity"]: continue
		var worker = movement if owner=="E3" else parts[owner]
		for job in queue.pending(owner).values():
			if not job.continuous: continue
			var falling: bool = vehicles_only and owner=="E3.gravity"
			var segment: Dictionary = worker.host_curve(job,cut.at,through) if falling else worker.physical_paths(job)
			if falling and segment.is_empty(): continue
			if segment.is_empty(): return {"error":"missing_motion/"+owner}
			for id in segment:
				var path: Array = segment[id]
				if path.is_empty() or path.front().at>cut.at or path.back().at<through: return {"error":"short_motion/"+owner}
				if paths.has(id) and paths[id]!=path: return {"error":"competing_motion"}
				paths[id] = path
	return {"paths":paths}

func vehicle_inputs(id: String,revision: int,index: int,key: String,cut: Dictionary) -> Dictionary:
	if not parts.has("E3.vehicle"): return {}
	return parts["E3.vehicle"].inputs(id,revision,index,key,cut)

func vehicle(proof: Dictionary,caller: String) -> Callable:
	return parts["E3.vehicle"].input_for(proof,caller)

func proof(saved: Dictionary) -> Dictionary:
	for key in ["E3","E3.vehicle","E3.equipment","E3.gravity","E3.rescue"]:
		for job in queue.pending(key).values():
			var expected: bool = key=="E3.gravity" or (key=="E3" and not job.data.get("wait_expiry",false))
			if key=="E3.vehicle" or key=="E3.rescue": expected = parts[key].requires_movement(job)
			if job.continuous!=expected or job.data.has("paths")!=(expected and key in ["E3.vehicle","E3.rescue"]): return {"error":"motion_type/"+key}
			if expected and not parts[key].reservation_valid(job): return {"error":"motion_evidence/"+key}
			if key=="E3": continue
			if key == "E3.rescue":
				if saved[key].actions.get(job.data.id,{}).get("ticket")!=job.id: return {"error":"rescue_ticket"}
			elif key == "E3.gravity":
				if saved[key].get(job.data.actor)!=job.id: return {"error":"gravity_ticket"}
			else:
				var work: Dictionary = saved[key].jobs.get(job.data.job,{})
				if work.get("status")!="working" or work.ticket.id!=job.id: return {"error":"execution_ticket"}
	var reading := []
	for row in saved["E3.reading"].work.values():
		reading.append({"actor":row.actor,"term":row.term,"id":row.id})
	return {"reading":reading}

func close() -> void:
	_book.close()
	super.close()

func schema() -> Dictionary:
	var fields: Dictionary = Occupancy.declaration()
	fields.fields.carriers = {"type":TYPE_ARRAY}
	fields.fields.attention = {"type":TYPE_DICTIONARY}
	return S.grant(fields,{"read":S.SPACE+S.LIMITS+["identity","capacity","reservation","hull","mass","carriers","stock","mobility","attention"],
		"write":["placement","pose","carriers","attention"],"propose":true,"receive":true,"issue":true,"emit":S.SIGNALS,"partition":true,
		"deliver":["D3","C2","D4","H3","E3","H4","E5"],"relations":["occupant"],"contact_source":true,"motion_receipts":true,"spatial_writes":true})

func import_prior(saved: Dictionary, _versions: Dictionary, _storage) -> Dictionary:
	for id in ["E3","E5"]:
		var name: String = id+".material"
		if not saved.owners.has(name): continue
		if saved.owners[name]!=preload("structural_contact.gd").record(id): return {}
		saved.owners.erase(name)
	if not saved.owners.has("E3.vehicle"):
		if saved.owners.get("H3",{}).get("role")!="H3": return {}
		saved.approved_empty.append("E3.vehicle")
	return saved

func collect() -> void:
	movement.collect()

func decision_changed(id: String) -> void:
	if id.begins_with("joint/") or id.begins_with("reserve/") or id.begins_with("transfer/") or id.begins_with("return/"): movement.joint_changed(id)

func restore_parts() -> String:
	var version: int = previous.get("E3",{}).get("version",1)
	if version>4: return "unsupported_movement"
	var sources := {"E3.equipment":"E5","E3.rescue":"H4","E3.gravity":"H4","E3.reading":"B3"}
	if version<4 and not previous.has("E3.followups"):
		if not queue.matches_work("E3.followups",{}): return "legacy_followups"
		restore_defaults(["E3.followups"])
	for key in _empty_evidence:
		if previous.has(key) or sources.get(key)!=_empty_evidence[key] or not queue.matches_work(key,{}):
			return "unproven_empty/"+key
		restore_defaults([key])
	return super.restore_parts()

func opening_empty(key: String, data: Dictionary) -> bool:
	if key=="E3":
		return data.get("serial")==0 and data.get("suspended")=={} and data.get("claims",{}).is_empty() and data.get("progress",{}).is_empty() and data.get("feedback")==movement.feedback.capture()
	if key in ["E3.equipment","E3.vehicle"] and data.get("version") in [1,2,3]: return data.get("jobs")=={}
	if key=="E3.rescue": return data.get("version") in [1,2] and data.get("actions")=={} and data.get("serial")==0 and data.get("releases")=={}
	if key=="E3.reading" and not data.has("terminal"):
		var empty: Dictionary = parts[key].capture()
		empty.erase("terminal")
		return empty==data
	return super.opening_empty(key,data)

func action_stage(id: String, actor: String) -> Dictionary:
	if id.begins_with("joint/"): return {"step":0,"support":false}
	var route: String = id.get_slice("/",0)
	var owner := "E3.rescue" if route=="rescue" else route
	if owner not in ["E3.rescue","E3.equipment","E3.vehicle"]: return {}
	return parts[owner].action_stage(id.substr(route.length()+1),actor)

func _expense_refs() -> Dictionary:
	var refs := {}
	for owner in ["E3.vehicle","E3.equipment","E3.rescue"]:
		var state: Dictionary = _evidence_own[owner]
		var jobs: Dictionary = state.actions if owner=="E3.rescue" else state.jobs
		for id in jobs:
			var job: Dictionary = jobs[id]
			var active: bool = job.status in ["working","holding","exchanging"]
			if job.has("expense")!=active: return {"error":"missing_payment/"+owner}
			if not active: continue
			if refs.has(job.expense): return {"error":"reused_payment"}
			refs[job.expense] = {"id":("rescue" if owner=="E3.rescue" else owner)+"/"+id,"index":job.index}
	for ticket in queue.pending("E3").values():
		if not ticket.continuous: continue
		var key: String = ticket.data.get("expense","")
		if key=="" or refs.has(key): return {"error":"movement_payment"}
		refs[key] = {"id":ticket.id,"index":0}
	for key in _evidence_own["E3.followups"].gestures:
		var job: Dictionary = _evidence_own["E3.followups"].gestures[key]
		if refs.has(key): return {"error":"signal_payment"}
		refs[key] = {"id":job.item.id,"index":job.item.payload.step}
	return refs

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if not at_evidence(point): return false
	match caller:
		"D1":
			return _expense_refs().get(request.attempt)=={"id":request.id,"index":request.index}
		"B2": return preload("personal_feedback.gd").proves(_evidence_own.E3.feedback,request)
		"B3":
			var state: Dictionary = _evidence_own["E3.reading"]
			if state.terminal.has(request.id): return state.terminal[request.id]==[request.actor,request.term,request.epoch]
			var reading: Dictionary = state.work.get(request.id,{})
			return reading.get("actor")==request.actor and reading.term==request.term and request.epoch==1
		"D2":
			if request.has("use"):
				var origin := "E3.media" if request.use=="C2" else "E3.reading"
				if not _evidence_own.has(origin): return request.resources.is_empty()
				return _evidence_own[origin].media.resources==request.resources
			if request.has("action"):
				var task: Dictionary = _evidence_own["E3.rescue"].actions.get(request.action.trim_prefix("rescue/"),{})
				return task.get("reservation")==request.id and task.patient==request.actor and task.plan.slot==request.slot and task.index==request.step and task.revision==request.version and task.spent.get(task.index,[])==request.paid
			for claim in _evidence_own.E3.claims.values():
				if claim.id==request.id: return claim.actor==request.actor and claim.slot==request.slot
	return false

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	if not movement.same_boundary(): return "motion_agreement"
	var result := _finished(point)
	if result!="": return result
	var refs := _expense_refs()
	if refs.has("error"): return refs.error
	for key in refs:
		if not take("D1.action_proof",[point,{"expense":key,"id":refs[key].id,"index":refs[key].index}]): return "unmatched_expense"
	var state: Dictionary = _evidence_own["E3.followups"]
	for key in state.processed:
		var value = state.processed[key]
		if not value is Dictionary: continue
		var request := {"key":key}
		if value.has("attempt"): request.attempt = value.attempt
		else: request.failure = value
		if not take("B1.action_proof",[point,request]): return "message_acknowledgement"
	for address in state.notices:
		if not state.subscriptions.has(address): return "missing_subscription"
		var sub: Dictionary = state.subscriptions[address]
		for item in state.notices[address].values():
			if not item.has("revision"): continue
			var basis := {"actor":sub.actor,"term":sub.term,"ref":item.source,"revision":item.revision,"action":sub.id,"version":item.version}
			if not take("B3.action_proof",[point,basis]): return "unmatched_notice"
	for id in _evidence_own["E3.rescue"].actions:
		var action: Dictionary = _evidence_own["E3.rescue"].actions[id]
		if action.has("seat"):
			var basis: Dictionary = action.get("seat_basis",{})
			if not basis.has_all(["effect","until"]): return "missing_seat_issue"
			var grant := {"token":action.seat,"holder":action.patient,"until":basis.until,
				"assistance":{"id":"rescue/"+id,"version":action.revision,"step":action.index,"team":action.team}}
			if not take("D2.action_proof",[point,{"effect":basis.effect,"slot":action.plan.slot,"grant":grant}]): return "seat_history"
		if action.has("reservation"):
			var request := {"id":action.reservation,"actor":action.patient,"slot":action.plan.slot,"action":"rescue/"+id}
			if not take("D2.action_proof",[point,request]): return "unmatched_seat"
	return ""

func _finished(point: Dictionary) -> String:
	for owner in ["E3.vehicle","E3.equipment","E3.rescue"]:
		var state: Dictionary = _evidence_own[owner]
		var jobs: Dictionary = state.actions if owner=="E3.rescue" else state.jobs
		for id in jobs:
			var job: Dictionary = jobs[id]
			var work: String = ("rescue" if owner=="E3.rescue" else owner)+"/"+id
			var total := 0
			var seen := {}
			for item in job.log:
				if not item is Dictionary or not item.has("effect") or seen.has(item.effect): return "work_effect"
				seen[item.effect] = true
				var query := {"effect":item.effect,"work":work}
				if owner=="E3.rescue":
					query.merge({"team":item.team,"step":item.index,"owner":"H4"})
				else:
					query.merge({"charge":item.charge,"step":item.step,"owner":"E5" if owner=="E3.equipment" else "H3"})
					total += item.charge
				if not take("E2.action_proof",[point,query]): return "work_effect/"+work
			if owner=="E3.rescue":
				var steps: Array = take("C2.people").medical.methods[job.method].steps
				for index in job.spent:
					if not index is int or index<0 or index>=steps.size(): return "payment_step"
					var step: Dictionary = steps[index]
					if step.get("cost",0)<=0: return "unexpected_payment"
					var payment := {"effect":job.spent[index],"step":index,"work":work,"owner":"E5",
						"method":job.method,"charge":step.cost,"purpose":step.tool,
						"phase":"open" if step.get("charge","finish")=="start" else "perform"}
					if not take("E2.action_proof",[point,payment]): return "unpaid_tool"
			elif total!=job.spent: return "work_total"
			for effect in job.get("stops",[]):
				if not take("E2.action_proof",[point,{"work":work,"effect":effect,"stopped":true}]): return "stop_proof"
	return ""
