extends RefCounted
var view: Callable
var cost: Dictionary
var paid_step: Callable
var physical: Callable
var station_use: Callable
var preparation: Callable
var practice_recorded: Callable
var practice_branch: String
## E3. One decision may cover many physical steps. Every active participant
## independently approves its scope. Waiting never advances physical work.
const Values = preload("../world/contract.gd")
var _facts
var _agenda
var _rights: Dictionary
var _uses: Dictionary
var _service: Dictionary
var _work := {}
var _prepared := {}
var _issuing := {}
var _practice_pending := []
var _mandate := 0
var _contribution
var _closed := false
var _reach: Callable
const Travel = preload("vehicle_motion.gd")
var _motion: Callable
var _owner := "E3.equipment"

func install(facts, queue, rights: Dictionary, uses: Dictionary, service: Dictionary, space: Callable, motion := Callable()) -> void:
	_motion = motion
	if motion.is_valid():
		_owner = "E3.vehicle"
	_facts = facts
	_agenda = queue.bind(_owner,self)
	_rights = rights
	_uses = uses
	_service = service
	_reach = space
	queue.before_observation(self)
	queue.after_settlement(_settle_practice)

func input_for(proof: Dictionary, role: String) -> Callable:
	var grant: Dictionary = _rights.grant.call(proof,role)
	if grant.is_empty():
		return Callable()
	return choose.bind(proof.duplicate(true),role,grant.actor,grant.term)

func _ref(id: String) -> String:
	return id if id.begins_with("E3.interact/") else _owner+"/"+id

func choose(op: String, id: String, revision: int, request: Dictionary, proof: Dictionary, role: String, actor: String, term: int) -> Dictionary:
	if _closed or not _facts.accepting_input() or id=="" or revision<1 or not Values.plain(request): return {"status":"obsolete"}
	if id.begins_with("E3.interact/"): return {"status":"unknown"}
	var grant: Dictionary = _rights.grant.call(proof,role)
	if grant.get("actor")!=actor or grant.term!=term: return {"status":"expired"}
	var job: Dictionary = _work.get(id,{})
	var ref := _ref(id)
	if op not in ["progress","support"]:
		var prior: String = _rights.prior.call(ref,revision,op,request,grant)
		if prior!="": return {"status":prior}
	var member: bool = _rights.owner.call(ref,actor,term)
	if op in ["progress","pause","cancel","decline"]:
		if op=="cancel" and not member:
			return {"status":_rights.submit.call(_family(),ref,revision,{},{},proof,role,op)}
		if job.is_empty(): return {"status":"unknown"}
		if op=="decline":
			var refusal: String = _rights.decline.call(ref,job.plan,request.get("invitation"),revision,grant)
			if refusal=="withdrawn" and job.status!="completed": _stop(job,"declined")
			return {"status":refusal}
		if not member: return {"status":"unknown"}
		if op=="pause":
			if not _rights.suspend.call(ref,actor,term,revision,job.plan,op): return {"status":"obsolete"}
			_stop(job,"paused")
			return {"status":"recorded"}
		if op=="progress":
			var position: Dictionary = _rights.trace.call(ref,actor,term)
			if position.is_empty(): return {"status":"unknown"}
			return {"status":"recorded","observations":view.call(actor,term,position.filter,position.after)}
		var answer: String = _rights.submit.call(_family(),ref,revision,{},{},proof,role,op)
		if actor in job.plan.team and answer=="withdrawn" and job.status!="completed":
			_stop(job,"cancelled")
		return {"status":answer}
	if op not in ["agree","resume","take_over"]: return {"status":"unknown_operation"}
	var plan: Dictionary = request.get("plan",{})
	var choice: Dictionary = request.get("choice",{})
	var version: int = plan.get("revision",1)
	if not plan.get("item") is String or not plan.get("model") is String or not plan.get("method") is String: return {"status":"incomplete"}
	if plan.has("exit_zone") and (_owner!="E3.vehicle" or not plan.exit_zone is String or plan.exit_zone==""):
		return {"status":"invalid_scope"}
	if not job.is_empty():
		if not member and (not choice.get("reply",false) or not _rights.invited.call(ref,plan,choice.get("invitation"),grant)): return {"status":"invitation_required"}
		if job.status=="completed" or version<job.revision or job.plan.item!=plan.item: return {"status":"obsolete"}
		if version==job.revision and job.plan!=plan: return {"status":"conflict"}
		if version>job.revision and (op=="agree" or job.status in ["working","watching"]): return {"status":"changed_work"}
	if plan.has("protection"):
		var guard = plan.protection
		if _owner!="E3.equipment" or not guard is Dictionary or not guard.get("protect") is String or not guard.get("kinds") is Array or guard.kinds.is_empty(): return {"status":"invalid_scope"}
		for field in ["until","budget","shots"]:
			if not guard.get(field) is int or guard[field]<0: return {"status":"invalid_scope"}
		if guard.until<=_facts.cursor().at: return {"status":"expired"}
	if plan.has("backup"):
		var permit: Dictionary = plan.backup
		if not permit.get("target") is Dictionary or not permit.get("channel") is String or not permit.get("modes") is Array or not permit.get("until") is int or permit.until<=_facts.cursor().at or permit.get("time",-1)<0 or permit.get("remaining",-1)<0 or permit.get("risk",-1)<0: return {"status":"invalid_authorization"}
	# At signature time the actor is committing to this method, which
	# may begin at a stage they have not observed. D1 verifies the stage
	# before E3 requests resources or time.
	var result: String = _rights.submit.call(_family(),ref,revision,plan,choice,proof,role,op,-1)
	if result!="recorded": return {"status":result}
	return begin_signed(id,plan,op)

func resume_signed(id: String) -> void:
	var current: Dictionary = _work.get(id,{})
	if current.get("status") in ["paused","conditional_pause","supported"]: current.status = "waiting"

func begin_signed(id: String,plan: Dictionary,op := "agree") -> Dictionary:
	var job: Dictionary = _work.get(id,{})
	var version: int = plan.get("revision",1)
	if job.is_empty():
		job = {"id":id,"elapsed":0,"spent":0,"log":[],"attempt":0,"status":"waiting"}
		_work[id] = job
	if job.get("revision")!=version:
		if job.has("plan"):
			_uses.cancel_claim.call(_token(job))
			for field in ["team","method","tools","direction","frame","station","operator","operators","recipient","rear_post","exit_zone","tractor","destination","duty"]:
				if job.plan.get(field)!=plan.get(field):
					job.elapsed = 0
					_clear_preparation(job)
					break
		job.merge({"revision":version,"plan":plan.duplicate(true),"status":"waiting"},true)
	if op in ["resume","take_over"] and job.status not in ["working","watching"]: job.status = "waiting"
	return {"status":"recorded","revision":version}

func _family() -> String:
	return "vehicle" if _motion.is_valid() else "equipment"

func _token(job: Dictionary) -> String:
	return JSON.stringify([_owner,job.id,job.revision])

func _step_input(job: Dictionary) -> Dictionary:
	var view := {}
	for key in ["id","revision","epoch","index"]:
		view[key] = job[key]
	view.plan = {}
	for key in ["item","model","team","method","station","operator","operators","tools","materials","socket","recipient","rear_post","exit_zone","tractor","destination","version","direction","frame","protection"]:
		if job.plan.has(key): view.plan[key] = job.plan[key]
	if job.plan.has("backup"): view.plan.backup = true
	view.rule = job.rule.duplicate()
	view.rule.steps = {job.index:job.rule.steps[job.index]}
	view.step_count = job.rule.steps.size()
	if job.has("rear"): view.rear = job.rear
	if job.has("backup_authority"): view.backup_authority = job.backup_authority
	return view.duplicate(true)

func _method(plan: Dictionary, cut: Dictionary) -> Dictionary:
	var info: Dictionary = _service.method.call(plan,cut)
	if info.is_empty() or _owner!="E3.equipment": return info
	info.rule.operator = plan.get("operators",{}).get(info.index,plan.get("operator",plan.team.front()))
	var step: Dictionary = info.rule.steps[info.index]
	if step.op not in ["fire","intercept"]: return info
	var operator: String = plan.get("operators",{}).get(info.index,plan.get("operator",plan.team.front()))
	if operator not in plan.team: return {}
	info.rule.operator = operator
	var direction = plan.get("direction")
	if not direction is Vector3 or not direction.is_normalized() or plan.get("frame","world") not in ["world","mount"]: return {}
	if not info.has("emitter_mount"): return info
	var support: Dictionary = station_use.call(info.emitter_mount,plan.item,operator,step.get("use",step.function),step.function,cut)
	if support.get("station")!=plan.get("station","") or support.epoch!=info.epoch: return {}
	info.rule.supporting_station = support
	info.rule.mounted = support.tools
	for tool in support.tools:
		step.duration = maxi(step.duration,tool.mode.duration)
	step.duration = maxi(step.duration,support.mode.duration)
	return info

func _release_step(job: Dictionary, draft, cut: Dictionary) -> bool:
	var direction = job.plan.get("direction")
	var frame = job.plan.get("frame","world")
	if not direction is Vector3 or not direction.is_normalized() or frame not in ["world","mount"]: return false
	var posture: Dictionary = draft.read(job.operator,["pose","placement"])
	if posture.is_empty() or not job.has("lease") or not job.has("expense"): return false
	draft.record.aim = {"frame":frame,"direction":direction,"pose":posture.pose,
		"operator":job.operator,"at":cut.at,"step":job.index,"operation":job.expense,
		"held":job.lease,"duration":job.elapsed+cut.at-job.start-_preparation_left(job)}
	return draft.record.aim.duration>=job.rule.steps[job.index].duration

func _valid(job: Dictionary, cut: Dictionary) -> bool:
	if job.has("expense") and not cost.current.call(job.expense): return false
	var operator: String = job.rule.get("operator",job.plan.team.front())
	if _owner=="E3.equipment" and job.rule.steps[job.index].op in ["fire","intercept"]:
		var installed := _method(job.plan,cut)
		if installed.get("rule")!=job.rule or installed.epoch!=job.epoch or installed.index!=job.index: return false
	var scope: Dictionary = _rights.step.call(_ref(job.id),job.plan,job.index,cut.at)
	if scope.is_empty() or not scope.appointments.has(operator): return false
	job.erase("rear")
	if not scope.rear.is_empty(): job.rear = scope.rear
	if _owner=="E3.vehicle":
		if operator!=preload("../resources/action_methods.gd").vehicle_operator(job.plan,job.index): return false
	elif operator!=job.plan.get("operators",{}).get(job.index,job.plan.get("operator",job.plan.team.front())): return false
	if job.plan.has("backup"):
		job.backup_authority = _rights.backup.call(_ref(job.id),operator,job.plan)
		if job.backup_authority.is_empty(): return false
	for actor in job.plan.team:
		var resources: Array = job.rule.get("resources",[]).duplicate()
		if actor==operator:
			resources.append_array(job.rule.steps[job.index].get("resources",[]))
			if _owner=="E3.vehicle":
				for item in job.rule.get("mounted",[]): resources.append_array(item.mode.resources)
		if not _reach.call(actor,job.plan.get("station",""),resources,cut):
			return false
	var input := _step_input(job)
	if _owner=="E3.vehicle":
		input.anchors = {}
		for actor in job.plan.team: input.anchors[actor] = _facts.position(actor,cut)
	var result = _service.can.call(input,cut)
	if _owner!="E3.vehicle": return result
	if result.status!="ok":
		job.failure = {"step":job.index,"at":cut.at,"reason":result.status}
		return false
	job.erase("failure")
	return physical.call(job.plan.team,_physical_items(job),cut)

# Only the synchronous, already reserved step can supply an equipment mandate.
func inputs(id: String,revision: int,index: int,key: String,cut: Dictionary) -> Dictionary:
	if _closed or _owner!="E3.vehicle" or _issuing.is_empty() or cut!=_facts.cursor(): return {}
	var job := _issuing
	if job.id!=id or job.revision!=revision or job.index!=index: return {}
	if _contribution==null or _contribution.key!=key or not job.has("lease"): return {}
	return {"team":job.plan.team.duplicate(),"uses":_physical_items(job),"include":_include.bind(key,_mandate)}

func _physical_items(job: Dictionary) -> Array:
	var step: Dictionary = job.rule.steps[job.index]
	var uses: Array = job.rule.mounted.duplicate(true)
	for role in ["tool","material"]:
		if not step.has(role): continue
		var purpose: String = step[role]
		var item: String = job.plan.get(role+"s",{}).get(purpose,"")
		uses.append({"id":item,"purpose":purpose,"cost":step.get("cost",0) if role=="tool" else step.get("quantity",1),
			"mass":step.get("load",0.0) if role=="tool" else 0.0})
	return uses

func _include(part,key: String,serial: int) -> void:
	if serial==_mandate and _contribution!=null and _contribution.key==key: _contribution.include(part)

func _stop(job: Dictionary, state: String) -> void:
	if job.status=="watching":
		_end_watch(job,state)
		return
	if job.status=="working":
		_agenda.cancel(job.ticket)
		var step: Dictionary = job.rule.steps[job.index]
		var elapsed: int = maxi(0,_facts.cursor().at-job.start)
		var prepared: int = mini(elapsed,_preparation_left(job))
		_remember_preparation(job,prepared)
		if step.get("resumable",false):
			job.elapsed = mini(step.duration-1,job.elapsed+elapsed-prepared)
		else:
			job.elapsed = 0
	_finish(job,0,[],false,job.get("failure",{}).get("reason",state))
	job.status = state

func _clear_preparation(job: Dictionary) -> void:
	job.erase("preparation")
	job.erase("prepared_us")
	job.erase("preparation_payments")

func _preparation_left(job: Dictionary, pending := {}) -> int:
	var selected: Dictionary = job.get("preparation",pending)
	return selected.get("duration_us",0)-job.get("prepared_us",0)

func _remember_preparation(job: Dictionary, elapsed: int) -> void:
	if elapsed<=0: return
	job.prepared_us = job.get("prepared_us",0)+elapsed
	job.get_or_add("preparation_payments",[]).append({"expense":job.expense,"start":job.start,"us":elapsed})

func _final_preparation(job: Dictionary) -> Array:
	var payments: Array = job.get("preparation_payments",[]).duplicate(true)
	var remaining := _preparation_left(job)
	if remaining>0:
		payments.append({"expense":job.expense,"start":job.start,"us":remaining})
	return payments

func _leg(job: Dictionary, cut: Dictionary, pending := {}) -> Dictionary:
	var duration: int = job.rule.steps[job.index].duration-job.elapsed+_preparation_left(job,pending)
	var motion := {}
	if _motion.is_valid():
		motion = Travel.plan(_facts,job,cut,cut.at+duration)
		if motion.has("error"): return motion
		if motion.has("stationary"): duration = 0
		if motion.has("paths"):
			var arrival := Travel.arrival(job,motion.paths,cut.at+duration)
			if arrival<=cut.at: return {"error":"no_approach"}
			duration = arrival-cut.at
	return {"duration":duration,"motion":motion}

func _start(job: Dictionary, cut: Dictionary) -> void:
	if not _valid(job,cut):
		_stop(job,"interrupted")
		return
	var leg := _leg(job,cut)
	if leg.has("error") or leg.duration!=job.reserved_us:
		_stop(job,"interrupted")
		return
	var due: int = cut.at+leg.duration
	if due>job.until:
		_stop(job,"expired")
		return
	var key := JSON.stringify([job.id,job.revision,job.index,job.attempt])
	if _owner=="E3.vehicle": key = _owner+"/"+key
	var state := {"job":job.id}
	state.merge(leg.motion)
	if state.has("paths"): state.start_seq = cut.seq
	var ticket: Dictionary = _agenda.plan(key,0,due,state,state.has("paths"))
	if ticket.status!="scheduled":
		_stop(job,"interrupted")
		return
	job.merge({"ticket":ticket,"status":"working","due":due},true)

func _envelope(job: Dictionary,paths: Dictionary,start: int,end: int) -> Dictionary:
	var roots: Array = job.plan.team.duplicate()
	var objects: Array = paths.keys()
	for demand in _keys(job):
		var key: Array = demand.key if demand is Dictionary else demand
		if key[0]=="device": objects.append(key[1])
	for member in objects:
		if member not in roots: roots.append(member)
	return {"actor":job.operator,"from":start,"to":end,"paths":paths,"roots":roots}

func _keys(job: Dictionary) -> Array:
	return _service.reserve.call(job.plan,job.rule,job.index)

func _finish(job: Dictionary, paid: int, effect := [], continuing := false, interruption := "") -> void:
	_uses.cancel_claim.call(_token(job))
	if not job.has("lease"): return
	var actual := {}
	for actor in job.plan.team:
		actual[actor] = job.measures.duplicate() if actor==job.operator and paid>0 else {}
		actual[actor].us = maxi(0,_facts.cursor().at-job.start)
		if actor==job.operator: actual[actor].charge = paid
	var event := {"operator":job.operator,"method":job.plan.method,"automatic":job.plan.has("protection")}
	if interruption!="": event.interruption = interruption
	cost.settle.call(job.expense,actual,effect,event)
	if continuing:
		_uses.stationary.call(_token(job),job.lease)
	else:
		_uses.release.call(_token(job),job.lease)
		job.erase("lease")
	job.erase("expense")

func _receive(granted: bool, generation: int, job: Dictionary, quote: Dictionary, selected: Dictionary) -> String:
	if job.status!="claiming": return "returned"
	if not granted or not cost.hold.call(quote):
		job.status = "blocked"
		_wait_for_release(job)
		return "returned"
	if not job.has("preparation"):
		job.preparation = selected
	job.start = _facts.cursor().at
	job.lease = generation
	job.expense = quote.attempt
	_start(job,_facts.cursor())
	return "accepted" if job.status=="working" else "returned"

func collect(cut: Dictionary) -> void:
	for job in _work.values():
		if _rights.pause.call(_ref(job.id),job.plan.team):
			if job.status in ["working","ready","waiting","blocked","watching"]: _stop(job,"conditional_pause")
			continue
		if job.status=="watching":
			_continue_watch(job,cut)
			continue
		if job.status=="conditional_pause": job.status = "waiting"
		if job.status=="working":
			if not _valid(job,cut): _stop(job,"interrupted")
			continue
		if job.status in ["waiting","ready","blocked"]:
			var before: int = _rights.start_before.call(_ref(job.id),job.plan)
			job.latest = mini(job.get("latest",before),before) if job.status=="blocked" else before
			if cut.at>=job.latest:
				_stop(job,"expired")
				continue
		if job.status=="blocked":
			if not _valid(job,cut):
				_uses.cancel_claim.call(_token(job))
				job.status = "waiting"
			continue
		if job.status not in ["waiting","ready"]: continue
		var info := _method(job.plan,cut)
		if info.is_empty() or info.get("model",job.plan.model)!=job.plan.model:
			job.status = "waiting"
			continue
		if job.get("index",info.index)!=info.index or job.get("epoch",info.epoch)!=info.epoch or job.get("rule",info.rule)!=info.rule:
			job.elapsed = 0
			_clear_preparation(job)
		job.merge(info,true)
		var scope: Dictionary = _rights.step.call(_ref(job.id),job.plan,job.index,cut.at)
		if scope.is_empty():
			job.status = "waiting"
			continue
		job.until = scope.until
		var selected: Dictionary = job.get("preparation",{})
		if not job.has("preparation") and job.elapsed==0:
			var operator: String = job.rule.get("operator",job.plan.team.front())
			selected = preparation.call(operator,scope.qualification_method,job.index,{"duty":job.plan.get("duty","")},cut.at)
		var leg := _leg(job,cut,selected)
		if leg.has("error"):
			_stop(job,"interrupted")
			continue
		var duration: int = leg.duration
		job.reserved_us = duration
		job.latest = mini(scope.start_before,job.until-duration+1)
		if cut.at>=job.latest:
			_stop(job,"expired")
			continue
		if not _valid(job,cut):
			job.status = "waiting"
			continue
		var amounts: Dictionary = _service.step_basis.call(_step_input(job),cut)
		if amounts.is_empty():
			job.status = "waiting"
			continue
		job.operator = job.rule.get("operator",job.plan.team.front())
		var needs := {}
		job.measures = amounts
		for actor in job.plan.team:
			needs[actor] = amounts.duplicate() if actor==job.operator else {}
			needs[actor].us = duration
		job.attempt += 1
		var attempt := JSON.stringify([_ref(job.id),job.revision,job.index,job.attempt])
		var quote: Dictionary = cost.quote.call(_ref(job.id),job.plan,job.index,attempt,needs)
		if quote.is_empty():
			job.status = "waiting"
			continue
		job.status = "claiming"
		var eligible := func(): return job.status=="claiming" and _valid(job,_facts.cursor())
		var paths: Dictionary = leg.motion.get("paths",{})
		var window := _envelope(job,paths,cut.at,cut.at+duration)
		_uses.apply_for.call(_token(job),_keys(job),eligible,_receive.bind(job,quote,selected),quote,{"window":window,"work":_ref(job.id),"step":job.index,"operator":job.operator,"pickup":job.plan.item if _owner=="E3.equipment" and job.rule.steps[job.index].op in ["carry","recover"] and job.plan.get("recipient",job.operator)==job.operator else "","release":job.plan.item if _owner=="E3.equipment" and job.rule.steps[job.index].op in ["drop","deliver"] else ""})

func next_at() -> int:
	var edge := -1
	for job in _work.values():
		if job.status=="watching":
			edge = job.watch_until if edge<0 else mini(edge,job.watch_until)
			continue
		if job.status not in ["waiting","blocked","ready"]: continue
		var until: int = mini(job.plan.until,job.get("latest",job.plan.until))
		edge = until if edge<0 else mini(edge,until)
	return edge

func collect_due(cut: Dictionary) -> Dictionary:
	for job in _work.values():
		if job.status=="watching" and cut.at>=job.watch_until and not job.has("expense"):
			_end_watch(job,"completed")
		if job.status in ["waiting","blocked","ready"] and mini(job.plan.until,job.get("latest",job.plan.until))<=cut.at: _stop(job,"expired")
	return {}

func prepare(ticket: Dictionary, at: int) -> Dictionary:
	var job: Dictionary = _work[ticket.data.job]
	var cut: Dictionary = _facts.cursor()
	if job.status!="working" or (job.due!=at and not ticket.data.has("paths")) or (not ticket.data.has("paths") and not _valid(job,cut)):
		return {"result":{"status":"interrupted","reason":job.get("failure",{}).get("reason","conditions_changed")}}
	var moving: bool = ticket.data.has("paths")
	var draft = _facts.begin(ticket.id,job.rule.get("operator",job.plan.team.front()),"vehicle_step" if _owner=="E3.vehicle" else "equipment_step",cut,str(at) if moving else "")
	draft.record = {"work":_ref(job.id),"expense":job.expense,"actor":draft.subject,"team":job.plan.team.duplicate(),"method":job.plan.method,"step":job.index,"from":ticket.start if moving else job.start,"to":at}
	if not job.get("preparation",{}).is_empty():
		draft.record.preparation = job.preparation.duplicate(true)
		draft.record.preparation_payments = _final_preparation(job)
	if ticket.data.has("paths"):
		if at<=ticket.start: return {"result":{"status":"blocked"}}
		var motion: Dictionary = Travel.move(_facts,ticket,at,draft,cut)
		if motion.has("error"): return {"result":{"status":motion.error}}
		# The interval started with a valid mandate. At its end an expired
		# condition stops further work, not the movement already completed.
		if not _valid(job,cut):
			draft.record.end = true
			draft.record.stopped = true
			_prepared[ticket.id] = {"stopped":true}
			return {"group":draft}
		if at<job.due:
			_prepared[ticket.id] = {"moving":true}
			return {"group":draft,"continue":true}
	if _service.step_basis.call(_step_input(job),cut)!=job.measures:
		return {"result":{"status":"changed_inputs"}}
	if _owner=="E3.equipment" and job.rule.steps[job.index].op in ["fire","intercept"]:
		if not _release_step(job,draft,cut): return {"result":{"status":"interrupted","reason":"release_pose"}}
	_issuing = job
	_mandate += 1
	_contribution = draft
	var contribution: Dictionary
	if _owner=="E3.vehicle":
		if job.has("rear"): draft.record.rear = job.rear.duplicate(true)
		var operation := _step_input(job)
		if ticket.data.has("stationary"):
			var current_positions := _leg(job,cut)
			if current_positions.get("motion",{}).get("stationary")!=ticket.data.stationary: return {"result":{"status":"displaced"}}
			operation.reached = ticket.data.stationary[job.plan.item]
			draft.record.stationary = ticket.data.stationary.duplicate()
			draft.record.zone = job.plan.exit_zone
		if moving:
			operation.reached = preload("../world/trajectory.gd").interpolate(ticket.data.paths[job.plan.item],at).point
			if job.rule.has("boundary"): draft.record.zone = job.plan.exit_zone
		contribution = _service.step.call(operation,draft.key,_include.bind(draft.key,_mandate),cut)
		if not contribution.get("sign",{}).is_empty(): draft.feedback(contribution.sign,cut.at)
		if contribution.get("rescue",false):
			draft.record.outward = "rescue"
			draft.record.active = [draft.subject]
	else:
		var current := _step_input(job)
		current.aim = draft.record.get("aim",{}).duplicate(true)
		contribution = _service.step.call(current,draft.key,_include.bind(draft.key,_mandate),cut)
		if contribution.get("status")=="submitted":
			draft.require("E5")
			if contribution.has("contact"): draft.feedback(contribution.contact,cut.at)
	_contribution = null
	_issuing = {}
	if contribution.status!="submitted":
		job.failure = {"step":job.index,"at":at,"reason":contribution.status}
		return {"result":contribution}
	var devices: Array = job.plan.get("tools",{}).values()
	if _owner=="E3.equipment" and job.rule.steps[job.index].op in ["carry","recover"] and job.plan.get("recipient",job.operator)==job.operator:
		devices.append(job.plan.item)
	for item in devices:
		if not _keys(job).any(func(k):return (k.key if k is Dictionary else k)==["device",item]): continue
		var use: Dictionary = _uses.redeem_tool.call(draft.key,job.operator,item,_ref(job.id),job.index,cut,job.lease,_token(job))
		if use.status=="ok": draft.include(use.part)
		elif use.status!="free": return {"result":{"status":"interrupted"}}
	draft.record.debit = contribution.cost
	var worked_us: int = job.elapsed+at-job.start-_preparation_left(job)
	if worked_us>0:
		draft.record.practice_work = {"branch":practice_branch,"step":job.index,
			"method":{"family":_family(),"model":job.plan.model,"method":job.plan.method,"version":job.plan.version},
			"context":{"duty":job.plan.get("duty","")},"us":worked_us}
		contribution.practice = true
	for actor in job.plan.team:
		var effort = _facts.begin(draft.key,actor,"work_contact",cut)
		effort.feedback({"sensation":"effort","intensity":job.rule.steps[job.index].get("effort",1.0),
			"action_trace":{"action":_ref(job.id),"outcome":"effort","step":job.index,"version":job.revision,"attempt":job.attempt}},at)
		draft.include(effort)
	_prepared[ticket.id] = contribution
	return {"group":draft}

func settled(ticket: Dictionary, reply: Dictionary) -> void:
	var job: Dictionary = _work[ticket.data.job]
	var outcome: Dictionary = _prepared.get(ticket.id,{})
	_prepared.erase(ticket.id)
	if reply.status!="applied":
		_stop(job,"interrupted")
		return
	if outcome.has("stopped") or reply.get("physical",{}).has("stopped"):
		job.get_or_add("stops",[]).append(reply.effect)
		# The position is real. The removed E5/H3 contributions are not.
		_stop(job,"interrupted")
		job.elapsed = 0
		if not outcome.has("stopped"): job.failure = {"step":job.index,"at":reply.at,"reason":"physical_stop"}
		reply.status = "interrupted"
		return
	if outcome.has("moving"): return
	if _service.has("confirm"): _service.confirm.call(outcome.emission,reply)
	var watch := job.plan.has("protection") and job.index+1==job.rule.steps.size()
	var practice: bool = outcome.get("practice",false)
	var entry := {"effect":reply.effect,"step":job.index,"charge":outcome.cost,"practice":practice}
	if practice and not practice_recorded.call(reply.effect):
		_practice_pending.append(reply.effect.duplicate())
	var selected: Dictionary = job.get("preparation",{})
	if not selected.is_empty():
		entry.preparation = selected
		entry.preparation_payments = _final_preparation(job)
		entry.finished = reply.at
	_finish(job,outcome.cost,reply.effect,watch)
	job.log.append(entry)
	_clear_preparation(job)
	job.spent += outcome.cost
	job.elapsed = 0
	job.epoch = outcome.epoch
	if watch:
		job.status = "watching"
		job.watch_until = _watch_end(job.until,job.plan.protection.until)
		job.watch = {"id":job.id,"until":job.watch_until,"revision":job.revision,"item":job.plan.item,"index":job.index,"epoch":job.epoch,"activation":reply.effect.duplicate()}
		var usage := {"spent":0,"shots":0}
		for entry in job.get("payments",[]):
			if entry.revision!=job.revision: continue
			usage.spent += entry.order.cost
			usage.shots += int(entry.order.stage=="release")
		if not _uses.narrow.call(_token(job),job.lease,_device(job)) or not _service.watch.call(_step_input(job),job.watch,reply,usage):
			_end_watch(job,"inactive")
		return
	job.index += 1
	job.status = "ready"
	job.erase("latest")
	if job.index==job.rule.steps.size():
		job.status = "completed"
		_rights.stop.call(_ref(job.id))

func _settle_practice(_point: Dictionary, _round: int) -> String:
	for receipt in _practice_pending.duplicate():
		if not practice_recorded.call(receipt):
			return "E3/practice_receipt"
		_practice_pending.erase(receipt)
	return ""

func handoffs(cut: Dictionary) -> Array:
	var groups := []
	for job in _work.values():
		if job.status!="completed" or job.log.is_empty(): continue
		if not job.plan.has("exit_zone") and not job.plan.has("rear_post"): continue
		var basis: Dictionary = _service.handoff.call(job.plan.item,job.log.back().effect,cut)
		if basis.is_empty(): continue
		if basis.get("zone")!=job.plan.get("exit_zone") or basis.get("rear")!=job.plan.get("rear_post"): continue
		if basis.has("zone"):
			var attempt := JSON.stringify([_ref(job.id),job.revision,job.index-1,job.attempt])
			if not _rights.vehicle_exit.call(attempt,basis.effect,job.plan,cut.at): continue
		basis.work = _ref(job.id)
		groups.append(basis)
	return groups

func requires_movement(ticket: Dictionary) -> bool:
	var job: Dictionary = _work.get(ticket.data.job,{})
	return job.get("status")=="working" and job.rule.steps[job.index].effect in ["drive","tow"]

func reservation_valid(ticket: Dictionary) -> bool:
	var job: Dictionary = _work.get(ticket.data.job,{})
	if job.get("status")!="working" or job.ticket.id!=ticket.id or job.start>ticket.start or ticket.due!=job.due: return false
	var step: Dictionary = job.rule.steps[job.index]
	if step.effect not in ["drive","tow"]: return false
	var cut: Dictionary = _facts.cursor()
	if cut.at!=ticket.start or cut.at>ticket.due or not ticket.data.get("start_seq") is int: return false
	var launch := {"run":cut.run,"seq":ticket.data.start_seq,"at":job.start}
	var original := _leg(job,launch)
	if original.has("error") or original.duration!=job.reserved_us or job.start+original.duration!=ticket.due: return false
	for field in ["paths","direction","rule"]:
		if ticket.data.get(field)!=original.motion.get(field): return false
	for body in original.motion.paths:
		var actual: Dictionary = _facts.read(body,["placement"],cut).get("facts",{})
		var predicted: Dictionary = preload("../world/trajectory.gd").interpolate(original.motion.paths[body],cut.at)
		if actual.get("placement")!=preload("../world/trajectory.gd").placement(predicted): return false
	return true

func physical_paths(ticket: Dictionary) -> Dictionary:
	return ticket.data.get("paths",{}).duplicate(true)

func limit(ticket: Dictionary,start: int,through: int,_peers: Array) -> int:
	return _motion.call(ticket.data.paths,start,through,ticket.data.direction,ticket.data.rule)

func capture() -> Dictionary:
	var jobs := _work.duplicate(true)
	for job in jobs.values():
		if job.has("ticket"):
			job.ticket.erase("run")
	return {"version":4 if _owner=="E3.equipment" else 3,"jobs":jobs}

var prior_claims := false

func restore(state: Dictionary) -> bool:
	if not state.get("jobs") is Dictionary: return false
	if state.get("version") not in [3,4] and not state.jobs.is_empty(): return false
	_work = state.jobs.duplicate(true)
	for job in _work.values():
		if job.status=="watching":
			if _owner!="E3.equipment" or state.version!=4 or not _uses.recover.call(_token(job),_device(job),job.lease): return false
		if job.status=="blocked": _wait_for_release(job)
		if job.status=="working":
			var actual: Dictionary = _agenda.result(job.ticket.id)
			if actual.status!="pending" or actual.generation!=job.ticket.generation or actual.due!=job.due:
				return false
			job.ticket = actual
			var info := _method(job.plan,_facts.cursor())
			if prior_claims and _owner=="E3.equipment" and info.has("rule") and info.rule.has("supporting_station"):
				var previous: Dictionary = info.rule.duplicate(true)
				var required: Array = previous.steps[info.index].resources
				for support in previous.supporting_station.tools:
					for name in support.mode.resources:
						if name not in required: required.append(name)
				if previous!=job.rule: return false
				job.rule = info.rule
			if info.get("rule")!=job.rule or info.get("index")!=job.index or info.get("epoch")!=job.epoch:
				return false
			var ticket: Dictionary = _agenda.pending_work().get(job.ticket.id,{})
			if ticket.is_empty(): return false
			var window := _envelope(job,ticket.data.get("paths",{}),job.start,job.due)
			var rule := {"window":window,"origin":_facts.at_time(job.start),"work":_ref(job.id),"step":job.index,"operator":job.operator,
				"pickup":job.plan.item if _owner=="E3.equipment" and job.rule.steps[job.index].op in ["carry","recover"] and job.plan.get("recipient",job.operator)==job.operator else "",
				"release":job.plan.item if _owner=="E3.equipment" and job.rule.steps[job.index].op in ["drop","deliver"] else ""}
			if not _uses.recover_window.call(_token(job),_keys(job),job.get("lease",0),rule):
				return false
	return true

func preparation_evidence(saved: Dictionary, point: Dictionary, verify: Callable, paid: Callable) -> bool:
	for job in saved.jobs.values():
		var work := _ref(job.id)
		var used := {}
		for past in job.log:
			if not past.has("preparation"): continue
			var record: Dictionary = past.preparation
			if record.get("step")!=past.step or not verify.call(record,point):
				return false
			if not past.get("finished") is int or past.finished>point.at:
				return false
			if not _valid_preparation_payments(past.get("preparation_payments",[]),record,work,record.duration_us,past.finished,used,point,paid):
				return false
		var record: Dictionary = job.get("preparation",{})
		if record.is_empty():
			continue
		if record.get("actor")!=job.operator or record.get("step")!=job.index or record.get("context")!={"duty":job.plan.get("duty","")}:
			return false
		var method: Dictionary = record.get("method",{})
		if method.get("family")!=_family() or method.get("method")!=job.plan.method or method.get("model")!=job.plan.model or method.get("version")!=job.plan.version:
			return false
		if not verify.call(record,point):
			return false
		var prepared: int = job.get("prepared_us",0)
		if prepared<0 or prepared>record.duration_us:
			return false
		var through: int = job.start if job.status=="working" else point.at
		if not _valid_preparation_payments(job.get("preparation_payments",[]),record,work,prepared,through,used,point,paid):
			return false
		if job.status=="working":
			var payment := {"expense":job.expense,"start":job.start,"us":record.duration_us-prepared}
			if record.source.at>job.start or used.has(job.expense) or not _preparation_charge(point,work,record,payment,point.at,true,paid):
				return false
			if job.due-job.start!=job.rule.steps[job.index].duration-job.elapsed+payment.us:
				return false
	return true

static func _valid_preparation_payments(payments: Array, record: Dictionary, work: String, expected: int, through: int, used: Dictionary, point: Dictionary, verify: Callable) -> bool:
	var end: int = record.source.at
	var credited := 0
	for row in payments:
		if not row is Dictionary or not row.get("expense") is String or not row.get("start") is int or not row.get("us") is int:
			return false
		if row.us<=0 or row.start<end or row.us>expected-credited or row.us>through-row.start or used.has(row.expense):
			return false
		if not _preparation_charge(point,work,record,row,through,false,verify):
			return false
		used[row.expense] = true
		end = row.start+row.us
		credited += row.us
	return credited==expected

static func _preparation_charge(point: Dictionary, work: String, record: Dictionary, payment: Dictionary, through: int, pending: bool, verify: Callable) -> bool:
	return verify.call(point,{"preparation":payment,"pending":pending,"through":through,"method":record.method,"actor":record.actor,
		"index":record.step,"id":work})

func close() -> void:
	_closed = true
	_rights.clear()
	_uses.clear()
	_service.clear()
	_motion = Callable()
	station_use = Callable()
	paid_step = Callable()
	_reach = Callable()
	_facts = null

func _wait_for_release(job: Dictionary) -> void:
	var notify := func():
		if job.status=="blocked": job.status = "waiting"
	_uses.listen.call(_token(job),_keys(job),notify)

func action_stage(id: String, actor: String) -> Dictionary:
	var work: Dictionary = _work.get(id,{})
	if not work.has("index") or actor not in work.plan.team or work.status in ["completed","cancelled","expired","paused"]: return {}
	return {"step":work.index,"support":false}

# A confirmed enable releases the crew. Each further irreversible use is
# priced separately; approval of the switch is never a reusable debit.
var pending_payment := false

static func _device(job: Dictionary) -> Array:
	return [["device",job.plan.item]]

# D1 includes the last authorized instant. The chosen device interval
# ends at its first excluded instant. Convert only at this boundary.
static func _watch_end(last: int,until: int) -> int:
	return last+1 if last<until else until

func _authorized_until(job: Dictionary,cut: Dictionary) -> int:
	var scope: Dictionary = _rights.step.call(_ref(job.id),job.plan,job.index,cut.at)
	if scope.is_empty() or not scope.appointments.has(job.operator): return -1
	return mini(job.watch_until,_watch_end(scope.until,job.plan.protection.until))

func _authorized(job: Dictionary,cut: Dictionary) -> bool:
	return _authorized_until(job,cut)>cut.at

func _continue_watch(job: Dictionary,cut: Dictionary) -> void:
	if job.get("rejected",false) or not _authorized(job,cut) or not _uses.retained.call(_token(job),job.lease,_device(job)):
		_end_watch(job,"expired")
		return
	if job.has("expense"):
		if job.pending_use.due>=_authorized_until(job,cut) or not cost.current.call(job.expense) or not _service.holding.call(job.watch,cut):
			_end_watch(job,"interrupted")
		return
	if job.has("pending_step"): return
	var order: Dictionary = _service.order.call(job.watch,cut)
	if order.has("wait"):
		if order.wait>job.watch_until or cut.at>=job.watch_until: _end_watch(job,"completed")
		return
	if order.has("error"):
		_end_watch(job,"completed" if order.error=="complete" else "inactive")
		return
	if order.due>=_authorized_until(job,cut):
		_end_watch(job,"completed")
		return
	job.attempt += 1
	var attempt := JSON.stringify([_ref(job.id),job.revision,job.index,job.attempt,order.stage])
	var demands := _price(job.operator,job.plan.item,order)
	var quote: Dictionary = cost.quote.call(_ref(job.id),job.plan,job.index,attempt,demands)
	if quote.is_empty():
		_end_watch(job,"budget")
		return
	job.pending_step = order
	var eligible := func():
		return job.status=="watching" and job.get("pending_step")==order and _authorized(job,_facts.cursor()) and _uses.retained.call(_token(job),job.lease,_device(job))
	_uses.request.call(_token(job),_device(job),eligible,_accept_step.bind(job,quote,demands),quote)

func _accept_step(granted: bool,generation: int,job: Dictionary,quote: Dictionary,demands: Dictionary) -> String:
	if job.status!="watching" or not job.has("pending_step"): return "returned"
	var order: Dictionary = job.pending_step
	job.erase("pending_step")
	if not granted or not cost.hold.call(quote):
		job.rejected = true
		_service.cease.call(job.watch)
		return "returned"
	job.lease = generation
	job.expense = quote.attempt
	job.payment = demands
	job.pending_use = order
	if not _service.reserve_step.call(job.watch,order):
		job.rejected = true
		_service.cease.call(job.watch)
	return "accepted"

func defense_step(order: Dictionary,cut: Dictionary) -> Dictionary:
	var job: Dictionary = _work.get(order.watch.id,{})
	if _closed or job.get("status")!="watching" or job.watch!=order.watch or cut!=_facts.cursor(): return {}
	if order.get("window",false):
		if job.get("rejected",false) or not _uses.retained.call(_token(job),job.lease,_device(job)): return {"until":cut.at}
		return {"until":_authorized_until(job,cut)}
	if job.get("pending_use")!=order.stage: return {}
	if order.has("effect"):
		var paid: bool = not order.effect.is_empty()
		if paid and not paid_step.call(order.effect,job.watch,job.pending_use,job.expense,job.lease): return {}
		if not cost.settle.call(job.expense,job.payment if paid else {},order.effect):
			pending_payment = true
			return {}
		if paid:
			job.spent += job.pending_use.cost
			job.get_or_add("payments",[]).append({"order":job.pending_use,"revision":job.revision,"effect":order.effect.duplicate(),"expense":job.expense,"lease":job.lease,"watch":job.watch.duplicate(true),"operator":job.operator})
		for key in ["expense","pending_use","payment"]: job.erase(key)
		pending_payment = false
		return {"settled":true}
	if cut.at!=order.stage.due or not _authorized(job,cut) or not cost.current.call(job.expense) or not _uses.retained.call(_token(job),job.lease,_device(job)): return {}
	return {"lease":job.lease,"expense":job.expense,"scope":job.plan.protection.duplicate(true),"maximum":order.stage.cost}

func _end_watch(job: Dictionary,status: String) -> void:
	if pending_payment: return
	if job.rule.steps[job.index].op in ["fire","intercept"]: status = "completed"
	_uses.cancel_claim.call(_token(job))
	_service.cease.call(job.watch)
	if job.has("expense"): cost.settle.call(job.expense,{},[])
	_uses.release.call(_token(job),job.lease)
	for field in ["lease","watch","watch_until","pending_use","expense","payment","pending_step","rejected"]: job.erase(field)
	job.status = status
	if status=="completed": _rights.stop.call(_ref(job.id))

func watch_evidence() -> Dictionary:
	var watches := {}
	for job in _work.values():
		if job.status!="watching": continue
		if job.has("pending_step") or watches.has(job.plan.item) or not job.has("watch"): return {}
		var usage := {"spent":0,"shots":0,"action":_step_input(job),"watch":job.watch,"order":job.get("pending_use",{})}
		for paid in job.get("payments",[]):
			if paid.revision==job.revision:
				usage.spent += paid.order.cost
				usage.shots += int(paid.order.stage=="release")
		watches[job.plan.item] = usage
	return {"watches":watches}

static func _price(operator: String,item: String,order: Dictionary) -> Dictionary:
	return {operator:{"charge":order.cost,"count":int(order.stage=="release"),"mode/"+item:order.cost}}

func confirmed_watches(point: Dictionary,proof: Callable) -> bool:
	for job in _work.values():
		for paid in job.get("payments",[]):
			if not paid.has("watch") or paid.watch.id!=job.id or paid.watch.item!=job.plan.item or paid.watch.revision!=paid.revision: return false
			var stamp: Dictionary = paid.watch
			if not job.log.any(func(row): return row.effect==stamp.activation and row.step==stamp.index): return false
			var query := {"id":_ref(job.id),"index":stamp.index,"spent":paid.expense,"effect":paid.effect,
				"demands":_price(paid.operator,stamp.item,paid.order)}
			if not proof.call(point,query): return false
		if job.status!="watching": continue
		if job.log.is_empty() or not _uses.retained.call(_token(job),job.lease,_device(job)): return false
		var expected := {"id":job.id,"item":job.plan.item,"until":_watch_end(job.until,job.plan.protection.until),
			"revision":job.revision,"index":job.index,"epoch":job.epoch,"activation":job.log.back().effect}
		if job.watch!=expected or job.watch_until!=expected.until or job.log.back().step!=job.index: return false
		var query := {"id":_ref(job.id),"index":job.index,"watch":job.plan,"operator":job.operator,"until":expected.until}
		if job.has("pending_use"):
			var order: Dictionary = job.pending_use
			query.expense = job.expense
			query.due = order.due
			query.demands = _price(job.operator,job.plan.item,order)
			if query.demands!=job.payment: return false
		if not proof.call(point,query): return false
	return true
