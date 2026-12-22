extends RefCounted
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
	queue.after_settlement(_advance)

func input_for(proof: Dictionary, role: String) -> Callable:
	var grant: Dictionary = _rights.grant.call(proof,role)
	if grant.is_empty():
		return Callable()
	return choose.bind(proof.duplicate(true),role,grant.actor,grant.term)

func choose(op: String, id: String, revision: int, plan: Dictionary, proof: Dictionary, role: String, actor: String, term: int) -> Dictionary:
	if _closed or not _facts.accepting_input() or id=="" or revision<1 or not Values.plain(plan):
		return {"status":"obsolete"}
	var current: Dictionary = _rights.grant.call(proof,role)
	if current.get("actor")!=actor or current.term!=term:
		return {"status":"expired"}
	var job: Dictionary = _work.get(id,{})
	var cut: Dictionary = _facts.cursor()
	if op in ["progress","pause","cancel","decline"]:
		if job.is_empty() or revision!=job.revision or actor not in job.plan.team: return {"status":"unknown"}
		var vote: Dictionary = job.votes.get(actor,{})
		if vote.is_empty():
			var invitation := {"kind":"work_invitation","owner":_owner,"id":id,"revision":revision,"plan":job.plan}
			if op!="decline" or job.status!="waiting" or job.plan.until<=cut.at or invitation not in current.known:
				return {"status":"unknown"}
			_stop(job,"declined")
			return {"status":"declined"}
		if vote.term!=term or not _rights.active.call(actor,vote,job.plan,cut.at): return {"status":"unknown"}
		if op!="progress" and job.status in ["waiting","working","paused","ready"]:
			_stop(job,"paused" if op=="pause" else "cancelled")
		return _visible(job)
	if op not in ["agree","resume","take_over"] or not plan.get("team") is Array or actor not in plan.team:
		return {"status":"invalid_choice"}
	if not plan.get("until") is int or plan.until<=cut.at or not plan.get("budget") is int or plan.budget<0 or plan.get("risk",-1)<0:
		return {"status":"invalid_scope"}
	for member in plan.team:
		if plan.team.count(member)!=1 or (member!=actor and member not in current.known):
			return {"status":"unknown_participant"}
	for item in [plan.get("item")]+plan.get("tools",{}).values()+plan.get("materials",{}).values():
		if item not in current.known:
			return {"status":"unknown_object"}
	for field in ["socket","station","tractor"]:
		if plan.has(field) and plan[field] not in current.known:
			return {"status":"unknown_object"}
	if not plan.get("operators",{}) is Dictionary or (plan.has("operator") and plan.operator not in plan.team):
		return {"status":"unknown_operator"}
	for member in plan.get("operators",{}).values():
		if member not in plan.team: return {"status":"unknown_operator"}
	if plan.has("recipient") and plan.recipient not in plan.team:
		return {"status":"missing_recipient"}
	if not plan.get("method") is String or not plan.get("item") is String:
		return {"status":"incomplete"}
	if _owner=="E3.vehicle":
		if not current.known.any(func(record):return record is Dictionary and record.get("kind")=="vehicle" and record.get("version")==1 and record.get("actor")==actor and record.get("term")==term and record.get("item")==plan.item and record.get("until",-1)>cut.at and plan.method in record.get("methods",[])):
			return {"status":"unknown_method"}
		if not job.is_empty():
			var prior: Dictionary = job.votes.get(actor,{})
			var member: bool = prior.get("term")==term and _rights.active.call(actor,prior,job.plan,cut.at)
			var invite := {"kind":"work_invitation","owner":_owner,"id":id,"revision":revision,"plan":plan}
			if op=="take_over": invite.previous = job.revision
			if not member and invite not in current.known: return {"status":"unknown"}
			if not member and op!="take_over" and (revision!=job.revision or plan!=job.plan or actor not in job.plan.team): return {"status":"unknown"}
	if plan.has("backup"):
		var permit: Dictionary = plan.backup
		if not permit.get("target") is Dictionary or not permit.get("channel") is String or not permit.get("modes") is Array or not permit.get("until") is int or permit.until<=cut.at or permit.get("time",-1)<0 or permit.get("remaining",-1)<0 or permit.get("risk",-1)<0:
			return {"status":"invalid_authorization"}
	if job.is_empty():
		if op!="agree":
			return {"status":"obsolete"}
		job = {"id":id,"revision":revision,"plan":plan.duplicate(true),"votes":{},"status":"waiting","elapsed":0,"spent":0,"log":[]}
		_work[id] = job
	elif job.revision!=revision:
		if revision<job.revision or op=="agree" or job.status not in ["interrupted","paused","waiting","expired","busy"]:
			return {"status":"obsolete"}
		if job.plan.item!=plan.item or job.plan.method!=plan.method or (plan.team!=job.plan.team and op!="take_over"):
			return {"status":"changed_assignment"}
		if op=="take_over" or job.plan.get("tools")!=plan.get("tools") or (_owner=="E3.vehicle" and job.plan!=plan):
			job.elapsed = 0
		job.merge({"revision":revision,"plan":plan.duplicate(true),"votes":{},"status":"waiting"},true)
	elif job.plan!=plan:
		return {"status":"conflict"}
	elif job.status!="waiting":
		if job.votes.get(actor,{}).get("term")!=term or not _rights.active.call(actor,job.votes[actor],job.plan,cut.at): return {"status":"unknown"}
		return _visible(job)
	job.votes[actor] = {"term":term,"until":mini(plan.until,current.until)}
	if job.votes.size()==plan.team.size():
		job.status = "ready"
	return _visible(job)

static func _visible(job: Dictionary) -> Dictionary:
	return {"status":job.status,"revision":job.revision,"completed":job.log.size(),"elapsed":job.elapsed}

func _token(job: Dictionary) -> String:
	return JSON.stringify([_owner,job.id,job.revision])

func _step_input(job: Dictionary) -> Dictionary:
	if _owner!="E3.vehicle": return job
	var view := {}
	for key in ["id","revision","plan","rule","epoch","index","spent"]:
		view[key] = job[key]
	return view.duplicate(true)

func _valid(job: Dictionary, cut: Dictionary) -> bool:
	var step: Dictionary = job.rule.steps[job.index]
	var operator: String = job.rule.get("operator",job.plan.team.front())
	var skill: String = step.get("skill",job.rule.get("skill",""))
	if skill != "" and skill not in _facts.read(operator,["skills"],cut).get("facts",{}).get("skills",[]):
		return false
	for actor in job.plan.team:
		if not _rights.active.call(actor,job.votes.get(actor,{}),job.plan,cut.at):
			return false
		var resources: Array = job.rule.get("resources",[]).duplicate()
		if actor==operator:
			for item in job.rule.get("mounted",[]): resources.append_array(item.mode.resources)
		if not _reach.call(actor,job.plan.get("station",""),resources,cut):
			return false
	_issuing = job
	var input := _step_input(job)
	if _owner=="E3.vehicle":
		input.anchors = {}
		for actor in job.plan.team: input.anchors[actor] = _facts.position(actor,cut)
	var result = _service.can.call(input,cut)
	_issuing = {}
	if _owner!="E3.vehicle": return result
	if result.status!="ok":
		job.failure = {"step":job.index,"at":cut.at,"reason":result.status}
		return false
	job.erase("failure")
	return true

# Only the synchronous, already reserved step can supply an equipment mandate.
func inputs(id: String,revision: int,index: int,key: String,cut: Dictionary) -> Dictionary:
	if _closed or _owner!="E3.vehicle" or _issuing.is_empty() or cut!=_facts.cursor(): return {}
	var job := _issuing
	if job.id!=id or job.revision!=revision or job.index!=index: return {}
	if key!=("" if _contribution==null else _contribution.key): return {}
	var step: Dictionary = job.rule.steps[index]
	var uses: Array = job.rule.mounted.duplicate(true)
	for role in ["tool","material"]:
		if not step.has(role): continue
		var purpose: String = step[role]
		var item: String = job.plan.get(role+"s",{}).get(purpose,"")
		uses.append({"id":item,"purpose":purpose,"cost":step.get("cost",0) if role=="tool" else step.get("quantity",1),
			"mass":step.get("load",0.0) if role=="tool" else 0.0})
	return {"team":job.plan.team.duplicate(),"uses":uses,"include":_include.bind(key,_mandate)}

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
	_uses.release.call(_token(job))
	job.status = state

func _start(job: Dictionary, cut: Dictionary) -> void:
	if not _valid(job,cut):
		_stop(job,"interrupted")
		return
	var duration: int = job.rule.steps[job.index].duration
	var due: int = cut.at+duration-job.elapsed
	for vote in job.votes.values():
		if due>vote.until:
			_stop(job,"expired")
			return
	var key := JSON.stringify([job.id,job.revision,job.index,job.log.size()])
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

# Batch simultaneous, incompatible requests before requesting D2 occupancy.
func _advance(cut: Dictionary, _round: int) -> String:
	var claims := {}
	var requests := {}
	for job in _work.values():
		if job.status=="working":
			if not _valid(job,cut):
				_stop(job,"interrupted")
			continue
		if job.status not in ["ready","waiting"]:
			continue
		if job.plan.until<=cut.at or job.votes.values().any(func(v):return v.until<=cut.at):
			_stop(job,"expired")
			continue
		if job.status=="waiting":
			continue
		var info: Dictionary = _service.method.call(job.plan,cut)
		if info.is_empty() or info.rule.get("risk",0)>job.plan.risk:
			_stop(job,"interrupted")
			continue
		if job.get("index",info.index)!=info.index or job.get("epoch",info.epoch)!=info.epoch or job.get("rule",info.rule)!=info.rule:
			job.elapsed = 0
		job.merge(info,true)
		job.budget = job.plan.budget
		var keys: Array = _service.reserve.call(job.plan,job.rule)
		requests[job.id] = keys
		for key in keys:
			claims.get_or_add(key,{})[job.id] = true
	for id in requests:
		var job: Dictionary = _work[id]
		if requests[id].any(func(k):return claims[k].size()>1) or not _uses.claim.call(_token(job),requests[id]):
			_stop(job,"busy")
		else:
			_start(job,cut)
	return ""

func next_at() -> int:
	var edge := -1
	for job in _work.values():
		if job.status=="ready":
			return _facts.cursor().at
		if job.status=="waiting":
			var until: int = job.plan.until
			for vote in job.votes.values():
				until = mini(until,vote.until)
			edge = until if edge<0 else mini(edge,until)
	return edge

func collect_due(cut: Dictionary) -> Dictionary:
	if next_at()>=0 and next_at()<=cut.at:
		_advance(cut,0)
	return {}

func prepare(ticket: Dictionary, at: int) -> Dictionary:
	var job: Dictionary = _work[ticket.data.job]
	var cut: Dictionary = _facts.cursor()
	if job.status!="working" or (job.due!=at and not ticket.data.has("paths")) or (not ticket.data.has("paths") and not _valid(job,cut)):
		return {"result":{"status":"interrupted","reason":job.get("failure",{}).get("reason","conditions_changed")}}
	var moving: bool = ticket.data.has("paths")
	var draft = _facts.begin(ticket.id,job.rule.get("operator",job.plan.team.front()),"vehicle_step" if _owner=="E3.vehicle" else "equipment_step",cut,str(at) if moving else "")
	draft.record = {"actor":draft.subject,"team":job.plan.team.duplicate(),"method":job.plan.method,"step":job.index,"from":ticket.start if moving else job.start,"to":at}
	if ticket.data.has("paths"):
		if at<=ticket.start: return {"result":{"status":"blocked"}}
		var motion: Dictionary = Travel.move(_facts,ticket,at,draft,cut)
		if motion.has("error"): return {"result":{"status":motion.error}}
		# The interval started with a valid mandate. At its end an expired
		# condition stops further work, not the movement already completed.
		if not _valid(job,cut):
			draft.record.end = true
			_prepared[ticket.id] = {"stopped":true}
			return {"group":draft}
		if at<job.due:
			_prepared[ticket.id] = {"moving":true}
			return {"group":draft,"continue":true}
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
		contribution = _service.step.call(job,draft,cut)
	_contribution = null
	_issuing = {}
	if contribution.status!="submitted":
		job.failure = {"step":job.index,"at":at,"reason":contribution.status}
		return {"result":contribution}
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
		# The position is real. The removed E5/H3 contributions are not.
		_stop(job,"interrupted")
		job.elapsed = 0
		if not outcome.has("stopped"): job.failure = {"step":job.index,"at":reply.at,"reason":"physical_stop"}
		reply.status = "interrupted"
		return
	if outcome.has("moving"): return
	if _service.has("confirm"): _service.confirm.call(outcome.emission,reply)
	job.log.append(reply.effect)
	job.spent += outcome.cost
	job.elapsed = 0
	job.epoch = outcome.epoch
	job.index += 1
	job.status = "ready"
	_uses.release.call(_token(job))
	if job.index==job.rule.steps.size():
		job.status = "completed"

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
	return {"version":2 if _owner=="E3.vehicle" else 1,"jobs":jobs}

func restore(state: Dictionary) -> bool:
	if state.get("version") not in [1,2] or not state.get("jobs") is Dictionary: return false
	if state.version==2 and _owner!="E3.vehicle": return false
	if state.version==1 and _owner=="E3.vehicle" and not state.jobs.is_empty():
		return false
	_work = state.jobs.duplicate(true)
	for job in _work.values():
		if job.status=="working":
			var actual: Dictionary = _agenda.result(job.ticket.id)
			if actual.status!="pending" or actual.generation!=job.ticket.generation or actual.due!=job.due:
				return false
			job.ticket = actual
			var info: Dictionary = _service.method.call(job.plan,_facts.cursor())
			if info.get("rule")!=job.rule or info.get("index")!=job.index or info.get("epoch")!=job.epoch:
				return false
			if not _uses.claim.call(_token(job),_service.reserve.call(job.plan,job.rule)):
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
