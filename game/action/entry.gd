extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E3","opening_guard":true,"version":3,"upgrade":{"prior":2,"call":upgrade_interaction,"earlier":{"prior":1,"call":upgrade_personal_media}},
		"empty_from":{"E3.equipment":"E5","E3.rescue":"H4","E3.gravity":"H4","E3.reading":"B3","E3.vehicle":"H3","E3.attention":"B2"},"after":["B1","H3","E4"],
		"needs":["H1.contact_proof","H2.drive_proof","E2.operation_proof","E5.tool_use","H1.contact","H2.operation","H4.usable_parts","E4.operation","D1.interaction_material","D1.performed","C2.withdrawal","H3.withdrawal","H3.withdrawn","E5.withdrawal","D2.withdrawal","B1.withdrawal","E1.opening","E2.defense_paid","E2.action_proof","D1.action_proof","B1.action_proof","B3.action_proof","D2.action_proof","B1.action_send","B3.action_view","E2.read",{"name":"D1.agreement","version":2},{"name":"G6.method_terms","version":2},"D1.action_cost","D1.personal",{"name":"D1.work","version":2},"D1.decision",{"name":"D2.media","version":3},{"name":"D2.movement","version":3},{"name":"D2.resources","version":2},{"name":"D2.assistance","version":3},"E4.position","E4.vehicle","E4.motion","B2.profile","B2.register","C2.actors","C2.practice","C2.practice_origin","C2.record_practice","C2.practice_receipt","H4.people","C2.files","E5.medical","E5.endpoint","E5.profiles","E5.fieldwork","H3.hosts","H3.profiles","H3.constraints","H3.fieldwork","H4.care","H2.constraints","G3.basis","G3.vehicle_limits","G3.carried","G3.sweep","G3.reach","G6.channels"],
		"schema":schema,"projections":{"reading":{"to":["B3"],"version":1,"fields":["reading"]},"watches":{"to":["E5"],"version":1,"fields":["watches"],"select":_watch_evidence}},
		"import_prior":import_prior,
		"give":{"control_proof":[["H2"],control_proof],"interact":[["C1","C3"],interact,1,true],"estimates":[["C4"],estimates],"participation":[["D3"],participation],"extraction":[["D4"],extraction],"action_proof":[["D1","B3","D2","B2"],action_proof,1,true],"paid_work":[["D1"],paid_work,1,true],"action_stage":[["D1"],action_stage],"action_status":[["C1","C3"],action_status,1,true],"changed":[["D1"],decision_changed,2],
			"feedback":[["B2"],feedback],
			"reading":[["B3"],reading,2],"media":[["C2"],file_access,2],
			"focus":[["C1","C3"],focus,1,true],
			"rescue":[["C1","C3"],rescue,2,true],
			"walk":[["C1","C3"],walk,1,true],
			"equipment":[["C1","C3"],equipment,2,true],
			"curves":[["G3"],curves,2],
			"vehicle_inputs":[["E5"],vehicle_inputs],
			"defense_step":[["E5"],defense_step],
			"vehicle":[["C1","C3"],vehicle,2,true]}}

const Occupancy = preload("occupancy.gd")
var movement = Occupancy.new()
var _exit = preload("extraction.gd").new()
var _field = preload("interaction.gd").new()
var _walking = preload("walking.gd").new()
var _reading = preload("reading_work.gd").new()
var _focus = preload("observation.gd").new()
var _book = preload("../runtime/credentials.gd").new()

func estimates(proof: Dictionary, method: String) -> Dictionary:
	var known: Dictionary = take("D1.interaction_material",[proof,method])
	if known.is_empty(): return {"status":"unavailable"}
	var terms: Dictionary = take("G6.method_terms").call("interaction",proof.ref.model,method)
	return preload("interaction_choice.gd").estimates(known,terms)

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
	parts["E3.walk"] = _walking
	_walking.install(take("E2.read",[{}]),queue,{"rights":take("D1.work"),"uses":take("D2.resources",["E3.walk"]),
		"cost":take("D1.action_cost"),"zones":take("E1.opening").zones,"terms":take("G6.method_terms"),
		"feedback":movement.feedback,"view":ports["B3.action_view"],"constraints":_constraints,"local":ports["G3.basis"]})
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
	falling.install(queue,take("E2.read",[{"ids":ids}]),ports["G3.sweep"],take("H4.people"),profiles)
	falling.vehicle_parts(hosts,ports["G3.carried"])
	var care = preload("rescue.gd").new()
	care.prior_claims = _prior_claims
	parts["E3.rescue"] = care
	care.zones = take("E1.opening").zones
	care.local_basis = ports["G3.basis"]
	care.available = take("E5.medical").available
	care.view = ports["B3.action_view"]
	care.cost = take("D1.action_cost")
	care.install(take("E2.read",[{}]),queue,take("H4.people").medical,ports["H4.care"],take("E5.medical").supply,
		take("D1.work"),take("D2.assistance"),_constraints,ports["G3.reach"])
	_install_work("E3.equipment",take("E5.fieldwork"),Callable())
	_install_work("E3.vehicle",take("H3.fieldwork"),take("E4.vehicle"))
	parts["E3.interact"] = _field
	_field.install(take("E2.read",[{}]),queue,{"rights":take("D1.work"),"uses":take("D2.resources",["E3.interact"]),
		"costs":take("D1.action_cost"),"terms":take("G6.method_terms"),"contact":ports["H1.contact"],"operation":ports["H2.operation"],
		"measure":ports["E4.operation"],"anatomy":ports["H4.usable_parts"],"tool":ports["E5.tool_use"],"supply":take("E5.fieldwork").apply_input,
		"known":ports["B3.action_view"],"local_basis":ports["G3.basis"],"feedback":movement.feedback},_walking)
	_field.specialists = {"rescue_resume":care.resume_signed,"equipment_resume":parts["E3.equipment"].resume_signed,"vehicle_resume":parts["E3.vehicle"].resume_signed,"rescue":care.begin_signed,"equipment":parts["E3.equipment"].begin_signed,"vehicle":parts["E3.vehicle"].begin_signed}
	_walking.field = _field
	_walking.clearance = ports["E4.operation"]
	care.field = _field
	care.clearance = ports["E4.operation"]
	_exit.field = _field
	_exit.install(take("E2.read",[{}]),queue,_walking,care,parts["E3.vehicle"],falling,ports)
	return ""

func _install_work(key: String, purpose: Dictionary, path: Callable) -> void:
	var job = preload("equipment_work.gd").new()
	parts[key] = job
	job.physical = take("E5.fieldwork").physical
	job.view = ports["B3.action_view"]
	job.cost = take("D1.action_cost")
	job.preparation = ports["C2.practice"]
	job.practice_recorded = ports["C2.record_practice"]
	job.practice_branch = branch
	if key=="E3.equipment": job.paid_step = ports["E2.defense_paid"]
	if key=="E3.equipment": job.station_use = take("H3.fieldwork").station_use
	job.prior_claims = _prior_claims
	job.install(take("E2.read",[{}]),queue,take("D1.work"),take("D2.resources",[key]),purpose,ports["E4.position"],path)

func ready() -> String:
	if parts.has("E3.media"):
		_reading.share_recognition(parts["E3.media"])
	var lookup: Callable = take("G6.method_terms")
	for name in take("H4.people").medical.methods:
		var terms: Dictionary = lookup.call("rescue","",name)
		if terms.get("version")!=take("H4.people").medical.version: return "E3/method_revision"
	var passage = take("E4.motion")
	_walking.bind_motion(passage)
	movement.bind_motion(passage,ports["G3.basis"],_constraints)
	parts["E3.rescue"].bind_motion(passage)
	queue.after_settlement(collect_actions,"actions","D1.authorized")
	queue.after_settlement(_exit.collect,"extraction","X3.results",true)
	return ""

func collect_actions(cut: Dictionary, serial: int) -> String:
	_focus.withdraw_absent()
	# D1 may have new personal evidence before an opening child exists.
	# Let the blocked owner reapply in place, before collecting field work.
	for id in _opening_updates.keys():
		_opening_updates.erase(id)
		if id.begins_with("E3.walk/"): _walking.retry_opening(id,cut)
		else: parts["E3.rescue"].retry_opening(id,cut)
	var issue: String = _field.collect(cut)
	if issue!="": return issue
	issue = _walking.collect(cut)
	if issue!="": return issue
	issue = movement.continue_joint(cut,serial)
	if issue!="": return issue
	for key in ["E3.equipment","E3.vehicle","E3.rescue"]: parts[key].collect(cut)
	if parts["E3.rescue"].payment_issue: return "E3/unconfirmed_rescue_expense"
	if parts["E3.equipment"].pending_payment: return "E3/unconfirmed_device_expense"
	var sends: Array = parts["E3.followups"].collect(cut,serial)
	var result: Dictionary = take("B1.action_send",[cut,serial,sends,parts["E3.followups"].withdrawals])
	parts["E3.followups"].acknowledge(result.receipts)
	return result.error

# E3 uses the same displacement half-spaces as movement. A load alone
# cannot establish entrapment. Include both signs of each boundary ray.
static func _blocked(normals: Array) -> bool:
	var rays := [Vector3.RIGHT,Vector3.UP,Vector3.BACK]
	for a in normals:
		for b in normals+[Vector3.RIGHT,Vector3.UP,Vector3.BACK]:
			var tangent: Vector3 = a.cross(b)
			if not tangent.is_zero_approx(): rays.append(tangent.normalized())
	for ray in rays:
		for direction in [ray,-ray]:
			if normals.all(func(n): return n.dot(direction)<=0.000001): return false
	return true

func extraction(actor: String, cut: Dictionary) -> Dictionary:
	if stage!="paused": return {"error":"outside_end"}
	var carrying: Dictionary = parts["E3.rescue"].carrying(actor,cut)
	if carrying.has("error"): return carrying
	var contact: Array = take("H2.constraints",[actor])
	var trapped := false
	if not contact.is_empty():
		var limits := _constraints(actor)
		if limits.has("error"): return limits
		trapped = _blocked(limits.normals)
	return {"carriers":carrying.team,"buried":trapped}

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
	return {"read_close":_reading.read_close,"accessible":_reading.accessible,"cancel":_reading.cancel,"submit":_reading.submit_notes,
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

func interact(proof: Dictionary,caller: String) -> Callable:
	return _field.input_for(proof,caller)

func walk(proof: Dictionary,caller: String) -> Callable:
	return _walking.input_for(proof,caller)

func rescue(proof: Dictionary,caller: String) -> Callable:
	return parts["E3.rescue"].input_for(proof,caller)

func defense_step(order: Dictionary, cut: Dictionary) -> Dictionary:
	if not running() or not parts.has("E3.equipment"): return {}
	return parts["E3.equipment"].defense_step(order,cut)

func equipment(proof: Dictionary,caller: String) -> Callable:
	return parts["E3.equipment"].input_for(proof,caller)

func curves(cut: Dictionary,through: int,scheduled := false) -> Dictionary:
	if cut.run!=run or through<=cut.at: return {"error":"expired_motion"}
	var paths := {}
	var work := {}
	var ground := {}
	for owner in ["E3","E3.walk","E3.vehicle","E3.rescue","E3.gravity"]:
		var worker = movement if owner=="E3" else parts[owner]
		for job in queue.pending(owner).values():
			if not job.continuous: continue
			var segment: Dictionary
			var edge: int = mini(through,job.due) if scheduled else through
			if scheduled and edge<=cut.at: continue
			if scheduled and owner=="E3.gravity":
				segment = worker.host_curve(job,cut.at,edge)
				if segment.is_empty(): continue
			elif scheduled and owner in ["E3","E3.walk"]:
				segment = worker.scheduled_paths(job,edge)
			else:
				segment = worker.physical_paths(job)
			if segment.is_empty(): return {"error":"missing_motion/"+owner}
			for id in segment:
				var path: Array = segment[id]
				if scheduled and not path.is_empty() and path.back().get("at",-1)>=edge:
					path = preload("../world/trajectory.gd").section(path,cut.at,edge)
					if edge<through:
						var rest: Dictionary = path.back().duplicate()
						rest.at = through
						path.append(rest)
				if path.is_empty() or path.front().at>cut.at or path.back().at<through: return {"error":"short_motion/"+owner}
				if paths.has(id) and paths[id]!=path: return {"error":"competing_motion"}
				paths[id] = path
				if scheduled:
					if owner not in ["E3.vehicle","E3.gravity"]: ground[id] = true
					continue
				work.get_or_add(id,[]).append({"owner":owner,"id":job.id,"generation":job.generation,
					"start":job.start,"due":job.due,"host":path.front().get("host",""),"interval":[cut.at,through]})
	if scheduled: return {"paths":paths,"ground":ground}
	return {"paths":paths,"work":work,"cut":cut,"through":through}

func vehicle_inputs(id: String,revision: int,index: int,key: String,cut: Dictionary) -> Dictionary:
	if not parts.has("E3.vehicle"): return {}
	return parts["E3.vehicle"].inputs(id,revision,index,key,cut)

func vehicle(proof: Dictionary,caller: String) -> Callable:
	return parts["E3.vehicle"].input_for(proof,caller)

func proof(saved: Dictionary) -> Dictionary:
	for key in ["E3","E3.walk","E3.vehicle","E3.equipment","E3.gravity","E3.rescue"]:
		for job in queue.pending(key).values():
			var expected: bool = key in ["E3.walk","E3.gravity"] or (key=="E3" and not job.data.get("wait_expiry",false))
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
	for provider in ["E3.reading","E3.media"]:
		for row in saved.get(provider,{}).get("work",{}).values():
			var operation := {"actor":row.actor,"term":row.term,"id":row.id}
			if provider=="E3.media": operation.source = "C2"
			reading.append(operation)
	return {"reading":reading}

func close() -> void:
	_opening_updates.clear()
	_exit.close()
	_book.close()
	super.close()

func schema() -> Dictionary:
	var fields: Dictionary = Occupancy.declaration()
	fields.fields.carriers = {"type":TYPE_ARRAY}
	fields.fields.attention = {"type":TYPE_DICTIONARY}
	return S.grant(fields,{"read":S.SPACE+S.LIMITS+["identity","capacity","reservation","hull","mass","carriers","stock","mobility","attention"],
		"write":["placement","pose","carriers","attention"],"propose":true,"receive":true,"issue":true,"emit":S.SIGNALS,"partition":true,
		"deliver":["D3","C2","D4","H3","E3","H4","E5"],"relations":["occupant"],"contact_source":true,"motion_receipts":true,"spatial_writes":true})

var _prior_claims := false
var _upgraded_media := false

func upgrade_interaction(own: Dictionary, receipt: Dictionary, signed: bool) -> Dictionary:
	if own.has("E3.interact"): return {}
	var media: Dictionary = own.get("E3.media",{})
	if _upgraded_media:
		if media!={"old_without_custodian_work":true}: return {}
	elif media.is_empty() or media.has("old_without_custodian_work") or not own.get("E3.reading",{}).get("seen",{}).is_empty(): return {}
	if own.has("E3.followups"):
		if own["E3.followups"].has("waiting"): return {}
		own["E3.followups"].waiting = {}
	_prior_claims = true
	own["E3.interact"] = {"jobs":{},"serial":0}
	return retained_fragments(own,receipt,signed)

func upgrade_personal_media(fragments: Dictionary, proof_data: Dictionary, _authenticated: bool) -> Dictionary:
	if fragments.has("E3.media"):
		return {}
	_upgraded_media = true
	fragments["E3.media"] = {"old_without_custodian_work":true}
	return {"fragments":fragments,"proof":proof_data}

func import_prior(saved: Dictionary, _versions: Dictionary, _storage) -> Dictionary:
	for id in ["E3","E5"]:
		var name: String = id+".material"
		if not saved.owners.has(name): continue
		if saved.owners[name]!=preload("structural_contact.gd").record(id): return {}
		saved.owners.erase(name)
	return saved

func collect() -> void:
	movement.collect()

var _opening_updates := {}

func decision_changed(id: String) -> void:
	if id.begins_with("E3.walk/") or id.begins_with("rescue/"): _opening_updates[id] = true
	_field.changed(id)
	if id.begins_with("joint/") or id.begins_with("reserve/") or id.begins_with("transfer/") or id.begins_with("return/"): movement.joint_changed(id)

func restore_parts() -> String:
	if not _exit.clock.pending_work().is_empty(): return "unfinished_withdrawal"
	var version: int = previous.get("E3",{}).get("version",1)
	if version>4: return "unsupported_movement"
	if version<4 and not previous.has("E3.followups"):
		_empty_parts.append("E3.followups")
	if previous.get("E3.media")=={"old_without_custodian_work":true}:
		if not _upgraded_media: return "unproven_media_history"
		previous.erase("E3.media")
		_empty_parts.append("E3.media")
	if not _upgraded_media and not previous.get("E3.reading",{}).get("seen",{}).is_empty():
		return "duplicate_file_recognition"
	parts["E3.rescue"].previous_field_work = previous.get("E3.interact",{}).get("jobs",{})
	var issue := super.restore_parts()
	parts["E3.rescue"].previous_field_work = {}
	_upgraded_media = false
	return issue

func opening_empty(key: String, data: Dictionary) -> bool:
	if key=="E3.interact": return data=={"jobs":{},"serial":0}
	if key=="E3":
		return data.get("serial")==0 and data.get("suspended")=={} and data.get("claims",{}).is_empty() and data.get("progress",{}).is_empty() and data.get("feedback")==movement.feedback.capture()
	if key in ["E3.equipment","E3.vehicle"] and data.get("version") in [1,2,3,4]: return data.get("jobs")=={}
	if key=="E3.rescue": return data.get("version") in [1,2] and data.get("actions")=={} and data.get("serial")==0 and data.get("releases")=={}
	if key=="E3.reading" and not data.has("terminal"):
		var empty: Dictionary = parts[key].capture()
		empty.erase("terminal")
		return empty==data
	return super.opening_empty(key,data)

func action_stage(id: String, actor: String) -> Dictionary:
	if _field.active(id): return _field.action_stage(id,actor)
	if id.begins_with("E3.interact/"):
		for label in ["E3.rescue","E3.vehicle","E3.equipment"]:
			var active: Dictionary = parts[label].action_stage(id,actor)
			if not active.is_empty(): return active
	if id.begins_with("E3.walk/"): return _walking.action_stage(id,actor)
	if id.begins_with("joint/"): return {"step":0,"support":false}
	var route: String = id.get_slice("/",0)
	var owner := "E3.rescue" if route=="rescue" else route
	if owner not in ["E3.rescue","E3.equipment","E3.vehicle"]: return {}
	return parts[owner].action_stage(id.substr(route.length()+1),actor)

func control_proof(point: Dictionary,command: Dictionary) -> bool:
	if not at_evidence(point): return false
	return _field.controls(_evidence_own["E3.interact"],command)

func _expense_refs() -> Dictionary:
	var refs := {}
	for job in _evidence_own["E3.interact"].jobs.values():
		if not job.has("start"): continue
		var row: Dictionary = job.start
		if refs.has(row.expense): return {"error":"reused_control"}
		refs[row.expense] = {"id":job.id,"index":row.index,"plan":row.plan,"family":"interaction","exchange_from":row.get("previous_plan",{})}
	for owner in ["E3.walk","E3.vehicle","E3.equipment","E3.rescue"]:
		var state: Dictionary = _evidence_own[owner]
		var jobs: Dictionary = state.actions if owner=="E3.rescue" else state.jobs
		for id in jobs:
			var job: Dictionary = jobs[id]
			var active: bool = job.status in ["working","holding","exchanging"] or (job.status=="watching" and job.has("pending_use"))
			if job.has("expense")!=active: return {"error":"missing_payment/"+owner}
			if not active: continue
			if refs.has(job.expense): return {"error":"reused_payment"}
			var action: String = id if owner=="E3.walk" or id.begins_with("E3.interact/") else ("rescue" if owner=="E3.rescue" else owner)+"/"+id
			var family: String = owner.trim_prefix("E3.")
			var plan: Dictionary = job.get("exchange",job.plan) if job.status=="exchanging" else job.plan
			var record := {"id":action,"index":job.get("index",0),"family":family,"plan":plan}
			if job.status=="exchanging": record.exchange_from = job.plan
			refs[job.expense] = record
	for ticket in queue.pending("E3").values():
		if not ticket.continuous: continue
		var key: String = ticket.data.get("expense","")
		if key=="" or refs.has(key): return {"error":"movement_payment"}
		var task: Dictionary = ticket.data
		var motion := {"actor":task.actor,"method":task.choice.method,"team":[task.actor]+task.choice.get("participants",[])}
		refs[key] = {"id":ticket.id,"index":0,"family":"motion","motion":motion}
	for key in _evidence_own["E3.followups"].gestures:
		var job: Dictionary = _evidence_own["E3.followups"].gestures[key]
		if refs.has(key): return {"error":"signal_payment"}
		refs[key] = {"id":job.item.id,"index":job.item.payload.step,"purpose":"signal"}
	return refs

func paid_work(point: Dictionary, attempt: String, action: String, index: int, _caller: String) -> Dictionary:
	if not at_evidence(point):
		return {}
	var ref: Dictionary = _expense_refs().get(attempt,{})
	if ref.get("id")!=action or ref.get("index")!=index:
		return {}
	return ref.duplicate(true)

func action_proof(point: Dictionary, request: Dictionary, caller: String) -> bool:
	if not at_evidence(point): return false
	match caller:
		"D1":
			if request.has("walk"):
				var job: Dictionary = _evidence_own["E3.walk"].jobs.get(request.walk,{})
				return _walking.proves(job,request)
			var ref: Dictionary = _expense_refs().get(request.attempt,{})
			if ref.get("id")!=request.id or ref.get("index")!=request.index: return false
			if request.has("purpose") and ref.get("purpose","work")!=request.purpose: return false
			if request.has("transport"):
				return parts["E3.rescue"].payment_proven(request,point)
			return true
		"B2": return preload("personal_feedback.gd").proves(_evidence_own.E3.feedback,request)
		"B3":
			var provider := "E3.media" if request.get("source")=="C2" else "E3.reading"
			var state: Dictionary = _evidence_own[provider]
			if state.terminal.has(request.id): return state.terminal[request.id]==[request.actor,request.term,request.epoch]
			var reading: Dictionary = state.work.get(request.id,{})
			return reading.get("actor")==request.actor and reading.term==request.term and request.epoch==1
		"D2":
			if request.has("lease"):
				var held: Dictionary = _evidence_own["E3.interact"].jobs.get(request.id,{}).get("start",{})
				return held.get("lease")==request.lease and held.index==request.step and held.hands==request.hands and held.at==request.window.from and held.due==request.window.to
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
	var issue := _field.evidence(point,_evidence_own,ports["E2.operation_proof"],ports["H1.contact_proof"],ports["H2.drive_proof"],ports["D2.action_proof"],ports["D1.action_proof"])
	if issue!="": return issue
	if not _walking.evidence(point,ports["D1.action_proof"]): return "walk_origin"
	for owner in ["E3.equipment","E3.vehicle"]:
		var saved: Dictionary = _evidence_own[owner]
		if not parts[owner].preparation_evidence(saved,point,ports["C2.practice_origin"],ports["D1.action_proof"]):
			return "preparation_origin/"+owner
	if not movement.same_boundary(): return "motion_agreement"
	if not parts["E3.equipment"].confirmed_watches(point,ports["D1.action_proof"]): return "unconfirmed_watch_authority"
	var result := _finished(point)
	if result!="": return result
	for job in _evidence_own["E3.vehicle"].jobs.values():
		if job.status!="working" or job.rule.steps[job.index].effect not in ["drive","tow"]: continue
		var request := {"expense":job.expense,"id":job.id if job.id.begins_with("E3.interact/") else "E3.vehicle/"+job.id,"index":job.index,
			"drive":job.plan,"operator":job.operator,"began":job.start,"due":job.due}
		if not take("D1.action_proof",[point,request]): return "unconfirmed_vehicle_plan"
	var refs := _expense_refs()
	if refs.has("error"): return refs.error
	for key in refs:
		if not take("D1.action_proof",[point,{"expense":key,"id":refs[key].id,"index":refs[key].index}]): return "unmatched_expense"
	var state: Dictionary = _evidence_own["E3.followups"]
	for job in state.gestures.values():
		if not take("D1.action_proof",[point,{"signal_wait":job.item,"began":job.began,"duration":job.rule.duration}]): return "signal_payment_origin"
	for key in state.waiting:
		if not take("D1.action_proof",[point,{"signal_wait":state.waiting[key]}]): return "signal_origin"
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
				"assistance":{"id":preload("rescue.gd").work_id(id),"version":action.revision,"step":action.index,"team":action.team}}
			if not take("D2.action_proof",[point,{"effect":basis.effect,"slot":action.plan.slot,"grant":grant}]): return "seat_history"
		if action.has("reservation"):
			var request := {"id":action.reservation,"actor":action.patient,"slot":action.plan.slot,"action":preload("rescue.gd").work_id(id)}
			if not take("D2.action_proof",[point,request]): return "unmatched_seat"
	return ""

func _finished(point: Dictionary) -> String:
	var vehicles := {}
	for group in parts["E3.vehicle"].handoffs(point):
		for root in group.vehicles:
			if vehicles.has(root): return "competing_vehicle_handoff"
			vehicles[root] = group.effect
	for owner in ["E3.vehicle","E3.equipment","E3.rescue"]:
		var state: Dictionary = _evidence_own[owner]
		var jobs: Dictionary = state.actions if owner=="E3.rescue" else state.jobs
		for id in jobs:
			var job: Dictionary = jobs[id]
			var work: String = id if id.begins_with("E3.interact/") else ("rescue" if owner=="E3.rescue" else owner)+"/"+id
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
					query.preparation = item.get("preparation",{})
					if item.has("preparation"):
						query.preparation_payments = item.get("preparation_payments",[])
						query.finished = item.get("finished")
					query.practice = item.get("practice",false)
					if query.practice and not take("C2.practice_receipt",[item.effect,point]):
						return "practice_receipt/"+work
					total += item.charge
				if not take("E2.action_proof",[point,query]): return "work_effect/"+work
			if owner=="E3.rescue":
				var steps: Array = take("H4.people").medical.methods[job.method].steps
				for index in job.spent:
					if not index is int or index<0 or index>=steps.size(): return "payment_step"
					var step: Dictionary = steps[index]
					if step.get("cost",0)<=0: return "unexpected_payment"
					var payment := {"effect":job.spent[index],"step":index,"work":work,"owner":"E5",
						"method":job.method,"charge":step.cost,"purpose":step.tool,
						"phase":"open" if step.get("charge","finish")=="start" else "perform"}
					if not take("E2.action_proof",[point,payment]): return "unpaid_tool"
			elif owner=="E3.equipment":
				for paid in job.get("payments",[]):
					if not paid.has("watch") or seen.has(paid.effect) or not take("E2.defense_paid",[paid.effect,paid.watch,paid.order,paid.expense,paid.lease]): return "unproven_watch_payment"
					seen[paid.effect] = true
					total += paid.order.cost
				if total!=job.spent: return "work_total"
			elif total!=job.spent: return "work_total"
			for effect in job.get("stops",[]):
				if not take("E2.action_proof",[point,{"work":work,"effect":effect,"stopped":true}]): return "stop_proof"
	return ""

func _watch_evidence(_record: Dictionary,_caller: String,request: Dictionary) -> Dictionary:
	if not at_evidence(request.point): return {}
	return parts["E3.equipment"].watch_evidence()

func participation(cut: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary(): return {"error":"unsettled_actions"}
	var result: Dictionary = take("D1.performed",[cut])
	if result.has("error"): return result
	_field.participation(cut,result.rows)
	parts["E3.rescue"].participation(cut,result.rows)
	_walking.participation(cut,result.rows)
	return result
