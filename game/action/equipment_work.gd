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
		if job.is_empty() or revision!=job.revision or actor not in job.plan.team or (job.votes.has(actor) and job.votes[actor].term!=term):
			return {"status":"unknown"}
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
	if plan.has("recipient") and plan.recipient not in plan.team:
		return {"status":"missing_recipient"}
	if not plan.get("method") is String or not plan.get("item") is String:
		return {"status":"incomplete"}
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
		return _visible(job)
	job.votes[actor] = {"term":term,"until":mini(plan.until,current.until)}
	if job.votes.size()==plan.team.size():
		job.status = "ready"
	return _visible(job)

static func _visible(job: Dictionary) -> Dictionary:
	return {"status":job.status,"revision":job.revision,"completed":job.log.size(),"elapsed":job.elapsed}

func _token(job: Dictionary) -> String:
	return JSON.stringify([_owner,job.id,job.revision])

func _valid(job: Dictionary, cut: Dictionary) -> bool:
	var step: Dictionary = job.rule.steps[job.index]
	var skill: String = step.get("skill",job.rule.get("skill",""))
	if skill != "" and skill not in _facts.read(job.plan.team.front(),["skills"],cut).get("facts",{}).get("skills",[]):
		return false
	for actor in job.plan.team:
		if not _rights.active.call(actor,job.votes.get(actor,{}),job.plan,cut.at):
			return false
		if not _reach.call(actor,job.plan.get("station",""),job.rule.get("resources",[]),cut):
			return false
	return _service.can.call(job,cut)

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
		if job.get("index",info.index)!=info.index or job.get("epoch",info.epoch)!=info.epoch:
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
	if job.status!="working" or (job.due!=at and not ticket.data.has("paths")) or not _valid(job,cut):
		return {"result":{"status":"interrupted"}}
	var moving: bool = ticket.data.has("paths")
	var draft = _facts.begin(ticket.id,job.plan.team.front(),"vehicle_step" if _owner=="E3.vehicle" else "equipment_step",cut,str(at) if moving else "")
	draft.record = {"team":job.plan.team,"method":job.plan.method,"step":job.index,"from":ticket.start if moving else job.start,"to":at}
	if ticket.data.has("paths"):
		if at<=ticket.start: return {"result":{"status":"blocked"}}
		var motion: Dictionary = Travel.move(_facts,ticket,at,draft,cut)
		if motion.has("error"): return {"result":{"status":motion.error}}
		if at<job.due:
			_prepared[ticket.id] = {"moving":true}
			return {"group":draft,"continue":true}
	var contribution: Dictionary = _service.step.call(job,draft,cut)
	if contribution.status!="submitted":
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

func physical_paths(ticket: Dictionary) -> Dictionary:
	return ticket.data.get("paths",{}).duplicate(true)

func limit(ticket: Dictionary,start: int,through: int,_peers: Array) -> int:
	return _motion.call(ticket.data.paths,start,through,ticket.data.direction,ticket.data.rule)

func capture() -> Dictionary:
	var jobs := _work.duplicate(true)
	for job in jobs.values():
		if job.has("ticket"):
			job.ticket.erase("run")
	return {"version":1,"jobs":jobs}

func restore(state: Dictionary) -> bool:
	if state.get("version")!=1 or not state.get("jobs") is Dictionary:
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
