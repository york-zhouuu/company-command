extends RefCounted
var view: Callable
var cost: Dictionary
var physical: Callable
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

func input_for(proof: Dictionary, role: String) -> Callable:
	var grant: Dictionary = _rights.grant.call(proof,role)
	if grant.is_empty():
		return Callable()
	return choose.bind(proof.duplicate(true),role,grant.actor,grant.term)

func _ref(id: String) -> String:
	return _owner+"/"+id

func choose(op: String, id: String, revision: int, request: Dictionary, proof: Dictionary, role: String, actor: String, term: int) -> Dictionary:
	if _closed or not _facts.accepting_input() or id=="" or revision<1 or not Values.plain(request): return {"status":"obsolete"}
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
	if not job.is_empty():
		if not member and (not choice.get("reply",false) or not _rights.invited.call(ref,plan,choice.get("invitation"),grant)): return {"status":"invitation_required"}
		if job.status=="completed" or version<job.revision or job.plan.item!=plan.item: return {"status":"obsolete"}
		if version==job.revision and job.plan!=plan: return {"status":"conflict"}
		if version>job.revision and (op=="agree" or job.status=="working"): return {"status":"changed_work"}
	if plan.has("backup"):
		var permit: Dictionary = plan.backup
		if not permit.get("target") is Dictionary or not permit.get("channel") is String or not permit.get("modes") is Array or not permit.get("until") is int or permit.until<=_facts.cursor().at or permit.get("time",-1)<0 or permit.get("remaining",-1)<0 or permit.get("risk",-1)<0: return {"status":"invalid_authorization"}
	var result: String = _rights.submit.call(_family(),ref,revision,plan,choice,proof,role,op)
	if result!="recorded": return {"status":result}
	if job.is_empty():
		job = {"id":id,"elapsed":0,"spent":0,"log":[],"attempt":0,"status":"waiting"}
		_work[id] = job
	if job.get("revision")!=version:
		if job.has("plan"):
			_uses.cancel_claim.call(_token(job))
			for field in ["team","method","tools","direction","frame","station","operator","operators"]:
				if job.plan.get(field)!=plan.get(field): job.elapsed = 0
		job.merge({"revision":version,"plan":plan.duplicate(true),"status":"waiting"},true)
	if op in ["resume","take_over"] and job.status!="working": job.status = "waiting"
	return {"status":result,"revision":version}

func _family() -> String:
	return "vehicle" if _motion.is_valid() else "equipment"

func _token(job: Dictionary) -> String:
	return JSON.stringify([_owner,job.id,job.revision])

func _step_input(job: Dictionary) -> Dictionary:
	var view := {}
	for key in ["id","revision","epoch","index"]:
		view[key] = job[key]
	view.plan = {}
	for key in ["item","model","team","method","station","operator","operators","tools","materials","socket","recipient","tractor","destination","version","direction","frame"]:
		if job.plan.has(key): view.plan[key] = job.plan[key]
	if job.plan.has("backup"): view.plan.backup = true
	view.rule = job.rule.duplicate()
	view.rule.steps = {job.index:job.rule.steps[job.index]}
	view.step_count = job.rule.steps.size()
	if job.has("backup_authority"): view.backup_authority = job.backup_authority
	return view.duplicate(true)

func _method(plan: Dictionary, cut: Dictionary) -> Dictionary:
	var info: Dictionary = _service.method.call(plan,cut)
	if info.is_empty() or _owner!="E3.equipment": return info
	info.rule.operator = plan.get("operators",{}).get(info.index,plan.get("operator",plan.team.front()))
	return info

func _valid(job: Dictionary, cut: Dictionary) -> bool:
	if job.has("expense") and not cost.current.call(job.expense): return false
	var operator: String = job.rule.get("operator",job.plan.team.front())
	var scope: Dictionary = _rights.step.call(_ref(job.id),job.plan,job.index,cut.at)
	if scope.is_empty() or not scope.appointments.has(operator): return false
	if operator!=job.plan.get("operators",{}).get(job.index,job.plan.get("operator",job.plan.team.front())): return false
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
	if job.status=="working":
		_agenda.cancel(job.ticket)
		var step: Dictionary = job.rule.steps[job.index]
		if step.get("resumable",false):
			job.elapsed = mini(step.duration-1,job.elapsed+maxi(0,_facts.cursor().at-job.start))
		else:
			job.elapsed = 0
	_finish(job,0)
	job.status = state

func _start(job: Dictionary, cut: Dictionary) -> void:
	if not _valid(job,cut):
		_stop(job,"interrupted")
		return
	var duration: int = job.rule.steps[job.index].duration
	var due: int = cut.at+duration-job.elapsed
	if due>job.until:
		_stop(job,"expired")
		return
	var key := JSON.stringify([job.id,job.revision,job.index,job.attempt])
	if _owner=="E3.vehicle": key = _owner+"/"+key
	var state := {"job":job.id}
	if _motion.is_valid():
		var motion: Dictionary = Travel.plan(_facts,job,cut,due)
		if motion.has("error"):
			_stop(job,"interrupted")
			return
		state.merge(motion)
	var ticket: Dictionary = _agenda.plan(key,0,due,state,state.has("paths"))
	if ticket.status!="scheduled":
		_stop(job,"interrupted")
		return
	job.merge({"ticket":ticket,"start":cut.at,"status":"working","due":due},true)

func _keys(job: Dictionary) -> Array:
	return _service.reserve.call(job.plan,job.rule,job.index)

func _finish(job: Dictionary, paid: int, effect := []) -> void:
	_uses.cancel_claim.call(_token(job))
	if not job.has("lease"): return
	var actual := {}
	for actor in job.plan.team:
		actual[actor] = job.measures.duplicate() if actor==job.operator and paid>0 else {}
		actual[actor].us = maxi(0,_facts.cursor().at-job.started)
		if actor==job.operator: actual[actor].charge = paid
	cost.settle.call(job.expense,actual,effect)
	_uses.release.call(_token(job),job.lease)
	job.erase("lease")
	job.erase("expense")

func _receive(granted: bool, generation: int, job: Dictionary, quote: Dictionary) -> String:
	if job.status!="claiming": return "returned"
	if not granted or not cost.hold.call(quote):
		job.status = "blocked"
		_wait_for_release(job)
		return "returned"
	job.started = _facts.cursor().at
	job.lease = generation
	job.expense = quote.attempt
	_start(job,_facts.cursor())
	return "accepted" if job.status=="working" else "returned"

func collect(cut: Dictionary) -> void:
	for job in _work.values():
		if _rights.pause.call(_ref(job.id),job.plan.team):
			if job.status in ["working","ready","waiting","blocked"]: _stop(job,"conditional_pause")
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
		var info: Dictionary = _method(job.plan,cut)
		if info.is_empty() or info.get("model",job.plan.model)!=job.plan.model:
			job.status = "waiting"
			continue
		if job.get("index",info.index)!=info.index or job.get("epoch",info.epoch)!=info.epoch or job.get("rule",info.rule)!=info.rule:
			job.elapsed = 0
		job.merge(info,true)
		var scope: Dictionary = _rights.step.call(_ref(job.id),job.plan,job.index,cut.at)
		if scope.is_empty():
			job.status = "waiting"
			continue
		job.until = scope.until
		var step: Dictionary = job.rule.steps[job.index]
		var duration: int = step.duration-job.elapsed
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
		_uses.request.call(_token(job),_keys(job),eligible,_receive.bind(job,quote),quote)

func next_at() -> int:
	var edge := -1
	for job in _work.values():
		if job.status not in ["waiting","blocked","ready"]: continue
		var until: int = mini(job.plan.until,job.get("latest",job.plan.until))
		edge = until if edge<0 else mini(edge,until)
	return edge

func collect_due(cut: Dictionary) -> Dictionary:
	for job in _work.values():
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
	_issuing = job
	_mandate += 1
	_contribution = draft
	var contribution: Dictionary
	if _owner=="E3.vehicle":
		contribution = _service.step.call(_step_input(job),draft.key,_include.bind(draft.key,_mandate),cut)
		if not contribution.get("sign",{}).is_empty(): draft.feedback(contribution.sign,cut.at)
		if contribution.get("rescue",false):
			draft.record.outward = "rescue"
			draft.record.active = [draft.subject]
	else:
		var current := _step_input(job)
		contribution = _service.step.call(current,draft.key,_include.bind(draft.key,_mandate),cut)
		if contribution.get("status")=="submitted":
			draft.require("E5")
			if contribution.has("contact"): draft.feedback(contribution.contact,cut.at)
	_contribution = null
	_issuing = {}
	if contribution.status!="submitted":
		job.failure = {"step":job.index,"at":at,"reason":contribution.status}
		return {"result":contribution}
	draft.record.debit = contribution.cost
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
	_finish(job,outcome.cost,reply.effect)
	job.log.append({"effect":reply.effect,"step":job.index,"charge":outcome.cost})
	job.spent += outcome.cost
	job.elapsed = 0
	job.epoch = outcome.epoch
	job.index += 1
	job.status = "ready"
	job.erase("latest")
	if job.index==job.rule.steps.size():
		job.status = "completed"
		_rights.stop.call(_ref(job.id))

func requires_movement(ticket: Dictionary) -> bool:
	var job: Dictionary = _work.get(ticket.data.job,{})
	return job.get("status")=="working" and job.rule.steps[job.index].effect in ["drive","tow"]

func reservation_valid(ticket: Dictionary) -> bool:
	var job: Dictionary = _work.get(ticket.data.job,{})
	if job.get("status")!="working" or job.ticket.id!=ticket.id or job.start>ticket.start or ticket.due!=job.due: return false
	var step: Dictionary = job.rule.steps[job.index]
	if step.effect not in ["drive","tow"]: return false
	var paths: Dictionary = ticket.data.get("paths",{})
	var bodies := [job.plan.item]
	if step.effect=="tow": bodies.append(job.plan.tractor)
	if paths.size()!=bodies.size(): return false
	var delta := Vector3.ZERO
	for body in bodies:
		var path: Array = paths.get(body,[])
		if path.size()!=2 or not preload("../world/trajectory.gd").valid(path) or path.front().at!=job.start or path.back().at!=job.due: return false
		var cut: Dictionary = _facts.cursor()
		if cut.at<ticket.start or cut.at>ticket.due: return false
		var actual: Dictionary = _facts.read(body,["placement"],cut).get("facts",{})
		var predicted: Dictionary = preload("../world/trajectory.gd").interpolate(path,cut.at)
		if actual.get("placement")!=preload("../world/trajectory.gd").placement(predicted): return false
		var distance: Vector3 = path.back().point-path.front().point
		if body==job.plan.item:
			if path.back().point!=job.plan.destination and not path.back().point.is_equal_approx(job.plan.destination): return false
			delta = distance
		elif not distance.is_equal_approx(delta): return false
	return ticket.data.direction.is_equal_approx(delta.normalized()) and ticket.data.rule=={"speed":step.speed,"tolerance":step.get("tolerance",0.001)}

func physical_paths(ticket: Dictionary) -> Dictionary:
	return ticket.data.get("paths",{}).duplicate(true)

func limit(ticket: Dictionary,start: int,through: int,_peers: Array) -> int:
	return _motion.call(ticket.data.paths,start,through,ticket.data.direction,ticket.data.rule)

func capture() -> Dictionary:
	var jobs := _work.duplicate(true)
	for job in jobs.values():
		if job.has("ticket"):
			job.ticket.erase("run")
	return {"version":3,"jobs":jobs}

func restore(state: Dictionary) -> bool:
	if not state.get("jobs") is Dictionary: return false
	if state.get("version")!=3 and not state.jobs.is_empty(): return false
	_work = state.jobs.duplicate(true)
	for job in _work.values():
		if job.status=="blocked": _wait_for_release(job)
		if job.status=="working":
			var actual: Dictionary = _agenda.result(job.ticket.id)
			if actual.status!="pending" or actual.generation!=job.ticket.generation or actual.due!=job.due:
				return false
			job.ticket = actual
			var info: Dictionary = _method(job.plan,_facts.cursor())
			if info.get("rule")!=job.rule or info.get("index")!=job.index or info.get("epoch")!=job.epoch:
				return false
			if not _uses.recover.call(_token(job),_keys(job),job.get("lease",0)):
				return false
	return true

func close() -> void:
	_closed = true
	_rights.clear()
	_uses.clear()
	_service.clear()
	_motion = Callable()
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
