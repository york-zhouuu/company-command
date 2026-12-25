extends RefCounted
var zones: Dictionary
const Zone = preload("../world/zone.gd")
var payment_issue := false
var local_basis: Callable
var view: Callable
var cost: Dictionary
## E3. D1 supplies the current scope of each active contributor. A patient's presence
## never authorizes an active step. E3 records work, H4 determines effects.
const Data = preload("../world/contract.gd")
const Motion = preload("rescue_motion.gd")
var _motion = Motion.new()
var _facts
var _clock
var _catalog
var _care: Callable
var field
var clearance: Callable
var _supply: Callable
var available: Callable
var _authority: Dictionary
var _uses: Dictionary
var _reach: Callable
var _actions := {}
var _releases := {}
var _closed := false

func install(port, queue, catalog, care: Callable, supply: Callable, grants: Dictionary, uses: Dictionary, constraints: Callable, reach: Callable) -> void:
	_facts = port
	_clock = queue.bind("E3.rescue",self)
	_catalog = catalog
	_care = care
	_supply = supply
	_authority = grants
	_uses = uses
	_reach = reach
	_motion.constraints = constraints
	_motion.scope = uses.scope
	queue.before_observation(self)

func bind_motion(passage) -> void:
	_motion.passage = passage

func input_for(proof: Dictionary, role: String) -> Callable:
	if _closed or role not in ["C1","C3"]:
		return Callable()
	var grant: Dictionary = _authority.grant.call(proof,role)
	if grant.is_empty():
		return Callable()
	return _input.bind(proof.duplicate(true),role,grant.actor,grant.term)

func _input(op: String, id: String, revision: int, request: Dictionary, proof: Dictionary, role: String, actor: String, term: int) -> Dictionary:
	if _closed or not _facts.accepting_input():
		return {"status":"unavailable"}
	var grant: Dictionary = _authority.grant.call(proof,role)
	if grant.get("actor")!=actor or grant.get("term")!=term or id.is_empty() or revision<1 or not Data.plain(request):
		return {"status":"forbidden"}
	var action: Dictionary = _actions.get(id,{})
	if id.begins_with("E3.interact/"): return {"status":"unknown"}
	var ref := "rescue/"+id
	if op!="progress":
		var intent := "pause_hold" if op=="pause" and action.get("carrying",false) else op
		var prior: String = _authority.prior.call(ref,revision,intent,request,grant)
		if prior!="": return {"status":prior}
	var member: bool = _authority.owner.call(ref,actor,term)
	if op=="cancel" and not member:
		return {"status":_authority.submit.call("rescue",ref,revision,{},{},proof,role,op)}
	if op=="decline":
		if action.is_empty(): return {"status":"unknown"}
		var invited: Dictionary = action.get("exchange",action.plan)
		var response: String = _authority.decline.call(ref,invited,request.get("invitation"),revision,grant)
		if response=="withdrawn":
			if action.status=="exchanging":
				_stop(action,"interrupted")
			elif action.has("exchange"):
				action.erase("exchange_wait")
				_uses.cancel_claim.call(_token(action))
				action.erase("exchange")
				action.erase("exchange_end")
			elif action.status!="completed": _stop(action,"declined")
		return {"status":response}
	if op=="support":
		if not member or not action.get("carrying",false) or actor not in action.team: return {"status":"unknown"}
		if request.get("revision")!=action.revision or not _authority.suspend.call(ref,actor,term,revision,action.plan,"support"): return {"status":"obsolete"}
		_stop(action,"paused")
		return {"status":"recorded"}
	if op in ["progress","pause","cancel","release"]:
		if action.is_empty() or not member: return {"status":"unknown"}
		if op=="progress":
			var position: Dictionary = _authority.trace.call(ref,actor,term)
			if position.is_empty(): return {"status":"unknown"}
			return {"status":"recorded","observations":view.call(actor,term,position.filter,position.after)}
		if op=="pause":
			var mode := "pause_hold" if action.get("carrying",false) else "pause"
			if not _authority.suspend.call(ref,actor,term,revision,action.plan,mode): return {"status":"obsolete"}
			_stop(action,"paused")
			return {"status":"recorded"}
		var result: String = _authority.submit.call("rescue",ref,revision,{},{},proof,role,op)
		if result=="withdrawn" and actor in action.team and action.status!="completed": _stop(action,"cancelled")
		return {"status":result}
	if op not in ["agree","resume","handover"]: return {"status":"invalid_operation"}
	var plan: Dictionary = request.get("plan",{})
	var choice: Dictionary = request.get("choice",{})
	var rule: Dictionary = _catalog.methods.get(plan.get("method"),{})
	if plan.has("exit_zone") and (not zones.has(plan.exit_zone) or not rule.get("carry",false)): return {"status":"invalid_exit"}
	if rule.is_empty() or not plan.get("zone") is String or not plan.get("patient") is String: return {"status":"invalid_plan"}
	var version: int = plan.get("revision",1)
	if not action.is_empty():
		if not member and (not choice.get("reply",false) or not _authority.invited.call(ref,plan,choice.get("invitation"),grant)): return {"status":"invitation_required"}
		if action.status=="completed" or version<action.revision or _releases.has(_token(action)): return {"status":"obsolete"}
		if version==action.revision and action.plan!=plan: return {"status":"conflict"}
		if version!=action.revision:
			if action.status in ["working","holding"] or action.patient!=plan.patient or action.zone!=plan.zone or action.method!=plan.method: return {"status":"changed_work"}
			if plan.team!=action.team and (op!="handover" or not rule.get("transferable",false)): return {"status":"handover_required"}
			if action.get("carrying",false):
				if action.status!="supported" or (plan.team!=action.team and op!="handover"): return {"status":"handover_required"}
				if action.get("exchange",plan)!=plan: return {"status":"conflict"}
				# A new seat cannot silently transfer a device still bearing the load.
				var step := _step(action)
				if plan.team==action.team and step.has("tool") and (not action.spent.has(action.index) or step.get("retain_tool",false)):
					if plan.get("tools",{}).get(step.tool)!=action.plan.tools[step.tool]: return {"status":"changed_support"}
	var outcome: String = _authority.submit.call("rescue",ref,revision,plan,choice,proof,role,op,-1)
	if outcome!="recorded": return {"status":outcome}
	return begin_signed(id,plan,op)

static func work_id(id: String) -> String:
	return id if id.begins_with("E3.interact/") else "rescue/"+id

# Resuming the retained team's work supersedes the unaccepted handover.
# Cancel only its application, never the support lease already in use.
func _resume_team(action: Dictionary) -> void:
	if action.has("exchange") or action.has("exchange_wait"):
		_uses.cancel_claim.call(_token(action))
		action.erase("exchange_wait")
		action.erase("exchange")
		action.erase("exchange_end")
	action.status = "waiting"

func resume_signed(id: String) -> void:
	var current: Dictionary = _actions.get(id,{})
	if current.get("status") in ["paused","conditional_pause","supported"]: _resume_team(current)

func begin_signed(id: String,plan: Dictionary,op := "agree") -> Dictionary:
	var action: Dictionary = _actions.get(id,{})
	var rule: Dictionary = _catalog.methods[plan.method]
	var version: int = plan.get("revision",1)
	if action.get("carrying",false) and version!=action.revision:
		action.exchange = plan.duplicate(true)
		return {"status":"recorded","revision":version}
	if action.is_empty():
		action = {"id":id,"index":0,"log":[],"spent":{},"elapsed":0,"attempt":0,"status":"waiting"}
		_actions[id] = action
	if action.get("revision")!=version:
		if action.has("plan"):
			if action.team!=plan.team and not rule.get("shared_progress",false): action.elapsed = 0
			_return_seat(action)
			if action.has("lease"): action.claim = _token(action)
		action.merge({"revision":version,"plan":plan.duplicate(true),"team":plan.team.duplicate(),"zone":plan.zone,
			"method":plan.method,"patient":plan.patient,"status":"waiting"},true)
	if op=="resume" and action.status in ["paused","interrupted","supported"]: _resume_team(action)
	return {"status":"recorded","revision":version}

func _step(action: Dictionary) -> Dictionary:
	return _catalog.methods[action.method].steps[action.index]

func _token(action: Dictionary) -> String:
	return action.get("claim",JSON.stringify(["rescue",action.id,action.revision]))

func _keys(action: Dictionary) -> Array:
	var rule: Dictionary = _catalog.methods[action.method]
	var step := _step(action)
	var keys := [[action.patient,"aid",action.zone]]
	for actor in action.team:
		for item in rule.resources+step.get("resources",[]): keys.append([actor,item])
	if step.has("tool") and (not action.spent.has(action.index) or step.get("retain_tool",false)):
		keys.append(["device",action.plan.tools[step.tool]])
	if step.op in ["move","load","unload","support"]:
		for id in action.team+[action.patient]: keys.append([id,"move"])
		keys.append([action.patient,"support"])
	if action.plan.has("slot") and step.op in ["load","unload"]:
		keys.append(["place",action.plan.slot])
		if step.op=="load": keys.append(["reservation",action.plan.slot])
	var exclusive := []
	# A tool consumed at the start and retained until the end keeps its
	# original lease throughout this step, including across restoration.
	if step.has("tool") and step.get("cost",0)>0 and (step.get("retain_tool",false) or not action.spent.has(action.index)):
		exclusive.append(["device",action.plan.tools[step.tool]])
	if action.plan.has("slot"): exclusive.append(["place",action.plan.slot])
	return preload("../resources/action_methods.gd").demands(keys,rule,step,exclusive)

# A stationary team supports the casualty, not the destination. The place
# is claimed with the next transfer, even when the same seat is proposed.
func _support_keys(action: Dictionary) -> Array:
	return _keys(action).filter(func(item): return (item.key if item is Dictionary else item)[0] not in ["place","reservation"])

func _retain_support(action: Dictionary) -> void:
	action.held = _support_keys(action)
	_uses.stationary.call(_token(action),action.lease)
	_uses.narrow.call(_token(action),action.lease,action.held)

func _return_seat(action: Dictionary) -> void:
	if action.has("seat"):
		action.erase("seat_basis")
		_uses.withdraw.call("return/"+action.seat,action.plan.slot,action.seat,action.patient)
		action.erase("seat")
	if action.has("reservation"):
		var response: Dictionary = _uses.result.call(action.reservation)
		if response.status=="applied": _uses.withdraw.call("return/"+response.token,action.plan.slot,response.token,action.patient)
		elif response.status=="pending": _uses.cancel.call(response)
		action.erase("reservation")

static func _care_claim(action: Dictionary) -> Dictionary:
	return {"id":work_id(action.id),"version":action.revision,"step":action.index,"team":action.team}

func _loading(action: Dictionary, cut: Dictionary, through: int) -> String:
	return _uses.loading.call(action.patient,action.plan.slot,action.get("seat",""),cut,through,_care_claim(action))

func _seat(action: Dictionary, cut: Dictionary, step: Dictionary, budget: Dictionary) -> bool:
	if action.has("seat"):
		var reason := _loading(action,cut,cut.at+step.duration)
		if reason=="ok": return true
		_return_seat(action)
		action.denial = reason
	if action.has("reservation"):
		var result: Dictionary = _uses.result.call(action.reservation)
		if result.status=="pending": return false
		action.erase("reservation")
		if result.status=="reconsider": return _seat(action,cut,step,budget)
		if result.status!="applied":
			_seat_failed(action,result.status)
			return false
		action.seat = result.token
		action.seat_basis = {"effect":result.effect,"until":result.granted_until}
		var reason := _loading(action,cut,cut.at+step.duration)
		if reason=="ok": return true
		_return_seat(action)
		_seat_failed(action,reason)
		return false
	var task := {"plan":action.plan,"team":action.team,"patient":action.patient}
	if not Motion.handling(task,step,_facts,cut,cut.at+step.duration): return false
	var paths: Dictionary = task.paths
	var actor: String = action.team.front()
	var lead: Array = paths[actor]
	paths.erase(actor)
	var rule: Dictionary = _catalog.methods[action.method]
	var approach := {"from":cut.at,"to":cut.at+step.duration,"formation":step.formation,"direction":step.direction,
		"samples":lead,"participants":paths.keys(),"together":paths,"passive":action.patient,"suspended":action.patient,
		"method":rule.movement,"assistance":{"helpers":action.team,"patient":action.patient,"reach":rule.reach,
			"origin":rule.get("origin",Vector3.ZERO),"contact":rule.get("contact",Vector3.ZERO)}}
	var key := JSON.stringify(["load",action.id,action.revision,action.index,action.attempt])
	var ticket: Dictionary = _uses.reserve.call(key,work_id(action.id),action.plan,action.index,approach,budget,action.spent.get(action.index,[]))
	if ticket.status=="scheduled": action.reservation = key
	else: _seat_failed(action,ticket.status)
	return false

func _seat_failed(action: Dictionary, reason: String) -> void:
	action.denial = reason
	if reason not in ["reconsider","occupied","reserved","busy","missing_basis","obsolete_permit"]:
		_stop(action,"interrupted")

func _withdrawal_move(action: Dictionary) -> bool:
	return action.plan.has("exit_zone") and action.index+1==_catalog.methods[action.method].steps.size() and _step(action).op=="move"

func _span(action: Dictionary, cut: Dictionary) -> int:
	var step := _step(action)
	var duration: int = step.duration-action.elapsed+step.get("hold",0)
	if not _withdrawal_move(action): return duration
	if _inside(action,cut): return 0
	var motion := {"team":action.team,"patient":action.patient}
	if not Motion.establish(action.plan,motion,_catalog.methods[action.method],cut.at,cut.at+step.duration-action.elapsed,_facts): return duration
	var edge := Zone.first_common(zones[action.plan.exit_zone],motion.paths)
	return duration if edge<0 else edge-cut.at

func _inside(action: Dictionary, cut: Dictionary) -> bool:
	if not _withdrawal_move(action): return false
	for id in action.team+[action.patient]:
		var pose: Dictionary = _facts.position(id,cut)
		if pose.status!="ok" or not Zone.contains(zones[action.plan.exit_zone],pose.pose.point): return false
	return true

func _at_boundary(action: Dictionary, job: Dictionary, at: int) -> bool:
	if action.phase!="perform" or not _withdrawal_move(action): return false
	if job.data.get("stationary",false): return _inside(action,_facts.cursor())
	return job.data.paths.values().all(func(path): return Zone.contains(zones[action.plan.exit_zone],Motion.Track.interpolate(path,at).point))

func handoffs(cut: Dictionary) -> Array:
	var groups := []
	for action in _actions.values():
		if action.status!="arrived" or not _eligible(action,cut) or not _inside(action,cut): continue
		if _authority.pause.call(work_id(action.id),action.team): continue
		groups.append({"work":work_id(action.id),"roots":action.team+[action.patient],"patient":action.patient,
			"team":action.team.duplicate(),"zone":action.plan.exit_zone,"origin":action.log.back().effect,"revision":action.revision})
	return groups

func supporting(id: String) -> bool:
	for action in _actions.values():
		if action.get("carrying",false) and (id in action.team or action.patient==id): return true
	return false

func departed(ids: Array) -> void:
	for action in _actions.values():
		if action.status=="completed": continue
		if action.patient not in ids and not action.team.any(func(id): return id in ids): continue
		if action.status=="arrived" and action.patient in ids:
			action.carrying = false
			_finish(action,false)
			action.index += 1
			action.status = "completed"
		else:
			_stop(action,"departed")
			if action.patient in ids: _releases.erase(_token(action))
		_authority.stop.call(work_id(action.id))

func collect(cut: Dictionary) -> void:
	for action in _actions.values():
		if _authority.pause.call(work_id(action.id),action.team):
			if action.status in ["working","waiting","blocked"]:
				_stop(action,"paused")
				action.conditional_pause = true
			continue
		if action.has("frozen"):
			_continue_transport(action,cut)
			continue
		if action.erase("conditional_pause") and action.status in ["paused","supported"] and not action.has("exchange"): _resume_team(action)
		if action.status=="supported" and action.has("exchange"):
			if action.team==action.exchange.team:
				var next: Dictionary = _authority.step.call(work_id(action.id),action.exchange,action.index,cut.at)
				if not next.is_empty():
					_return_seat(action)
					action.claim = _token(action)
					action.plan = action.exchange
					action.revision = action.plan.revision
					_authority.adopt.call(work_id(action.id),action.plan)
					action.until = next.until
					action.erase("exchange_wait")
					action.erase("exchange")
					action.status = "waiting"
			elif not action.get("exchange_wait",false): _offer_exchange(action,cut)
			if action.status!="waiting": continue
		if action.status in ["waiting","blocked"]:
			var before: int = _authority.start_before.call(work_id(action.id),action.plan)
			action.latest = mini(action.get("latest",before),before) if action.status=="blocked" else before
			if cut.at>=action.latest:
				_stop(action,"expired")
				continue
		if action.status=="blocked":
			if not _eligible(action,cut):
				_uses.cancel_claim.call(_token(action))
				action.status = "waiting"
			continue
		if action.status!="waiting": continue
		var step := _step(action)
		var ref: String = work_id(action.id)
		var scope: Dictionary = _authority.step.call(ref,action.plan,action.index,cut.at)
		if scope.is_empty():
			if action.get("carrying",false) or action.plan.until<=cut.at: _stop(action,"interrupted")
			continue
		var duration := _span(action,cut)
		action.until = scope.until
		action.latest = mini(scope.start_before,scope.until-duration+1)
		if action.latest<=cut.at:
			_stop(action,"expired")
			continue
		if not _eligible(action,cut): continue
		var needs := {}
		action.operator = action.plan.get("operators",{}).get(action.index,action.plan.get("operator",action.team.front()))
		for actor in action.team:
			needs[actor] = {"us":duration,"charge":step.get("cost",0) if actor==action.operator and not action.spent.has(action.index) else 0}
		if step.has("tool"): needs[action.operator]["tool/"+step.tool] = needs[action.operator].charge
		action.duration = duration
		action.attempt += 1
		var attempt := JSON.stringify([ref,action.revision,action.index,action.attempt])
		var quote: Dictionary = cost.quote.call(ref,action.plan,action.index,attempt,needs)
		if quote.is_empty():
			_return_seat(action)
			_stop(action,"interrupted")
			continue
		if step.op=="load" and not _seat(action,cut,step,quote): continue
		action.status = "claiming"
		var eligible := func(): return action.status=="claiming" and _eligible(action,_facts.cursor())
		var span := {"team":action.team,"patient":action.patient,"plan":action.plan}
		if duration>0 and step.op in ["move","load","unload"]:
			var end: int = cut.at+step.duration-action.elapsed
			var ready: bool = Motion.handling(span,step,_facts,cut,end) if step.op!="move" else Motion.establish(action.plan,span,_catalog.methods[action.method],cut.at,end,_facts)
			if ready and cut.at+duration>end:
				for path in span.paths.values():
					var last: Dictionary = path.back().duplicate()
					last.at = cut.at+duration
					path.append(last)
			if not ready:
				_stop(action,"interrupted")
				continue
		var window := {"actor":action.operator,"from":cut.at,"to":cut.at+duration,"paths":span.get("paths",{}),"roots":action.team+[action.patient]}
		_uses.apply_for.call(_token(action),_keys(action),eligible,_receive.bind(action,quote),quote,{"window":window,"passive":action.patient,"work":ref,"step":action.index,"operator":action.operator})

func _receive(granted: bool, generation: int, action: Dictionary, quote: Dictionary) -> String:
	if action.status!="claiming": return "returned"
	if not granted or not cost.hold.call(quote):
		action.status = "blocked"
		_wait_for_release(action)
		return "returned"
	action.lease = generation
	action.held = _keys(action)
	action.expense = quote.attempt
	action.started = _facts.cursor().at
	action.erase("current_effect")
	action.status = "working"
	if action.get("carrying",false): _schedule(action,"perform",action.started+_step(action).duration)
	else: _schedule(action,"open",action.started)
	return "accepted" if action.status=="working" else "returned"

func _finish(action: Dictionary, success: bool, release := true, effect := [], reason := "interrupted") -> void:
	if action.has("expense"):
		var actual := {}
		var step := _step(action)
		var through: int = action.frozen.start if action.has("frozen") else _facts.cursor().at
		var seconds := mini(step.duration+step.get("hold",0),through-action.started-action.get("delay",0))
		for actor in action.team:
			actual[actor] = {"us":seconds,"charge":step.get("cost",0) if actor==action.operator and (action.get("charged",false) or (success and not action.spent.has(action.index))) else 0}
		if step.has("tool"): actual[action.operator]["tool/"+step.tool] = actual[action.operator].charge
		var paid: Array = action.spent.get(action.index,effect) if action.get("charged",false) else effect
		var event := {"operator":action.operator,"method":step.op,"revision":action.revision,"operation":step.op,"result":"completed" if success else "stopped"}
		if not success: event.interruption = reason
		elif not effect.is_empty(): event.confirmed = effect.duplicate()
		if not cost.settle.call(action.expense,actual,paid,event): payment_issue = true
		action.erase("expense")
		action.erase("charged")
	action.erase("frozen")
	action.erase("delay")
	action.erase("resumed_at")
	if release and action.has("lease"):
		_uses.release.call(_token(action),action.lease)
		action.erase("lease")
		action.erase("held")

static func _work_id(action: Dictionary, phase: String) -> String:
	return JSON.stringify([action.id,action.revision,action.index,phase,action.attempt])

func _schedule(action: Dictionary, phase: String, due: int) -> void:
	var id := _work_id(action,phase)
	action.phase = phase
	action.began = _facts.cursor().at
	var step := _step(action)
	var moving: bool = phase=="perform" and step.op in ["move","load","unload"]
	var task := {"id":action.id,"team":action.team,"patient":action.patient,"plan":action.plan}
	if moving and _inside(action,_facts.cursor()):
		task.stationary = true
		moving = false
		due = action.began
	if moving and step.op in ["load","unload"]:
		if not Motion.handling(task,step,_facts,_facts.cursor(),due):
			_stop(action,"interrupted")
			return
	elif moving and not Motion.establish(action.plan,task,_catalog.methods[action.method],action.began,due,_facts):
		_stop(action,"interrupted")
		return
	if moving and _withdrawal_move(action):
		var edge := Zone.first_common(zones[action.plan.exit_zone],task.paths)
		if edge>=0: due = edge
		if due-action.began!=action.duration:
			_stop(action,"interrupted")
			return
	if moving: task.origin_seq = _facts.cursor().seq
	var ticket: Dictionary = _clock.plan(id,0,due,task,moving)
	if ticket.status!="scheduled":
		_stop(action,"interrupted")
		return
	action.ticket = id

func _stop(action: Dictionary, reason: String) -> void:
	if action.status=="arrived" and reason=="paused": return
	action.erase("exchange_wait")
	_uses.cancel_claim.call(_token(action))
	if action.status=="exchanging": _end_exchange(action,false)
	if action.has("ticket"):
		var ticket: Dictionary = _clock.result(action.ticket)
		if ticket.status=="pending":
			_clock.cancel(ticket)
		_motion.discard(action.ticket)
		action.erase("ticket")
	if action.status=="working" and action.get("phase")=="perform":
		var step := _step(action)
		if step.get("resume","restart")=="keep" and step.op not in ["move","load","unload"]:
			action.elapsed += _facts.cursor().at-action.began
		else:
			action.elapsed = 0
	if action.status!="arrived" and action.get("carrying",false) and reason in ["paused","interrupted"] and action.until>_facts.cursor().at and _eligible(action,_facts.cursor(),true):
		_finish(action,false,false,[],reason)
		_return_seat(action)
		_retain_support(action)
		action.erase("latest")
		action.status = "supported"
		return
	action.erase("continuation")
	if action.get("carrying",false) or action.status=="holding":
		_releases[_token(action)] = action.duplicate(true)
		action.carrying = false
	_finish(action,false,true,[],reason)
	_return_seat(action)
	action.status = reason

# Bearers carry weight through their own roots. Only unloading may
# replace a seat with a team, at the very same physical position.
func carrying(patient: String, cut: Dictionary) -> Dictionary:
	if _facts.cursor()!=cut: return {"error":"different_rescue_point"}
	var row: Dictionary = _facts.read(patient,["carriers"],cut).get("facts",{})
	if row.get("carriers",[]).is_empty(): return {"team":[]}
	for action in _actions.values():
		if action.patient==patient and action.get("carrying",false) and _support_roots(action,cut,action.team):
			return {"team":action.team.duplicate()}
	return {"error":"unsettled_support"}

func _support_roots(action: Dictionary, point: Dictionary, team: Array, draft = null) -> bool:
	if team.is_empty() or action.patient in team: return false
	for id in team+[action.patient]:
		var fields := ["placement","carriers"]
		var row: Dictionary = draft.read(id,fields) if draft!=null else _facts.read(id,fields,point).get("facts",{})
		if not row.has("placement"): return false
		var carrying: bool = id==action.patient and action.get("carrying",false)
		if row.get("carriers",[])!=(action.team if carrying else []): return false
		if id==action.patient and not carrying and _step(action).op=="unload":
			if row.placement.get("host")!=action.plan.slot or row.placement.get("relation")!="occupant": return false
		elif row.placement.has("host"): return false
	return true

func _eligible(action: Dictionary, point: Dictionary, supporting := false, incoming := false) -> bool:
	var rule: Dictionary = _catalog.methods[action.method]
	if supporting:
		if not _authority.support.call(work_id(action.id),action.plan,action.index,point.at): return false
	elif action.has("expense") and not cost.current.call(action.expense): return false
	elif _authority.step.call(work_id(action.id),action.plan,action.index,point.at).is_empty(): return false
	var patient: Dictionary = _facts.position(action.patient,point)
	if patient.status!="ok":
		return false
	var subject: Dictionary = _facts.read(action.patient,["pose","identity"],point).get("facts",{})
	if not subject.has("identity"):
		return false
	var step := _step(action)
	if step.op=="load" and not supporting and action.status in ["claiming","working"]:
		if _loading(action,point,point.at)!="ok": return false
	if action.get("carrying",false) and not incoming and not _support_roots(action,point,action.team): return false
	for actor in action.team:
		var row: Dictionary = _facts.read(actor,["body_limits","stress_limits"],point).get("facts",{})
		if row.is_empty() and _facts.position(actor,point).status!="ok": return false
		for name in ["body_limits","stress_limits"]:
			for item in row.get(name,{}).values():
				for block in item.get("blocks",[]):
					if block in rule.resources or block in step.get("resources",[]) or block in ["rescue",action.method]:
						return false
		if actor!=action.patient:
			var where: Dictionary = _facts.position(actor,point)
			if where.status!="ok":
				return false
			var a: Vector3 = where.pose.point + where.pose.basis*rule.get("origin",Vector3.ZERO)
			var b: Vector3 = patient.pose.point + patient.pose.basis*rule.get("contact",Vector3.ZERO)
			if not _reach.call(actor,action.patient,a,b,rule.reach):
				return false
	if step.has("tool") and (not action.spent.has(action.index) or step.get("retain_tool",false)):
		var tool: String = action.plan.get("tools",{}).get(step.tool,"")
		var mass: float = _facts.read(action.patient,["mass"],point).get("facts",{}).get("mass",0.0) if step.op in ["move","load","unload"] else 0.0
		if not available.call(action.team,tool,step,not action.spent.has(action.index),mass,point):
			return false
	return true

func requires_movement(job: Dictionary) -> bool:
	var action: Dictionary = _actions.get(job.data.id,{})
	return action.get("status")=="working" and action.get("phase")=="perform" and _step(action).op in ["move","load","unload"]

func reservation_valid(job: Dictionary) -> bool:
	var action: Dictionary = _actions.get(job.data.id,{})
	if action.get("ticket",action.get("frozen",{}).get("id"))!=job.id or action.phase!="perform": return false
	if job.id!=_work_id(action,"perform") or action.began!=action.started: return false
	var begin: int = action.began+action.get("delay",0)
	if begin>job.start or begin<action.began or job.start>=job.due or job.due>action.until: return false
	var at: int = job.start if action.has("frozen") else _facts.cursor().at
	if job.start!=at: return false
	var original: Dictionary = _facts.at_time(action.began)
	if not original.has("seq"): return false
	if job.data.has("origin_seq"): original.seq = job.data.origin_seq
	if _step(action).op in ["load","unload"]:
		if not action.get("carrying",false) or job.data.plan!=action.plan or job.data.patient!=action.patient or job.data.team!=action.team: return false
		var step := _step(action)
		if job.data.get("transfer")!={"formation":step.formation,"direction":step.direction,"resource":""}: return false
		if job.due!=begin+step.duration: return false
		var desired := Motion.target(action.plan,_facts,original)
		if desired.is_empty(): return false
		var paths: Dictionary = job.data.paths
		if paths.size()!=action.team.size()+1: return false
		for id in action.team+[action.patient]:
			var path: Array = paths.get(id,[])
			if path.size()!=2 or not Motion.Track.valid(path) or path.front().at!=begin or path.back().at!=job.due: return false
			var start: Dictionary = _facts.read(id,["placement"],original).get("facts",{})
			if start.get("placement")!=Motion.Track.placement(path.front()): return false
			var actual: Dictionary = _facts.read(id,["placement"]).get("facts",{})
			var here := Motion.Track.interpolate(path,at)
			if actual.get("placement")!=Motion.Track.placement(here): return false
			var end := desired if id==action.patient else Motion.Track.placement(path.front())
			if Motion.Track.placement(path.back())!=end: return false
		return true
	if job.data.plan!=action.plan or job.data.team!=action.team or job.data.patient!=action.patient: return false
	var full: int = begin+_step(action).duration
	var edge := Zone.first_common(zones[action.plan.exit_zone],job.data.paths) if _withdrawal_move(action) else -1
	if job.due!=(full if edge<0 else edge) or job.due!=begin+action.get("duration",_step(action).duration): return false
	var starts := {}
	for id in action.team+[action.patient]:
		var path: Array = job.data.get("paths",{}).get(id,[])
		if not Motion.Track.valid(path) or path.front().at!=begin or path.back().at!=full: return false
		starts[id] = Motion.Track.placement(path.front())
		if _facts.read(id,["placement"],original).get("facts",{}).get("placement")!=starts[id]: return false
		var here := Motion.Track.interpolate(path,at)
		if _facts.read(id,["placement"]).get("facts",{}).get("placement")!=Motion.Track.placement(here): return false
	var destination := Motion.target(action.plan,_facts,_facts.cursor())
	if destination.is_empty(): return false
	var expected := Motion.translated(action.plan,starts,starts[action.patient].point,destination.point,_catalog.methods[action.method].reach,begin,full)
	return not expected.is_empty() and job.data.paths==expected

# Only the active transport attempt shares a movement clock. A signal
# triggered by the same action has its own, unrelated expense.
func payment_proven(request: Dictionary, cut: Dictionary) -> bool:
	var action: Dictionary = _actions.get(request.id.trim_prefix("rescue/"),{})
	if action.get("expense")!=request.attempt: return true
	if action.status=="exchanging":
		var exchange: Dictionary = request.transport
		var duration: int = _catalog.methods[action.method].exchange_duration
		var ticket: Dictionary = _clock.pending_work().get(action.ticket,{})
		if action.ticket!=action.expense or ticket.get("start")!=action.exchange_start or ticket.get("due")!=action.exchange_end:
			return false
		if exchange.start!=action.exchange_start or action.exchange_end!=exchange.start+duration or action.exchange_end>exchange.until or not exchange.span.is_empty():
			return false
		var expected := {}
		for actor in action.team+action.exchange.team: expected[actor] = duration
		return exchange.durations==expected
	if action.status!="working" or action.phase!="perform": return true
	var step := _step(action)
	if step.op not in ["move","load","unload"]: return true
	var bill: Dictionary = request.transport
	if bill.start!=action.started or bill.until!=action.until or bill.durations.size()!=action.team.size(): return false
	var duration: int = action.get("duration",step.duration+step.get("hold",0))
	for actor in action.team:
		if bill.durations.get(actor)!=duration: return false
	var through: int = action.frozen.start if action.has("frozen") else cut.at
	var elapsed: int = through-action.began-action.get("delay",0)
	if elapsed!=bill.span.get("duration",0) or elapsed<0 or elapsed>=duration: return false
	if elapsed>0 and (bill.span.team!=action.team or bill.span.through>through): return false
	var due: int = cut.at+(duration-elapsed)
	if step.op=="load" and _loading(action,cut,due)!="ok": return false
	if action.has("frozen") and (cut.at>=_expiry(action,cut) or (not field.active(work_id(action.id)) and _changed(action,action.frozen,cut))): return false
	return due<=action.until

func physical_paths(job: Dictionary) -> Dictionary:
	return Motion.paths(job.data)

func limit(job: Dictionary, start: int, through: int, _peers: Array) -> int:
	var action: Dictionary = _actions[job.data.id]
	if not _eligible(action,_facts.cursor()):
		return start
	return _motion.limit(job,start,through,_catalog.methods[action.method],_facts.cursor())

func _lift(action: Dictionary, step: Dictionary, draft, point: Dictionary) -> bool:
	var plan: Dictionary = action.plan
	if not plan.get("slot") is String or action.patient in action.team: return false
	if not _support_roots(action,point,action.team,draft): return false
	if Motion.target(plan,_facts,point).is_empty(): return false
	var transfer = _facts.begin(draft.key,action.patient,"lift",point)
	if step.op=="unload":
		draft.read(plan.slot,["kind","capacity","hull","placement"])
		if _uses.admission.call(plan.slot,false,point)!="ok": return false
		if plan.target.has("host"): return false
		var prior: Dictionary = _facts.position(action.patient,point)
		if prior.status!="ok": return false
		var limits: Dictionary = _motion.constraints.call(action.patient)
		if limits.has("error") or limits.trapped: return false
		var shift: Vector3 = plan.target.point-prior.pose.point
		for normal in limits.normals:
			if shift.dot(normal)>0: return false
		var current := {"point":prior.pose.point,"basis":prior.pose.basis}
		transfer.set_fact(action.patient,"placement",current)
		transfer.spatial = {"actor":action.patient,"target":current}
	elif plan.target.get("host")!=plan.slot: return false
	transfer.set_fact(action.patient,"carriers",action.team)
	draft.include(transfer)
	return true

func _transfer(action: Dictionary, step: Dictionary, draft, point: Dictionary) -> bool:
	var plan: Dictionary = action.plan
	if not action.get("carrying",false): return false
	if step.op=="load":
		var permit = _uses.redeem.call(draft.key,action.patient,plan.slot,action.get("seat",""),point,_care_claim(action))
		if permit.status!="ok":
			action.denial = permit.status
			return false
		draft.require("D2")
		draft.include(permit.part)
	else:
		var release = _facts.begin(draft.key,action.patient,"lower",point)
		release.deliver("E3",{"type":"released_support"})
		draft.include(release)
	draft.set_fact(action.patient,"carriers",[])
	return true

func _supply_step(action: Dictionary, draft, step: Dictionary, point: Dictionary, final: bool) -> bool:
	if not step.has("tool") or (action.spent.has(action.index) and not step.get("retain_tool",false)):
		return true
	var item: String = action.plan.get("tools",{}).get(step.tool,"")
	var at_start: bool = step.get("charge","finish")=="start"
	var charge: bool = (action.phase=="open" if at_start else final) and not action.spent.has(action.index)
	var load: float = _facts.read(action.patient,["mass"]).get("facts",{}).get("mass",0.0) if step.op in ["move","load","unload"] else 0.0
	if charge: draft.record.debit = step.get("cost",0)
	if action.phase=="open":
		var use: Dictionary = _uses.redeem_tool.call(draft.key,action.operator,item,work_id(action.id),action.index,point,action.lease,_token(action))
		if use.status=="ok": draft.include(use.part)
		elif use.status!="free": return false
	var part = _supply.call(draft.key,action.team,item,step,charge,load,point)
	if part==null:
		return false
	draft.include(part)
	return true

func prepare(job: Dictionary, at: int) -> Dictionary:
	var action: Dictionary = _actions[job.data.id]
	var point: Dictionary = _facts.cursor()
	var step := _step(action)
	var rule: Dictionary = _catalog.methods[action.method]
	if action.status=="exchanging":
		if at!=action.exchange_end or job.start!=action.exchange_start or job.id!=action.expense or not _can_exchange(action,point):
			return {"result":{"status":"interrupted"}}
		var handoff = _facts.begin(job.id,action.patient,"change_bearers",point)
		if not _support_roots(action,point,action.exchange.team,handoff): return {"result":{"status":"interrupted"}}
		handoff.set_fact(action.patient,"carriers",action.exchange.team)
		handoff.record = {"work":work_id(action.id),"step":action.index,"expense":action.expense,
			"patient":action.patient,"method":action.method,"old":action.team,"new":action.exchange.team,"from":job.start,"to":at}
		return {"group":handoff}
	if not _eligible(action,point):
		return {"result":{"status":"interrupted"}}
	var performing: bool = action.phase=="perform"
	var arrived := _at_boundary(action,job,at)
	var final: bool = performing and (at==job.due or arrived)
	var handling: bool = step.op in ["load","unload"]
	var moving: bool = performing and (step.op=="move" or handling) and not job.data.get("stationary",false)
	if moving:
		if at<=job.start:
			var measured: Dictionary = _motion.report(job.id)
			return {"result":{"status":measured.get("status","interrupted")}}
		point.at = job.start
	var draft = _facts.begin(job.id,action.operator,"rescue_step",point,str(at))
	draft.record = {"work":work_id(action.id),"expense":action.expense,"outward":"rescue","carried":handling or (step.op=="move" and rule.get("carry",false)),"end":final,"method":action.method,"index":action.index,"from":job.start,"to":at,
		"participants":action.team,"recipient":action.patient,"phase":action.phase}
	if not _supply_step(action,draft,step,point,final):
		return {"result":{"status":"supply_changed"}}
	if handling and action.phase=="open" and not _lift(action,step,draft,point):
		return {"result":{"status":"lift_unavailable"}}
	if moving and not _motion.contribute(job,at,_facts,draft,action.plan.target if handling and final else {}):
		return {"result":{"status":"blocked"}}
	if step.op=="move" and rule.get("carry",false) and action.patient not in action.team:
		if action.phase=="open" and not _support_roots(action,point,action.team,draft):
			return {"result":{"status":"lift_unavailable"}}
		if arrived: draft.record.arrived = action.plan.exit_zone
		elif action.phase=="open" or final:
			draft.set_fact(action.patient,"carriers",[] if final else action.team)
			if final:
				var release = _facts.begin(draft.key,action.patient,"lower",point)
				release.deliver("E3",{"type":"released_support"})
				draft.include(release)
	var signs := {}
	if final:
		if step.op in ["load","unload"] and not _transfer(action,step,draft,point):
			return {"result":{"status":"handoff_unavailable"}}
		if step.op=="clear":
			var obstacle: String = action.plan.get("obstacle","")
			var box: AABB = action.plan.get("region",AABB())
			var here: Dictionary = _facts.position(draft.subject,point)
			if not box.has_volume() or here.status!="ok" or box.get_center().distance_to(here.pose.point)+box.size.length()*0.5>rule.reach:
				return {"result":{"status":"beyond_reach"}}
			if not _reach.call(draft.subject,obstacle,here.pose.point,box.get_center(),rule.reach):
				return {"result":{"status":"obstructed"}}
			draft.act_on(obstacle,{"region":box,"work":step.work})
		if step.op in ["handover","evacuate"] and (not action.plan.has("receiver") or action.plan.receiver==draft.subject):
			return {"result":{"status":"not_received"}}
		if step.op=="evacuate":
			var destination: Dictionary = rule.get("destination",{})
			var target: Dictionary = _facts.position(action.patient,_facts.cursor())
			if not destination.get("area") is AABB or target.status!="ok" or not destination.area.has_point(target.pose.point):
				return {"result":{"status":"outside_handoff"}}
		var care = _care.call(_contact(action),action.index,_facts.cursor())
		if care==null:
			return {"result":{"status":"no_contact"}}
		draft.include(care.part)
		signs = care.get("signs",{})
	if moving and not final:
		return {"group":draft,"continue":true}
	for actor in action.team:
		var feedback = draft if actor==draft.subject else _facts.begin(draft.key,actor,"rescue_contact",point)
		var cue: Dictionary = rule.get("feedback",{}).duplicate(true)
		cue.action_trace = {"action":work_id(action.id),"version":action.revision,"step":action.index,"attempt":action.attempt}
		cue.sensation = step.op if final else "contact"
		cue.action_trace.outcome = cue.sensation
		cue.area = action.zone
		cue.intensity = cue.get("intensity",1.0)
		if not signs.is_empty() and actor==action.plan.get("examiner",action.team.front()):
			cue.examination = signs
			cue.examined = action.plan.patient
		feedback.feedback(cue,at)
		if feedback!=draft:
			draft.include(feedback)
	return {"group":draft,"continue":moving and not final}

# A bearer is still supporting the patient while geometry is missing.
# Only the unperformed duration is shifted. No second lift or tool charge.
func _area(work: Dictionary, action: Dictionary) -> AABB:
	var radius: float = _motion.passage.radius(_catalog.methods[action.method].movement)
	var line: Array = work.data.paths[action.team.front()]
	var region := AABB(Motion.Track.interpolate(line,work.start).point,Vector3.ZERO)
	for path in work.data.paths.values():
		region = region.expand(Motion.Track.interpolate(path,work.start).point).expand(path.back().point)
	return region.grow(radius)

func _freeze(action: Dictionary, job: Dictionary, reason: String) -> void:
	_motion.discard(job.id)
	action.erase("ticket")
	var cut: Dictionary = _facts.cursor()
	var work := {"id":job.id,"generation":job.generation,"data":job.data,"start":job.start,
		"due":job.due,"at":cut.at,"seq":cut.seq}
	work.geometry = local_basis.call(_area(work,action))
	work.remeasure = reason=="obsolete_geometry" and cut.at>job.start
	var paths: Dictionary = work.data.paths.duplicate(true)
	for key in paths:
		var part: Array = Motion.Track.section(paths[key],work.start,work.due)
		for knot in part: knot.at += cut.at-work.start
		paths[key] = part
	var probe: Dictionary = clearance.call(cut,{"actor":action.operator,"roots":paths.keys(),"from":cut.at,"to":work.due+cut.at-work.start,"paths":paths})
	if probe.get("next",-1)>cut.at: work.retry = probe.next
	action.frozen = work
	_try_opening(action)
	_uses.stationary.call(_token(action),action.lease)

func retry_opening(id: String, cut: Dictionary) -> void:
	var action: Dictionary = _actions.get(id.trim_prefix("rescue/"),{})
	if not action.has("frozen") or work_id(action.id)!=id or action.get("opened",false): return
	if cut.at>=_expiry(action,cut) or not _eligible(action,cut) or not reservation_valid(action.frozen): return
	if _changed(action,action.frozen,cut) or _authority.pause.call(id,action.team): return
	_try_opening(action)

func _try_opening(action: Dictionary) -> void:
	if action.get("opened",false): return
	for actor in action.team:
		if field.opening(work_id(action.id),actor,_area(action.frozen,action),action.index):
			action.opened = true
			break

func _changed(action: Dictionary, work: Dictionary, cut: Dictionary) -> bool:
	if work.remeasure or local_basis.call(_area(work,action),work.seq,work.geometry)!=work.geometry: return true
	if cut.seq<=work.seq: return false
	var prior := {"run":cut.run,"seq":work.seq,"at":work.at}
	for actor in work.data.paths:
		var change: Dictionary = _facts.changes(actor,["placement","members","pose","body_limits","stress_limits"],prior,cut,1)
		if not change.get("changes",[]).is_empty(): return true
	return false

func _expiry(action: Dictionary,cut: Dictionary) -> int:
	var scope: Dictionary = _authority.step.call(work_id(action.id),action.plan,action.index,cut.at)
	if scope.is_empty(): return cut.at
	var limit := mini(action.until,scope.until)
	if action.has("seat_basis"): limit = mini(limit,action.seat_basis.until)
	return limit-(action.frozen.due-action.frozen.start)+1

func _continue_transport(action: Dictionary, cut: Dictionary) -> void:
	var work: Dictionary = action.frozen
	var remaining: int = work.due-work.start
	if cut.at>=_expiry(action,cut) or not _eligible(action,cut):
		_stop(action,"interrupted")
		return
	if _step(action).op=="load" and _loading(action,cut,cut.at+remaining)!="ok":
		_stop(action,"interrupted")
		return
	if not reservation_valid(work):
		_stop(action,"interrupted")
		return
	if field.active(work_id(action.id)) or not _changed(action,work,cut): return
	var delay: int = cut.at-work.start
	var data: Dictionary = work.data.duplicate(true)
	for path in data.paths.values():
		for knot in path: knot.at += delay
	var window := {"actor":action.operator,"roots":data.paths.keys(),"paths":data.paths,"from":cut.at,"to":cut.at+remaining}
	var original: int = action.lease
	var valid := func():return action.has("frozen") and action.get("lease")==original and _facts.cursor()==cut and _eligible(action,cut)
	var receive := func(granted: bool, generation: int):
		if not valid.call(): return "returned"
		if not granted:
			work.remeasure = false
			work.geometry = local_basis.call(_area(work,action))
			work.seq = cut.seq
			work.at = cut.at
			_uses.listen.call(_token(action),action.held,func():work.remeasure = true)
			return "returned"
		var receipt: Dictionary = _clock.plan(work.id,work.generation,cut.at+remaining,data,true)
		if receipt.status!="scheduled":
			work.remeasure = true
			return "returned"
		action.lease = generation
		action.delay = action.get("delay",0)+delay
		action.resumed_at = cut.at
		action.ticket = work.id
		action.erase("frozen")
		return "accepted"
	_uses.apply_for.call(_token(action),action.held,valid,receive,{},{"window":window,"passive":action.patient,"work":work_id(action.id),"step":action.index,"operator":action.operator})

func settled(job: Dictionary, reply: Dictionary) -> void:
	var action: Dictionary = _actions[job.data.id]
	if action.status=="exchanging":
		action.erase("ticket")
		_end_exchange(action,reply.status=="applied",reply.get("effect",[]))
		return
	var step := _step(action)
	if reply.status!="applied":
		if job.continuous and (reply.status in Motion.WAIT or reply.status=="blocked"):
			_freeze(action,job,reply.status)
			return
		_stop(action,"interrupted")
		return
	action.current_effect = reply.effect
	if action.phase=="perform" and step.op in ["move","load","unload"]:
		_motion.discard(job.id,str(reply.seq))
	if reply.get("physical",{}).has("stopped"):
		action.get_or_add("stops",[]).append(reply.effect)
		_stop(action,"interrupted")
		reply.status = "interrupted"
		return
	var arrived := _at_boundary(action,job,reply.at)
	if reply.at<job.due and not arrived: return
	action.erase("ticket")
	var debit_phase := "open" if step.get("charge","finish")=="start" else "perform"
	if action.phase==debit_phase and step.has("tool") and step.get("cost",0)>0 and not action.spent.has(action.index):
		action.spent[action.index] = reply.effect
		action.charged = true
		if not step.get("retain_tool",false):
			action.held = _keys(action)
			_uses.narrow.call(_token(action),action.lease,action.held)
	if action.phase=="open":
		if step.op in ["load","unload"] or (step.op=="move" and _catalog.methods[action.method].get("carry",false) and action.patient not in action.team):
			action.carrying = true
		_schedule(action,"perform",reply.at+step.duration-action.elapsed)
		return
	if action.phase=="perform":
		action.carrying = arrived
		action.log.append({"effect":reply.effect,"at":reply.at,"team":action.team,"index":action.index})
		if arrived:
			_finish(action,true,false,reply.effect)
			_retain_support(action)
			action.status = "arrived"
			return
		if step.op=="support":
			action.status = "holding"
			_schedule(action,"hold",reply.at+step.hold)
			return
	_finish(action,true,true,reply.effect)
	action.erase("seat")
	action.erase("seat_basis")
	action.elapsed = 0
	action.index += 1
	if action.index==_catalog.methods[action.method].steps.size():
		action.status = "completed"
		_authority.stop.call(work_id(action.id))
	else:
		action.erase("latest")
		action.status = "waiting"

func participation(cut: Dictionary, rows: Dictionary) -> void:
	for action in _actions.values():
		if action.status=="exchanging" or not action.has("expense") or not action.has("current_effect") or rows.has(action.expense): continue
		var end: int = action.frozen.start if action.has("frozen") else cut.at
		var step := _step(action)
		var length := clampi(end-action.started-action.get("delay",0),0,step.duration+step.get("hold",0))
		var people := {}
		for actor in action.team:
			people[actor] = {"us":length,"charge":step.get("cost",0) if actor==action.operator and action.get("charged",false) else 0}
		rows[action.expense] = {"action":work_id(action.id),"step":action.index,"revision":action.revision,"start":action.started,
			"at":end,"effect":action.current_effect,"people":people,"operator":action.operator,"method":step.op,"result":"active","duty":action.plan.get("duty","")}

func next_at() -> int:
	var edge: int = -1 if _releases.is_empty() else _facts.cursor().at
	for action in _actions.values():
		if action.has("frozen"):
			var cut: Dictionary = _facts.cursor()
			var expiry := maxi(cut.at,mini(_expiry(action,cut),action.frozen.get("retry",action.until)))
			if edge<0 or expiry<edge: edge = expiry
		elif action.status in ["waiting","blocked"]:
			var latest: int = action.get("latest",action.plan.until)
			if edge<0 or latest<edge: edge = latest
		elif action.status=="arrived":
			if action.until<9223372036854775807 and (edge<0 or action.until+1<edge): edge = action.until+1
		elif action.status in ["working","holding","supported","exchanging"]:
			if edge<0 or action.until<edge: edge = action.until
	return edge

func collect_due(cut: Dictionary) -> Dictionary:
	for action in _actions.values():
		if action.has("frozen") and action.frozen.get("retry",cut.at+1)<=cut.at:
			action.frozen.erase("retry")
			action.frozen.remeasure = true
		if action.has("frozen") and cut.at>=_expiry(action,cut):
			_stop(action,"interrupted")
			continue
		if action.status in ["waiting","blocked"] and action.get("carrying",false) and (cut.at>=action.until or not _eligible(action,cut,true)):
			_stop(action,"lost_support")
			continue
		if action.status in ["waiting","blocked"] and action.get("latest",action.plan.until)<=cut.at:
			_stop(action,"expired")
		if action.status=="exchanging" and not _can_exchange(action,cut): _stop(action,"interrupted")
		if action.status=="arrived" and (action.until<cut.at or not _eligible(action,cut,true)):
			_stop(action,"interrupted")
		if action.status in ["working","holding","supported"] and (action.until<=cut.at or not _eligible(action,cut,action.status=="supported")):
			_stop(action,"interrupted")
	var groups := []
	for key in _releases:
		var action: Dictionary = _releases[key]
		var part = _facts.begin(key,action.patient,"release_assistance",cut)
		if action.get("carrying",false):
			part.set_fact(action.patient,"carriers",[])
			part.deliver("E3",{"type":"released_support"})
		if action.status=="holding":
			var release = _care.call(_contact(action),action.index,cut,true)
			if release==null:
				return {"error":"missing_support"}
			part.include(release.part)
		part.record = {"key":key}
		groups.append(part)
	return {"groups":groups,"again":not groups.is_empty()}

func applied(receipts: Dictionary) -> String:
	for group in receipts:
		if receipts[group].status!="applied":
			return "assistance_release"
		_releases.erase(group.record.key)
	return ""

func capture() -> Dictionary:
	return {"version":2,"serial":_motion.capture(),"actions":_actions.duplicate(true),"releases":_releases.duplicate(true)}

var prior_claims := false
var previous_field_work := {}

func restore(saved: Dictionary) -> bool:
	if not saved.get("actions") is Dictionary or not saved.get("releases") is Dictionary or (saved.get("version")!=2 and (not saved.actions.is_empty() or not saved.releases.is_empty())):
		return false
	_actions = saved.actions.duplicate(true)
	_releases = saved.releases.duplicate(true)
	_motion.restore(saved.serial)
	for action in _actions.values():
		if not _catalog.methods.has(action.method):
			return false
		if action.get("carrying",false):
			if not _support_roots(action,_facts.cursor(),action.team): return false
		if action.get("exchange_wait",false):
			if action.status!="supported" or not action.has("exchange"): return false
			_uses.listen.call(_token(action),_exchange_keys(action),func():action.erase("exchange_wait"))
		if action.has("frozen"):
			var work: Dictionary = action.frozen
			if not work.has_all(["start","due","at","seq","geometry","generation","id","remeasure","data"]): return false
			if action.status!="working" or action.has("ticket") or not requires_movement(work): return false
			var cut: Dictionary = _facts.cursor()
			if work.start>work.at or work.at>cut.at or work.seq>cut.seq or (work.remeasure and not previous_field_work.has(work_id(action.id))): return false
			if work.due-work.start>action.until-cut.at or work.data.id!=action.id: return false
			var receipt: Dictionary = _clock.result(work.id)
			if (receipt.status not in Motion.WAIT and receipt.status!="blocked") or receipt.generation!=work.generation: return false
			if not reservation_valid(work) or not _recover(action): return false
			continue
		if action.status=="blocked": _wait_for_release(action)
		if action.status=="arrived":
			if action.log.is_empty() or not _inside(action,_facts.cursor()) or action.has("expense"): return false
		if action.status in ["supported","arrived"] or (action.get("carrying",false) and action.status in ["blocked","waiting"]):
			if action.has("ticket") or not action.get("carrying",false) or not _recover(action): return false
		elif action.status in ["working","holding","exchanging"]:
			if not action.has("ticket") or _clock.result(action.ticket).status!="pending" or not _recover(action):
				return false
	return true

func close() -> void:
	_closed = true
	_facts.revoke()
	_authority.clear()
	_uses.clear()
	_motion.passage = null
	_care = Callable()
	_supply = Callable()
	field = null
	_reach = Callable()

func _recover(action: Dictionary) -> bool:
	var keys := _keys(action)
	if action.status=="exchanging": keys = _exchange_keys(action)
	elif action.get("carrying",false) and action.status in ["supported","waiting","blocked","arrived"]: keys = _support_keys(action)
	if prior_claims:
		var original: Array = keys.filter(func(key):return (key.key if key is Dictionary else key)[0]!="reservation")
		if action.get("held")!=original: return false
		if original!=keys:
			if _step(action).op!="load" or not action.has("ticket") and not action.has("frozen"): return false
			action.held = keys.duplicate(true)
	elif action.get("held")!=keys: return false
	var window := {}
	var rule := {"work":work_id(action.id),"step":action.index,"passive":action.patient,"operator":action.operator}
	if action.has("frozen"):
		var frozen: Dictionary = action.frozen
		if _uses.subscribed.call(_token(action)): _uses.listen.call(_token(action),keys,func():frozen.remeasure = true)
	elif action.status=="exchanging":
		var roots: Array = action.team+[action.patient]
		for actor in action.exchange.team:
			if actor not in roots: roots.append(actor)
		window = {"actor":action.team.front(),"from":action.exchange_start,"to":action.exchange_end,"roots":roots,"paths":{}}
	elif action.status in ["working","holding"]:
		var work: Dictionary = _clock.pending_work().get(action.ticket,{})
		if work.is_empty(): return false
		var paths: Dictionary = work.data.get("paths",{})
		window = {"actor":action.operator,"from":action.started,"to":action.started+action.duration,"paths":paths,"roots":action.team+[action.patient]}
		if action.has("delay"):
			if not action.has("resumed_at"):
				if not prior_claims: return false
				action.resumed_at = work.start
			window.from = action.resumed_at
			window.to = work.due
			window.roots = paths.keys()
		if action.phase=="hold" and window.to!=work.due: return false
	rule.window = window
	if not window.is_empty(): rule.origin = _facts.at_time(window.from)
	return _uses.recover_window.call(_token(action),keys,action.get("lease",0),rule)

static func _contact(action: Dictionary) -> Dictionary:
	return {"id":action.id,"revision":action.revision,"patient":action.patient,"zone":action.zone,"method":action.method,
		"team":action.team.duplicate(),"operator":action.operator,"receiver":action.plan.get("receiver","")}

func _incoming(action: Dictionary) -> Dictionary:
	var incoming := action.duplicate()
	incoming.plan = action.exchange
	incoming.team = action.exchange.team
	incoming.revision = action.exchange.revision
	return incoming

func _exchange_keys(action: Dictionary) -> Array:
	var keys := _support_keys(action)
	for item in _support_keys(_incoming(action)):
		if item not in keys: keys.append(item)
	return keys

func _can_exchange(action: Dictionary, point: Dictionary) -> bool:
	if not action.has("exchange") or not action.get("carrying",false): return false
	var approved: Dictionary = _authority.exchange.call(work_id(action.id),action.plan,action.exchange,action.index,point.at)
	if approved.is_empty() or approved.until<action.get("exchange_end",point.at): return false
	if action.status!="exchanging" and point.at>=approved.start_before: return false
	return _eligible(action,point,true) and _support_roots(action,point,action.exchange.team) and _eligible(_incoming(action),point,false,true)

func _offer_exchange(action: Dictionary, point: Dictionary) -> void:
	var duration: int = _catalog.methods[action.method].exchange_duration
	action.exchange_end = point.at+duration
	if not _can_exchange(action,point): return
	var ref := work_id(action.id)
	action.attempt += 1
	var attempt := JSON.stringify([ref,"exchange",action.revision,action.attempt])
	var demands := {}
	for actor in action.team+action.exchange.team: demands[actor] = {"us":duration}
	var quote: Dictionary = cost.quote.call(ref,action.exchange,action.index,attempt,demands,action.plan)
	if quote.is_empty(): return
	var valid := func(): return action.status=="supported" and _can_exchange(action,_facts.cursor())
	var roots: Array = action.team+[action.patient]
	for actor in action.exchange.team:
		if actor not in roots: roots.append(actor)
	var window := {"actor":action.team.front(),"from":point.at,"to":action.exchange_end,"roots":roots,"paths":{}}
	_uses.apply_for.call(_token(action),_exchange_keys(action),valid,_take_exchange.bind(action,quote),quote,{"window":window,"passive":action.patient,"work":ref,"step":action.index,"operator":action.operator})

func _take_exchange(granted: bool, generation: int, action: Dictionary, quote: Dictionary) -> String:
	if not granted and _can_exchange(action,_facts.cursor()):
		action.exchange_wait = true
		_uses.listen.call(_token(action),_exchange_keys(action),func():action.erase("exchange_wait"))
	if not granted or not _can_exchange(action,_facts.cursor()) or not cost.hold.call(quote): return "returned"
	var ticket: Dictionary = _clock.plan(quote.attempt,0,action.exchange_end,{"id":action.id})
	if ticket.status!="scheduled":
		cost.settle.call(quote.attempt,{})
		return "returned"
	action.claim = _token(action)
	action.exchange_start = _facts.cursor().at
	action.expense = quote.attempt
	action.held = _exchange_keys(action)
	action.lease = generation
	action.ticket = quote.attempt
	action.status = "exchanging"
	return "accepted"

func _end_exchange(action: Dictionary, success: bool, effect := []) -> void:
	var elapsed: int = _facts.cursor().at-action.exchange_start
	var actual := {}
	for actor in action.team+action.exchange.team: actual[actor] = {"us":elapsed}
	cost.settle.call(action.expense,actual,effect)
	action.erase("expense")
	if success:
		_return_seat(action)
		_authority.end_exchange.call(work_id(action.id),action.exchange)
		action.plan = action.exchange
		action.team = action.plan.team
		action.revision = action.plan.revision
		action.erase("latest")
		action.until = action.plan.until-1
		action.elapsed = 0
	_retain_support(action)
	action.erase("exchange_wait")
	action.erase("exchange")
	action.erase("exchange_end")
	action.erase("exchange_start")
	action.status = "waiting" if success else "supported"

func _wait_for_release(action: Dictionary) -> void:
	var notify := func():
		if action.status=="blocked": action.status = "waiting"
	_uses.listen.call(_token(action),_keys(action),notify)

func action_stage(id: String, actor: String) -> Dictionary:
	var work: Dictionary = _actions.get(id,{})
	if work.is_empty() or actor not in work.team or work.status in ["completed","cancelled","expired","paused","lost_support"]: return {}
	return {"step":work.index,"support":work.get("carrying",false)}
