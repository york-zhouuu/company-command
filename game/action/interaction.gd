extends "../runtime/work.gd"
## E3. A choice can last longer than a step, a lease or a physical cut.
## A control is acquired only after the world acknowledges the joint act.
const Choice = preload("interaction_choice.gd")
const Limits = preload("../people/sensory_limits.gd")
const Point = preload("../world/point.gd")
var specialists := {}
var rights: Dictionary
var uses: Dictionary
var costs: Dictionary
var terms: Callable
var contact: Callable
var operation: Callable
var measure: Callable
var anatomy: Callable
var tool: Callable
var supply: Callable
var known: Callable
var local_basis: Callable
var feedback
var _walk
var _jobs := {}

var _serial := 0
var _issue := ""

func install(reader, queue, access: Dictionary, walking) -> void:
	bind(reader,queue.bind("E3.interact",self))
	queue.before_observation(self)
	_walk = walking
	rights = access.rights
	uses = access.uses
	costs = access.costs
	terms = access.terms
	contact = access.contact
	operation = access.operation
	measure = access.measure
	anatomy = access.anatomy
	tool = access.tool
	supply = access.supply
	known = access.known
	local_basis = access.local_basis
	feedback = access.feedback

func input_for(proof: Dictionary, role: String) -> Callable:
	var grant: Dictionary = rights.grant.call(proof,role)
	if grant.is_empty(): return Callable()
	return _input.bind(proof.duplicate(true),role,grant.actor,grant.term)

func _input(op: String, name: String, revision: int, request: Dictionary, proof: Dictionary, role: String, actor: String, term: int) -> Dictionary:
	if facts==null or not facts.accepting_input(): return {"status":"unavailable"}
	var grant: Dictionary = rights.grant.call(proof,role)
	if grant.get("actor")!=actor or grant.term!=term: return {"status":"expired"}
	if name.is_empty() or revision<1 or not preload("../world/contract.gd").plain(request): return {"status":"invalid_request"}
	var initiator: String = request.get("initiator",request.get("plan",{}).get("actor",actor))
	var id := "E3.interact/"+JSON.stringify([initiator,name])
	if initiator!=actor and not rights.owner.call(id,actor,term) and rights.trace.call(id,actor,term).is_empty():
		var offered: Dictionary = request.get("plan",{})
		if not offered.has_all(["team","subject"]) or not rights.invited.call(id,offered,request.get("invitation",request.get("choice",{}).get("invitation")),grant): return {"status":"unknown"}
	if op=="proposal":
		var text: String = rights.proposal.call(id,request.get("recipient",""),grant)
		return {"status":"unknown"} if text=="" else {"status":"draft","text":text}
	if op=="progress":
		var trace: Dictionary = rights.trace.call(id,actor,term)
		if trace.is_empty() or revision not in trace.filter.versions: return {"status":"unknown"}
		return {"status":"recorded","observations":known.call(actor,term,trace.filter,trace.after)}
	var prior: String = rights.prior.call(id,revision,op,request,grant)
	if not prior.is_empty(): return {"status":prior}
	var job: Dictionary = _jobs.get(id,{})
	if op=="decline":
		return {"status":rights.decline.call(id,request.get("plan",{}),request.get("invitation"),revision,grant)}
	if op=="cancel":
		# The actor can withdraw their own yet-to-arrive decision. Never
		# reveal or interrupt another appointment's current work.
		var active_owner: bool = rights.owner.call(id,actor,term)
		var result: String = rights.submit.call("interaction",id,revision,{},{},proof,role,op)
		if result=="withdrawn" and active_owner and not job.is_empty() and actor in job.plan.team: job.abort = true
		return {"status":result}
	if not job.is_empty() and op=="resume" and actor in job.plan.team:
		if not rights.resume_control.call(id,actor,term,revision,request): return {"status":"obsolete"}
		job.get("paused",{}).erase(actor)
		if job.status=="paused": job.status = "ready"
		return {"status":"recorded"}
	if job.is_empty() and op in ["pause","pause_hold","resume"] and rights.owner.call(id,actor,term):
		var branch: String = rights.specialist.call(id,actor,term,revision,op,request)
		if branch=="": return {"status":"unknown"}
		if op=="resume": specialists[branch+"_resume"].call(id)
		return {"status":"recorded"}
	if op in ["pause","pause_hold"]:
		if not rights.owner.call(id,actor,term) or job.is_empty() or actor not in job.plan.team: return {"status":"unknown"}
		if not rights.suspend.call(id,actor,term,revision,job.plan,op): return {"status":"expired"}
		job.get_or_add("paused",{})[actor] = op=="pause_hold"
		return {"status":"recorded"}
	if op not in ["agree","resume","take_over","handover"] or not request.get("plan") is Dictionary or not request.get("choice") is Dictionary:
		return {"status":"invalid_request"}
	var plan: Dictionary = request.plan
	if actor not in plan.get("team",[]) or not plan.has("actor"): return {"status":"invalid_team"}
	var transfer: bool = not job.is_empty() and plan!=job.plan and job.plan.get("handover",[])==plan.team
	if transfer and ((actor!=job.plan.actor and not request.choice.has("invitation")) or job.status!="working"): return {"status":"unconfirmed"}
	if not job.is_empty() and plan!=job.plan and not transfer: return {"status":"active"}
	if job.is_empty() and (plan.actor!=actor or initiator!=actor): return {"status":"unconfirmed"}
	var reply: String = rights.submit.call("interaction",id,revision,plan,request.choice,proof,role,op)
	if reply=="recorded":
		if job.is_empty():
			job = _create(id,plan,false)
		if transfer: job.replacement = plan.duplicate(true)
		job.get("paused",{}).erase(actor)
		if job.status=="occupied": changed(id)
		if job.status in ["waiting","paused"]: job.status = "ready"
	return {"status":reply}

func _create(id: String, plan: Dictionary, child: bool) -> Dictionary:
	var job := {"id":id,"plan":plan.duplicate(true),"child":child,"status":"ready","index":0,"elapsed":0,"attempt":0,"arrived":false}
	_jobs[id] = job
	return job

func opening(id: String, actor: String, region: AABB, during := 0) -> bool:
	if _jobs.has(id): return _jobs[id].child
	var cut: Dictionary = facts.cursor()
	var scope: Dictionary = rights.segment.call(id,actor,"opening",0,cut.at)
	if scope.is_empty() or scope.during!=during: return false
	var rev: int = scope.signatures[actor][1]
	var where: Dictionary = rights.locate.call(id,actor,rev,true)
	var point := _place(actor,where)
	if point.is_empty() or not region.grow(point.error).has_point(point.point): return false
	var job := _create(id,scope.intent,true)
	job.root_revision = scope.root_revision
	job.during = during
	job.arrived = true
	return true

func changed(id: String) -> void:
	var job: Dictionary = _jobs.get(id,{})
	if job.is_empty(): return
	job.recheck = true
	if job.status=="occupied":
		uses.unlisten.call(id)
		_wake(job)

func _wake(job: Dictionary) -> void:
	job.erase("blocked")
	if job.status=="occupied": job.status = "ready"

func active(id: String) -> bool:
	return _jobs.has(id)

func action_stage(id: String,actor: String) -> Dictionary:
	var job: Dictionary = _jobs.get(id,{})
	if job.is_empty() or actor not in job.plan.team: return {}
	return {"step":job.index,"support":job.has("start")}

func _scope(job: Dictionary, at: int, replacement := {}) -> Dictionary:
	if not replacement.is_empty() and replacement!=job.plan: return rights.exchange.call(job.id,job.plan,replacement,job.index,at)
	if job.child: return rights.segment.call(job.id,job.plan.actor,"opening",job.index,at)
	return rights.step.call(job.id,job.plan,job.index,at)

func _place(actor: String, where: Dictionary) -> Dictionary:
	if where.get("status")!="ok" or not where.location.get("relative") is Vector3: return {}
	var sample: Dictionary = where.sample
	if sample.is_empty() or sample.at>where.at: return {}
	var prior := {"run":facts.cursor().run,"at":sample.at,"seq":sample.seq}
	var origin: Dictionary = facts.position(actor,prior)
	if origin.status!="ok": return {}
	return {"point":origin.pose.point+origin.pose.get("basis",Basis.IDENTITY)*where.location.relative,"error":where.location.error}

func _stage(plan: Dictionary, index: int) -> Dictionary:
	var rule := Choice.terms(terms,"interaction",plan,index)
	if rule.is_empty(): return {}
	var step: Dictionary = rule.steps[index].duplicate(true)
	var offset := index
	for name in plan.get("sequence",[plan.method]):
		var method: Dictionary = terms.call("interaction",plan.model,name)
		if offset<method.steps.size():
			step.local = offset
			step.method = name
			break
		offset -= method.steps.size()
	step.required = rule.resources+step.resources
	step.operator = plan.get("operators",{}).get(index,plan.get("operator",plan.team.front()))
	step.last = index+1==rule.steps.size()
	return step

func _access(job: Dictionary, plan: Dictionary, step: Dictionary, cut: Dictionary, scope: Dictionary) -> Dictionary:
	var contacts := {}
	var limits := {}
	var measured := {}
	var roots: Array = plan.team.duplicate()
	for item in step.inputs:
		if item.kind=="tool": roots.append(plan.tools[item.name])
	var remaining: int = job.start.due-cut.at if job.has("start") else step.duration-job.elapsed
	var window := {"actor":step.operator,"from":cut.at,"to":cut.at+remaining,"paths":{},"roots":roots}
	for actor in plan.team:
		var revision: int = scope.signatures[actor][1]
		var view: Dictionary = rights.locate.call(job.id,actor,revision,true)
		var seen := _place(actor,view)
		if seen.is_empty(): return {}
		var local := {"actor":actor,"use":"operate","model":plan.model,"version":plan.version,"face":step.face,
			"sides":view.sides,"label":plan.label,"point":seen.point,"error":seen.error,"reach":step.reach,"part":""}
		var last: Dictionary = job.get("grip",{}).get(actor,{})
		if last.get("face")==step.face and last.part==job.target:
			local.part = last.part
			local.grip = last.local
			local.error = 0.0
		var actual: Dictionary = contact.call(local,cut)
		if actual.get("status")!="ok": return {}
		if job.has("target") and actual.part!=job.target: return {}
		var subject: Dictionary = facts.read(actor,["body_limits","stress_limits"],cut).get("facts",{})
		if not _capable(subject,step): return {}
		var query := {"actor":actor,"roots":plan.team,"from":cut.at,"to":cut.at+remaining,"paths":{},
			"reach":{"point":actual.handle,"surface":actual.surface,"local":actual.local,"distance":step.reach}}
		var check: Dictionary = measure.call(cut,query)
		_alarm(job,check,cut.at)
		if not check.get("reachable",false):
			query.to = cut.at
			if not measure.call(cut,query).get("reachable",false): return {}
		contacts[actor] = local
		limits[actor] = {"revision":revision}
		measured[actor] = actual
	return {"id":job.id,"plan":plan,"completed":step.duration-remaining,"index":job.index,"previous":job.get("lease",0),"contacts":contacts,"limits":limits,"window":window,"stations":measured}

func _capable(subject: Dictionary, step: Dictionary) -> bool:
	if not Limits.resolve(subject).awake: return false
	for condition in subject.get("stress_limits",{}).values():
		for blocked in condition.get("blocks",[]):
			if blocked in step.required or blocked in ["interaction",step.op,step.method]: return false
	return true

func _alarm(job: Dictionary, check: Dictionary, at: int) -> void:
	for edge in [check.get("next",-1),check.get("safe",-1) if not check.get("covered",true) else -1]:
		if edge>at: job.edge = mini(job.get("edge",edge),edge)

func _claim(job: Dictionary, cut: Dictionary, plan: Dictionary, scope: Dictionary, exchange: bool) -> void:
	var step := _stage(plan,job.index)
	if step.is_empty() or (scope.start_before<=cut.at and not (exchange and plan==job.plan)) or scope.until<(job.start.due if exchange else cut.at+step.duration-job.elapsed):
		if not exchange: _end(job)
		return
	if not exchange: job.until = scope.until
	var request := _access(job,plan,step,cut,scope)
	if request.is_empty():
		if exchange and plan==job.plan: _stop(job)
		if not exchange: _wait(job,cut)
		return
	_serial += 1
	var attempt := "interaction/"+str(_serial)
	var demand := Choice.demand(plan,step,job.index,request.completed)
	var same: bool = exchange and plan==job.plan
	var charge: Dictionary = costs.segment.call(job.id,plan.actor,"opening",job.index,attempt,demand,job.start.expense if exchange else "") if job.child else costs.quote.call(job.id,plan,job.index,attempt,demand,job.plan if exchange else {},job.start.expense if exchange else "")
	if charge.is_empty():
		if same: _stop(job)
		if not exchange: _end(job)
		return
	var candidate := {"expense":charge.attempt,"same":same,"revision":job.get("root_revision",plan.revision),"signatures":scope.signatures,"step":step,"plan":plan,"until":scope.until,
		"stations":request.stations,"contacts":request.contacts,"attempt":_serial,"index":job.index,"at":cut.at,"due":request.window.to,"exchange":exchange}
	var eligible := func(): return _jobs.has(job.id) and not job.get("abort",false) and not _scope(job,cut.at,plan if exchange else {}).is_empty()
	var receive := func(ok: bool, generation: int):
		job.erase("swapping")
		if not ok or not eligible.call() or not costs.hold.call(charge):
			if same: _stop(job)
			if not exchange and _jobs.has(job.id):
				job.status = "occupied"
				job.blocked = {"stations":request.stations,"contacts":request.contacts,"basis":[cut.seq,cut.at]}
				if not uses.listen_field.call(job,step,_wake.bind(job)):
					job.erase("blocked")
					_wait(job,cut)
			return "returned"
		candidate.lease = generation
		if exchange and not same: candidate.previous_plan = job.plan.duplicate(true)
		candidate.hands = uses.assigned.call(job.id,generation)
		job.pending = candidate
		if exchange and cancel(job.ticket)!="cancelled":
			costs.settle.call(attempt,{})
			job.erase("pending")
			return "returned"
		if not _schedule(job,"exchange" if exchange else "start",cut.at):
			costs.settle.call(attempt,{})
			job.erase("pending")
			return "returned"
		return "accepted"
	if not exchange: job.status = "claiming"
	else: job.swapping = true
	var result: String = uses.operate.call(request,eligible,receive,charge)
	if result!="pending":
		job.erase("swapping")
		if same: _stop(job)
		if not exchange: _wait(job,cut)

func _wait(job: Dictionary, cut: Dictionary) -> void:
	job.status = "waiting"
	var pose: Dictionary = facts.position(job.plan.actor,cut)
	if pose.status!="ok":
		_end(job)
		return
	var step := _stage(job.plan,job.index)
	var area := AABB(pose.pose.point,Vector3.ZERO).grow(step.reach)
	job.wait = {"at":cut.at,"bounds":area,"basis":local_basis.call(area),"seq":cut.seq}

func _schedule(job: Dictionary, phase: String, at: int) -> bool:
	_serial += 1
	var ticket: Dictionary = submit("field/"+str(_serial),at,{"root":job.id,"phase":phase})
	if ticket.status!="scheduled": return false
	job.ticket = ticket
	job.status = phase
	return true

func _able(row: Dictionary, cut: Dictionary, through: int, monitor := {}) -> bool:
	var switch := false
	for item in row.step.inputs:
		if item.kind=="material":
			var requirement := {"kind":"material","model":item.name,"quantity":item.quantity}
			if tool.call(row.step.operator,row.plan.materials[item.name],requirement,cut).status!="ok": return false
			continue
		var request := {"model":item.name,"function":row.step.function,"reach":row.step.reach,"cost":0}
		var state: Dictionary = tool.call(row.step.operator,row.plan.tools[item.name],request,cut)
		if state.status!="ok" or row.has("receipt") and not state.held: return false
		if state.until>cut.at: _alarm(monitor,{"next":state.until},cut.at)
	for actor in row.plan.team:
		var health: Dictionary = facts.read(actor,["body_limits","stress_limits"],cut)
		if health.status!="present" or not _capable(health.facts,row.step): return false
		for fn in row.step.required:
			var held: Array = row.hands.get(JSON.stringify([actor,fn]),[])
			var available: Dictionary = anatomy.call(actor,fn,cut,[],true)
			if available.status!="ok": return false
			if held not in available.choices:
				if monitor.is_empty() or rights.pause.call(monitor.id,row.plan.team): return false
				var decision: Dictionary = rights.locate.call(monitor.id,actor,row.signatures[actor][1],true)
				if not decision.get("switch",false): return false
				switch = true
		var station: Dictionary = row.stations[actor]
		var check: Dictionary = measure.call(cut,{"actor":actor,"roots":row.plan.team,"from":cut.at,"to":through,"paths":{},
			"reach":{"point":station.handle,"surface":station.surface,"local":station.local,"distance":row.step.reach}})
		_alarm(monitor,check,cut.at)
		if not check.get("reachable",false):
			if through==cut.at or check.get("safe",cut.at)<=cut.at: return false
	if switch: monitor.replacement = row.plan
	return true

func _command(job: Dictionary, row: Dictionary, phase: String, key: String) -> Dictionary:
	var step: Dictionary = row.step
	var point: Dictionary = row.stations[step.operator]
	return {"phase":phase,"part":point.part,"method":step.method,"local":step.local,"version":row.plan.version,
		"key":key,"actor":step.operator,"team":row.plan.team,"work":job.id,"lease":row.lease,"face":step.face,
		"completed":job.elapsed if phase=="start" else 0,"patch":point.local,"group":point.group,"until":row.until,"previous":job.get("lease",0)}

func _inputs(draft, job: Dictionary, row: Dictionary, phase: String, cut: Dictionary) -> bool:
	var step: Dictionary = row.step
	for item in step.inputs:
		var id: String = row.plan[item.kind+"s"][item.name]
		var count := 0
		if item.kind=="tool":
			if phase in ["start","exchange"]:
				var ticket: Dictionary = uses.redeem_tool.call(draft.key,step.operator,id,job.id,row.index,cut,row.lease,job.id)
				if ticket.status=="ok": draft.include(ticket.part)
				elif ticket.status!="free": return false
			match step.get("pay","end"):
				"begin":
					if phase=="start" and job.elapsed==0: count = item.cost
				"elapsed":
					if phase not in ["start","exchange"]:
						var total: int = job.elapsed+clampi(cut.at-row.at,0,row.due-row.at)
						count = floori(float(total)*item.cost/step.duration)-floori(float(job.elapsed)*item.cost/step.duration)
				"end":
					if phase=="finish": count = item.cost
		elif phase=="finish": count = item.quantity
		if item.kind=="tool" and step.get("pay")=="elapsed": count -= row.get("earned",{}).get("tool/"+item.name,0)
		if count==0 and phase!="start": continue
		var request: Dictionary = item.duplicate()
		if phase=="start" and item.kind=="tool": request.cost = Choice.remaining(step,item,job.elapsed)
		var output: Dictionary = supply.call(draft.key,step.operator,id,request,step,phase,count,cut)
		if not output.has("part"): return false
		output.part.record.expense = row.expense
		draft.include(output.part)
		if count>0: draft.record.debit[item.kind+"/"+item.name] = count
	return true

func prepare(ticket: Dictionary, at: int) -> Dictionary:
	var job: Dictionary = _jobs[ticket.data.root]
	var phase: String = ticket.data.phase
	var row: Dictionary = job.get("pending",job.get("start",{}))
	var cut: Dictionary = facts.cursor()
	var taking := phase in ["start","exchange"]
	var paused := _suspended(job,row)
	var current: Dictionary = rights.allocation.call(job.id,row.plan,row.index,row.stations[row.step.operator],cut,not taking and not paused and row.step.op=="hold")
	if current.is_empty(): paused = true
	if taking and (paused or job.get("abort",false) or (not row.exchange and not costs.current.call(row.expense)) or not _able(row,cut,at)): return reject("obsolete")
	if phase=="finish" and (paused or not costs.current.call(row.expense) or job.get("abort",false) or not _able(row,cut,at)): phase = "stop"
	var actor: String = row.step.operator
	var draft = facts.begin(ticket.id,actor,"interaction",cut)
	row.basis = [cut.seq,cut.at] if taking else row.basis
	var command := _command(job,row,phase,draft.key)
	var result: Dictionary = operation.call(cut,command)
	if not result.has("control") and phase=="finish":
		phase = "stop"
		command.phase = phase
		result = operation.call(cut,command)
	if not result.has("control") and taking: return reject("lost_control")
	if not result.has("control"): phase = "stop"
	draft.record = {"work":job.id,"expense":row.expense,"step":row.index,"actor":actor,"team":row.plan.team,
		"from":row.at,"to":at,"phase":phase,"debit":{},"touches":{},"outward":"interaction","end":not taking,
		"active":row.plan.team,"signatures":row.signatures,"control":command,"station":row.stations,"hands":row.hands}
	if phase=="exchange":
		draft.record.previous_start = job.start.at
		draft.record.replaced = job.plan.team.filter(func(a):return a not in row.plan.team)
	if row.has("receipt"): draft.derive(row.receipt.effect)
	if result.has("control"): draft.act_on(command.part,{"control":result.control})
	if phase=="exchange":
		if not _inputs(draft,job,job.start,"stop",cut):
			operation.call(cut,{"discard":result.control})
			return reject("lost_tool")
		draft.record.previous_debit = draft.record.debit
		draft.record.debit = {}
	if not _inputs(draft,job,row,phase,cut):
		if result.has("control"): operation.call(cut,{"discard":result.control})
		return reject("input_unavailable")
	for person in row.plan.team:
		var pose: Dictionary = facts.position(person,cut)
		if pose.status!="ok": continue
		var at_face: Dictionary = row.stations[person]
		var touch := {"actor":person,"at":cut.at,"seq":cut.seq,"relative":pose.pose.get("basis",Basis.IDENTITY).inverse()*(at_face.handle-pose.pose.point),"label":row.plan.label}
		if not taking: continue
		draft.record.touches[person] = touch
		draft.stimulate(JSON.stringify([ticket.id,person]),"body",at_face.handle,0.0,{"intensity":row.step.get("force",1.0)},at,at)
		draft.pulses.back().recipient = person
		draft.pulses.back().touch = touch
	if not taking and draft.contacts.is_empty(): draft.feedback({},at)
	job.commit = draft.record.duplicate(true)
	job.token = result.get("control","")
	return {"group":draft}

func _notify(row: Dictionary, ticket: Dictionary, reply: Dictionary, stopped: bool, skip := []) -> void:
	for actor in row.plan.team:
		if actor in skip: continue
		var action: String = ticket.data.root
		var form := "stopped" if stopped else ("effort" if actor==row.step.operator else "assisted")
		ticket.trace = {actor:{"action":action,"step":row.index,"attempt":row.attempt,"version":row.revision,"outcome":form}}
		feedback.record(actor,ticket,form,row.at,reply,reply,{"intensity":row.step.get("force",1.0)} if form=="effort" else {})

func _paid(job: Dictionary, row: Dictionary, through: int, receipt: Dictionary, extra: Dictionary, outcome := "stopped") -> void:
	var elapsed := maxi(0,mini(row.due,through)-row.at)
	var actual := {}
	for actor in row.plan.team: actual[actor] = {"us":elapsed}
	var debit: Dictionary = row.get("debit",{}).duplicate()
	for unit in row.get("earned",{}): debit[unit] = debit.get(unit,0)+row.earned[unit]
	for unit in extra: debit[unit] = debit.get(unit,0)+extra[unit]
	actual[row.step.operator].merge(debit)
	var paid := {"operator":row.step.operator,"action":job.id,"step":row.index,"from":row.at,"to":row.at+elapsed,"effect":receipt.effect,
		"result":outcome,"revision":row.revision,"operation":row.step.op,"began":row.receipt.effect,"actors":row.plan.team,"method":row.step.method,"expense":row.expense}
	if not costs.settle.call(row.expense,actual,receipt.effect,paid): _issue = "E3/unconfirmed_interaction_cost"
	
	job.elapsed += elapsed

func settled(ticket: Dictionary, reply: Dictionary) -> void:
	var job: Dictionary = _jobs[ticket.data.root]
	job.erase("ticket")
	job.erase("edge")
	if job.get("token","")!="": operation.call(facts.cursor(),{"discard":job.token})
	job.erase("token")
	var published: bool = reply.status in ["applied","already_applied"]
	var accepted: bool = published and not reply.get("physical",{}).has("stopped")
	var record: Dictionary = job.get("commit",{})
	job.erase("commit")
	if job.has("pending"):
		var row: Dictionary = job.pending
		job.erase("pending")
		if row.exchange: uses.resolve_exchange.call(job.id,row.lease,accepted)
		if not accepted:
			if published and row.exchange:
				var earned: Dictionary = job.start.get_or_add("earned",{})
				for unit in record.previous_debit: earned[unit] = earned.get(unit,0)+record.previous_debit[unit]
			if published and reply.get("physical",{}).get("stopped") in ["blocked","stopped","unpowered"]:
				for person in row.plan.team:
					uses.resistance.call(job.id,person,ticket,reply,row.revision,row.index,row.attempt)
				_notify(row,ticket,reply,true)
			costs.settle.call(row.expense,{})
			if not row.exchange:
				uses.release.call(job.id,row.lease)
				_end(job)
			else:
				job.erase("replacement")
				_run(job)
			return
		if row.exchange:
			_paid(job,job.start,reply.at,reply,record.previous_debit,"handover")
			_notify(job.start,ticket,reply,true,row.plan.team)
			rights.end_exchange.call(job.id,row.plan)
			job.erase("replacement")
		job.plan = row.plan
		job.target = record.control.part
		job.grip = row.stations
		job.lease = row.lease
		row.receipt = {"at":reply.at,"seq":reply.seq,"root":reply.root,"effect":reply.effect}
		row.debit = record.debit
		job.start = row
		job.attempt = row.attempt
		_notify(row,ticket,reply,false)
		_run(job)
		return
	var former: Dictionary = job.start
	if not accepted and ticket.data.phase!="stop":
		if published and former.step.get("pay")=="elapsed":
			var earned: Dictionary = former.get_or_add("earned",{})
			for unit in record.debit: earned[unit] = earned.get(unit,0)+record.debit[unit]
		_stop(job)
		return
	if not published and ticket.data.phase=="stop":
		_issue = "E3/unconfirmed_release"
		return
	var done: bool = accepted and record.get("phase")=="finish"
	var debit: Dictionary = record.get("debit",{}) if published and (accepted or former.step.get("pay")=="elapsed") else {}
	_paid(job,former,facts.cursor().at,reply,debit,"completed" if done else "stopped")
	if published: _notify(former,ticket,reply,not done)
	uses.release.call(job.id,job.lease)
	job.erase("start")
	job.erase("lease")
	if not done:
		job.last_effect = reply.effect if published else former.receipt.effect
		if not job.get("abort",false) and rights.pause.call(job.id,job.plan.team):
			job.erase("grip")
			if not former.step.get("resumable",false): job.elapsed = 0
			job.status = "paused"
		else: _end(job)
		return
	job.last_effect = reply.effect
	job.elapsed = 0
	job.erase("until")
	job.index += 1
	if former.step.last and job.plan.has("then") and rights.continue_work.call(job.id,job.plan,reply):
		uses.unlisten.call(job.id)
		_jobs.erase(job.id)
		specialists[job.plan.then.family].call(job.id,job.plan.then.plan)
	elif former.step.last: _end(job)
	else: job.status = "ready"

func _run(job: Dictionary) -> void:
	if not _schedule(job,"finish",job.start.due): _issue = "E3/control_deadline"
	else: job.status = "working"

func _stop(job: Dictionary) -> void:
	if job.has("ticket") and cancel(job.ticket)!="cancelled": return
	var now: int = facts.cursor().at
	if not _schedule(job,"stop",now): _issue = "E3/control_release"

func _end(job: Dictionary) -> void:
	uses.unlisten.call(job.id)
	_jobs.erase(job.id)
	if not job.child:
		_walk.drop_approach(job.id)
		rights.stop.call(job.id)

func approached(id: String, arrived: bool) -> void:
	var job: Dictionary = _jobs.get(id,{})
	if job.is_empty(): return
	if not arrived:
		_end(job)
		return
	job.arrived = true
	job.status = "ready"

func _suspended(job: Dictionary,row: Dictionary) -> bool:
	if not rights.pause.call(job.id,job.plan.team): return false
	var pauses: Dictionary = job.get("paused",{})
	return row.step.op!="hold" or pauses.is_empty() or false in pauses.values() or not rights.support.call(job.id,job.plan,job.index,facts.cursor().at)

func collect(cut: Dictionary) -> String:
	for job in _jobs.values():
		if job.status in ["claiming","start","stop","exchange"]: continue
		if job.get("abort",false) or cut.at>=job.plan.until:
			if job.has("start"): _stop(job)
			else: _end(job)
			continue
		if rights.pause.call(job.id,job.plan.team):
			if job.has("start"):
				if _suspended(job,job.start) or rights.allocation.call(job.id,job.plan,job.index,job.start.stations[job.start.step.operator],cut,true).is_empty() or not _able(job.start,cut,job.start.due,job): _stop(job)
			elif job.status!="approach":
				if job.status=="occupied": changed(job.id)
				job.status = "paused"
			continue
		if job.status=="approach": continue
		var scope := _scope(job,cut.at)
		if job.status=="working":
			job.erase("edge")
			var row: Dictionary = job.start
			if scope.is_empty() or rights.allocation.call(job.id,job.plan,job.index,row.stations[row.step.operator],cut).is_empty() or not costs.current.call(row.expense) or not _able(row,cut,row.due,job):
				job.abort = true
				_stop(job)
				continue
			var control: Dictionary = operation.call(cut,_command(job,row,"preview",""))
			if not control.get("held",false) or control.blocked:
				_stop(job)
				continue
			if job.has("replacement"):
				var transfer := _scope(job,cut.at,job.replacement)
				if not transfer.is_empty() and not job.get("swapping",false):
					_claim(job,cut,job.replacement,transfer,true)
			continue
		if scope.is_empty():
			if not job.child and rights.status.call(job.id,job.plan,job.index,cut.at)=="waiting": continue
			_end(job)
			continue
		if job.status=="occupied": continue
		if job.status=="waiting" and not job.get("recheck",false) and local_basis.call(job.wait.bounds,job.wait.seq,job.wait.basis)==job.wait.basis:
			var prior := {"run":cut.run,"at":job.wait.at,"seq":job.wait.seq}
			if not job.plan.team.any(func(a): return not facts.changes(a,["placement","body_limits","stress_limits","members"],prior,cut,1).get("changes",[]).is_empty()): continue
		job.erase("recheck")
		job.erase("edge")
		if not job.arrived:
			var lead: String = job.plan.actor
			var selection: Dictionary = rights.locate.call(job.id,lead,scope.signatures[lead][1])
			if not selection.get("approach",{}).is_empty():
				var route: Dictionary = rights.segment.call(job.id,lead,"approach",0,cut.at)
				if route.is_empty() or not _walk.approach(job.id,route,selection.approach.path): _end(job)
				else: job.status = "approach"
				continue
			job.arrived = true
		_claim(job,cut,job.plan,scope,false)
	return _issue

func _deadline(job: Dictionary) -> int:
	if job.has("ticket"): return job.get("edge",-1)
	var step := _stage(job.plan,job.index)
	var before: int = rights.start_before.call(job.id,job.plan)
	var due: int = mini(job.plan.until,job.get("until",job.plan.until))
	return mini(before,due-step.duration+job.elapsed+1)

func next_at() -> int:
	var first := -1
	for job in _jobs.values():
		var due := _deadline(job)
		for at in [due,job.get("edge",-1)]:
			if at>=0: first = at if first<0 else mini(first,at)
	return first

func collect_due(cut: Dictionary) -> Dictionary:
	for job in _jobs.values():
		if not job.has("ticket") and _deadline(job)<=cut.at:
			_end(job)
			continue
		if job.get("edge",cut.at+1)<=cut.at:
			job.erase("edge")
			job.recheck = true
	return {}

# The same withdrawal transaction owns the final fraction of tool use.
# No agenda cancellation, notification or release until its E2 receipt.
func leaving(ids: Array,cut: Dictionary) -> Dictionary:
	var closing := {}
	var supplies := []
	for job in _jobs.values():
		if not job.plan.team.any(func(a):return a in ids): continue
		if not job.has("start"): continue
		var row: Dictionary = job.start
		var end := mini(cut.at,row.due)
		var datum := {"team":row.plan.team,"lease":row.lease,"effect":row.receipt.effect,"expense":row.expense,
			"part":job.target,"from":row.at,"to":end,"debit":{}}
		if row.step.get("pay")=="elapsed":
			for item in row.step.inputs:
				if item.kind!="tool": continue
				var used := Choice.remaining(row.step,item,job.elapsed)-Choice.remaining(row.step,item,job.elapsed+end-row.at)
				used -= row.get("earned",{}).get("tool/"+item.name,0)
				if used<=0: continue
				datum.debit["tool/"+item.name] = used
				supplies.append({"expense":row.expense,"actor":row.step.operator,"id":row.plan.tools[item.name],"item":item,"step":row.step,"used":used})
		closing[job.id] = datum
	return {"closing":closing,"supplies":supplies}

func departed(ids: Array,reply: Dictionary,closing: Dictionary) -> void:
	for job in _jobs.values():
		if not job.plan.team.any(func(a):return a in ids): continue
		if job.has("ticket"): cancel(job.ticket)
		if job.has("start"):
			var end: Dictionary = closing[job.id]
			_paid(job,job.start,reply.at,reply,end.debit)
			_notify(job.start,{"id":job.ticket.id,"generation":job.ticket.generation,"data":{"root":job.id}},reply,true,ids)
			uses.release.call(job.id,job.lease)
		_end(job)

func participation(cut: Dictionary, rows: Dictionary) -> void:
	for job in _jobs.values():
		if not job.has("start"): continue
		var row: Dictionary = job.start
		var end := mini(cut.at,row.due)
		var people := {}
		for actor in row.plan.team: people[actor] = {"us":end-row.at,"charge":0}
		rows[row.expense] = {"action":job.id,"step":job.index,"start":row.at,"at":end,"people":people,
			"result":"active","revision":row.revision,"operation":row.step.op,"effect":row.receipt.effect,"method":row.step.method,"operator":row.step.operator,"duty":row.plan.get("duty","")}

func close() -> void:
	if facts!=null: facts.revoke()
	_walk = null
	_jobs.clear()
	
	specialists.clear()
	rights.clear()
	uses.clear()

func capture() -> Dictionary:
	var jobs := _jobs.duplicate(true)
	for job in jobs.values():
		if job.has("ticket"): job.ticket.erase("run")
	return {"jobs":jobs,"serial":_serial}

func restore(state: Dictionary) -> bool:
	if not state.get("jobs") is Dictionary or not state.get("serial") is int: return false
	_serial = state.serial
	_jobs = state.jobs.duplicate(true)
	var pending: Dictionary = clock.pending_work()
	for id in _jobs:
		var job: Dictionary = _jobs[id]
		if job.get("id")!=id or not job.has_all(["plan","child","status","index","elapsed"]): return false
		if job.status not in ["working","ready","waiting","occupied","approach","paused"]: return false
		if job.has("pending") or job.has("swapping") or job.has("commit") or job.has("token"): return false
		var step := _stage(job.plan,job.index)
		if step.is_empty() or job.elapsed<0 or job.elapsed>step.duration: return false
		if job.has("blocked")!=(job.status=="occupied"): return false
		if job.status=="occupied" and not uses.listen_field.call(job,step,_wake.bind(job)): return false
		if job.status=="waiting" and not job.get("wait",{}).has_all(["at","seq","basis","bounds"]): return false
		if job.status!="working":
			if job.has("ticket") or job.has("start") or job.has("lease"): return false
			continue
		if not job.has_all(["start","ticket","lease","target"]): return false
		var row: Dictionary = job.start
		if row.plan!=job.plan or row.step!=step or row.index!=job.index or row.lease!=job.lease: return false
		var ticket: Dictionary = pending.get(job.ticket.id,{})
		if ticket.get("generation")!=job.ticket.generation or ticket.data.root!=id or ticket.continuous or ticket.data.phase!="finish": return false
		if ticket.due!=row.due or ticket.due<=facts.cursor().at or row.due-row.at!=step.duration-job.elapsed: return false
		if not uses.recover_field.call(id,row): return false
		job.ticket = result(ticket.id)
		pending.erase(ticket.id)
	return pending.is_empty()

static func controls(saved: Dictionary, cmd: Dictionary) -> bool:
	var row: Dictionary = saved.jobs.get(cmd.work,{}).get("start",{})
	return row.get("lease")==cmd.lease and row.plan.team==cmd.team and cmd.actor==row.step.operator and cmd.method==row.step.method and cmd.local==row.step.local and cmd.part==row.stations[cmd.actor].part and cmd.until==row.until

func evidence(point: Dictionary,own: Dictionary,published: Callable,contacted: Callable,driven: Callable,occupied: Callable,signed: Callable) -> String:
	var active_costs := {}
	var jobs: Dictionary = own["E3.interact"].jobs
	for id in jobs:
		var job: Dictionary = jobs[id]
		if job.get("abort",false) or job.has("pending") or job.has("token"): return "unsettled_control"
		if not signed.call(point,{"field":id,"plan":job.plan,"step":job.index,"child":job.child,
			"during":job.get("during",0),"signatures":job.get("start",{}).get("signatures",{})}): return "field_decision"
		if job.has("blocked"):
			for actor in job.plan.team:
				var receipt := {"basis":job.blocked.basis,"request":job.blocked.contacts[actor],"station":job.blocked.stations[actor],"waiting":true}
				if not contacted.call(point,receipt): return "waiting_station"
		var walking: Dictionary = own["E3.walk"].jobs.get(id,{})
		if (job.status=="approach")!=walking.get("approach",false): return "approach_owner"
		if job.child and walking.is_empty():
			var rescue: Dictionary = own["E3.rescue"].actions.get(id.trim_prefix("rescue/"),{})
			if rescue.get("index")!=job.during or not rescue.has("frozen"): return "opening_owner"
		if not job.has("start"): continue
		var row: Dictionary = job.start
		active_costs[id] = row.expense
		var debit: Dictionary = row.debit.duplicate()
		for unit in row.get("earned",{}): debit[unit] = debit.get(unit,0)+row.earned[unit]
		var basis := {"id":id,"expense":row.expense,"step":job.index,"from":row.at,"effect":row.receipt.effect,"root":row.receipt.root,
			"basis":row.basis,"hands":row.hands,"lease":row.lease,"part":job.target,"station":row.stations,"team":job.plan.team,
			"signatures":row.signatures,"plan":row.plan,"debit":debit,"method":row.step.method,"face":row.step.face,"due":row.due}
		if not published.call(point,basis): return "control_receipt"
		for actor in job.plan.team:
			if not contacted.call(point,{"basis":row.basis,"request":row.contacts[actor],"station":row.stations[actor]}): return "contact_origin"
		basis.needs = Choice.demand(row.plan,row.step,row.index,job.elapsed)
		if not occupied.call(point,basis): return "control_lease"
		if not driven.call(point,basis): return "control_mismatch"
	if not published.call(point,{"active":active_costs}): return "orphan_action"
	for walk in own["E3.walk"].jobs.values():
		if walk.get("approach",false) and not jobs.has(walk.id): return "orphan_approach"
	return ""
