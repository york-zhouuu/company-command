extends RefCounted
## E3 owns physical progress. A selected walk never discovers a replacement
## path or signs for another actor. Only E2 receipts advance the paid edge.
const Leg = preload("walk_leg.gd")
const Zone = preload("../world/zone.gd")
const Methods = preload("../resources/action_methods.gd")
const Limits = preload("../people/sensory_limits.gd")
var _motion = preload("foot_motion.gd").new()
var _facts
var _clock
var _rights: Dictionary
var _uses: Dictionary
var _cost: Dictionary
var _terms: Callable
var _local: Callable
var _feedback
var _view: Callable
var _zones: Dictionary
var field
var clearance: Callable
var _jobs := {}
var _issue := ""

func install(reader, queue, access: Dictionary) -> void:
	_facts = reader
	_clock = queue.bind("E3.walk",self)
	_rights = access.rights
	_uses = access.uses
	_cost = access.cost
	_terms = access.terms
	_zones = access.zones
	_feedback = access.feedback
	_view = access.view
	_local = access.local
	_motion.constraints = access.constraints
	queue.before_observation(self)

func bind_motion(passage) -> void:
	_motion.passage = passage

func approach(id: String, scope: Dictionary, path: Dictionary) -> bool:
	if _jobs.has(id) or path.get("usable",0)<=0: return false
	var actor: String = scope.intent.actor
	_jobs[id] = {"id":id,"actor":actor,"term":scope.signatures[actor][0],"revision":scope.signatures[actor][1],"index":0,
		"plan":scope.intent.duplicate(true),"path":path.duplicate(true),"status":"ready","edge":0,"elapsed":0,"attempt":0,"approach":true,"root_revision":scope.root_revision}
	return true

func drop_approach(id: String) -> void:
	if _jobs.get(id,{}).get("approach",false): _end(_jobs[id])

func input_for(proof: Dictionary, role: String) -> Callable:
	var grant: Dictionary = _rights.grant.call(proof,role)
	if grant.is_empty(): return Callable()
	return _input.bind(proof.duplicate(true),role,grant.actor,grant.term)

func _input(op: String,id: String,revision: int,request: Dictionary,proof: Dictionary,role: String,actor: String,term: int) -> Dictionary:
	if _facts==null or not _facts.accepting_input(): return {"status":"unavailable"}
	var grant: Dictionary = _rights.grant.call(proof,role)
	if grant.get("actor")!=actor or grant.term!=term: return {"status":"expired"}
	if id.is_empty() or revision<1 or not preload("../world/contract.gd").plain(request): return {"status":"invalid_request"}
	var ref := "E3.walk/"+JSON.stringify([actor,id])
	if op=="progress":
		var trace: Dictionary = _rights.trace.call(ref,actor,term)
		if trace.is_empty() or revision not in trace.filter.versions: return {"status":"unknown"}
		return {"status":"recorded","observations":_view.call(actor,term,trace.filter,trace.after)}
	var prior: String = _rights.prior.call(ref,revision,op,request,grant)
	if prior!="": return {"status":prior}
	var active: Dictionary = _jobs.get(ref,{})
	if op=="cancel":
		if not active.is_empty() and active.term!=term: return {"status":"expired"}
		var status: String = _rights.submit.call("walk",ref,revision,{},{},proof,role,op)
		if status=="withdrawn" and not active.is_empty(): _end(active)
		return {"status":status}
	if op!="agree" or not request.get("plan") is Dictionary or not request.get("choice") is Dictionary:
		return {"status":"invalid_request"}
	if not active.is_empty(): return {"status":"active"}
	var plan: Dictionary = request.plan
	if plan.get("team")!=[actor] or plan.get("actor")!=actor or not plan.get("route") is Dictionary: return {"status":"invalid_walk"}
	if not plan.get("formation") is String or plan.formation=="" or plan.get("revision")!=revision: return {"status":"invalid_walk"}
	var path: Dictionary = _rights.chosen_route.call(proof,role,plan.route)
	if path.is_empty(): return {"status":"unknown_route"}
	var response: String = _rights.submit.call("walk",ref,revision,plan,request.choice,proof,role,op)
	if response=="recorded":
		_jobs[ref] = {"id":ref,"actor":actor,"term":term,"role":role,"revision":revision,"index":0,
			"plan":plan.duplicate(true),"path":path,"status":"ready","edge":0,"elapsed":0,"attempt":0}
	return {"status":response}

func _keys(job: Dictionary) -> Array:
	var rule: Dictionary = _terms.call("walk","",job.plan.method)
	var step: Dictionary = rule.steps.front()
	var keys := [[job.actor,"move"]]
	for resource in rule.resources + step.resources:
		if [job.actor,resource] not in keys: keys.append([job.actor,resource])
	return Methods.demands(keys,rule,step)

func _capable(job: Dictionary, cut: Dictionary) -> bool:
	var rule: Dictionary = _terms.call("walk","",job.plan.method)
	if rule.is_empty(): return false
	var resources: Array = rule.resources + rule.steps.front().resources + ["move",job.plan.method]
	var body: Dictionary = _facts.read(job.actor,["body_limits","stress_limits"],cut)
	return body.get("status")=="present" and preload("../traversal/rules.gd").can_use(body.facts,resources)

func _location(job: Dictionary, cut: Dictionary) -> Dictionary:
	var row: Dictionary = _facts.read(job.actor,["placement","body_limits","stress_limits","carriers"],cut).get("facts",{})
	if not row.has("placement") or not row.get("carriers",[]).is_empty() or not Limits.resolve(row).awake: return {}
	return row.placement if not row.placement.has("host") else {}

func _zone(job: Dictionary):
	return _zones.get(job.plan.get("exit_zone"))

func _scope(job: Dictionary, cut: Dictionary) -> Dictionary:
	var scope: Dictionary = _rights.segment.call(job.id,job.actor,"approach",0,cut.at) if job.get("approach",false) else _rights.step.call(job.id,job.plan,0,cut.at)
	if scope.get("signatures",{}).get(job.actor)!=[job.term,job.revision]: return {}
	return scope

func _release(job: Dictionary) -> void:
	if not job.has("expense"): return
	var used: int = job.elapsed-job.offset
	if not _cost.settle.call(job.expense,{job.actor:{"us":used}},job.get("effect",[]),{"revision":job.get("root_revision",job.revision),"operator":job.actor,"method":job.plan.method}): _issue = "E3/walk_cost"
	_uses.release.call(job.id,job.lease)
	for field in ["lease","expense","ticket","offset","began","due","effect"]: job.erase(field)

func _end(job: Dictionary) -> void:
	if job.has("ticket"):
		_clock.cancel(job.ticket)
		_motion.discard(job.ticket.id)
	_release(job)
	_uses.cancel_claim.call(job.id)
	_jobs.erase(job.id)
	if job.get("approach",false): field.approached(job.id,job.get("approach_complete",false))
	else: _rights.stop.call(job.id)

func _listen(job: Dictionary) -> void:
	var resume := func():
		if job.status=="occupied": job.status = "ready"
	_uses.listen.call(job.id,_keys(job),resume)

func _area(job: Dictionary) -> AABB:
	var place := Leg.pose(job.leg,job.elapsed)
	return AABB(place.point,Vector3.ZERO).grow(job.leg.radius)

func retry_opening(id: String, cut: Dictionary) -> void:
	var job: Dictionary = _jobs.get(id,{})
	if job.get("status")!="waiting" or job.get("approach",false) or job.get("opening_attempted",false): return
	var scope := _scope(job,cut)
	if scope.is_empty() or cut.at>=_latest(job,scope) or not _capable(job,cut): return
	if _location(job,cut)!=Leg.pose(job.leg,job.elapsed) or _changed(job,cut): return
	job.opening_attempted = field.opening(id,job.actor,_area(job))

func _changed(job: Dictionary, cut: Dictionary) -> bool:
	var prior := {"run":cut.run,"at":job.wait.at,"seq":job.wait.seq}
	if job.wait.geometry!=_local.call(_area(job),prior.seq,job.wait.geometry): return true
	if cut.seq<=prior.seq: return false
	var delta: Dictionary = _facts.changes(job.actor,["placement","present","members","pose","body_limits","stress_limits"],prior,cut,1)
	return not delta.get("changes",[]).is_empty()

func _latest(job: Dictionary, scope: Dictionary) -> int:
	return mini(scope.start_before,scope.until-(job.leg.through-job.elapsed)+1)

func _halt(job: Dictionary) -> void:
	if job.has("last") and not job.get("reached",false):
		var cut: Dictionary = _facts.cursor()
		var trace := {"action":job.id,"step":0,"attempt":job.attempt,"version":job.get("root_revision",job.revision),"outcome":"stopped"}
		var source := {"id":job.id,"generation":job.revision,"trace":{job.actor:trace}}
		_feedback.record(job.actor,source,"stopped",cut.at,cut,job.last)
	_end(job)

func collect(cut: Dictionary) -> String:
	for job in _jobs.values():
		var place := _location(job,cut)
		if place.is_empty() or (job.has("leg") and place!=Leg.pose(job.leg,job.elapsed)):
			_halt(job)
			continue
		if job.get("reached",false) and not Zone.contains(_zone(job),place.point):
			_end(job)
			continue
		if _rights.pause.call(job.id,[job.actor]):
			if job.has("ticket"):
				_clock.cancel(job.ticket)
				_motion.discard(job.ticket.id)
				_release(job)
			_uses.cancel_claim.call(job.id)
			job.erase("wait")
			job.status = "paused"
			continue
		var scope := _scope(job,cut)
		if scope.is_empty() or (job.plan.has("exit_zone") and _zone(job)==null):
			_end(job)
			continue
		if job.has("leg") and not _capable(job,cut):
			_halt(job)
			continue
		if job.status=="working":
			if not _cost.current.call(job.expense) or scope.until<job.due: _end(job)
			continue
		if job.status=="paused": job.status = "ready"
		if job.get("reached",false):
			job.status = "arrived"
			continue
		if job.status in ["occupied","waiting"]:
			job.latest = _latest(job,scope)
			if cut.at>=job.latest:
				_end(job)
				continue
		if job.status=="occupied": continue
		if job.status=="waiting":
			if not job.get("approach",false) and field.active(job.id): continue
			if not job.erase("recheck") and not _changed(job,cut) and job.wait.get("retry",job.latest)>cut.at: continue
			job.erase("wait")
			job.status = "ready"
		if job.status!="ready": continue
		if not job.has("leg"):
			var leg := Leg.next(job.path,job.edge,place,_zone(job),_motion.passage)
			if leg.has("arrived"):
				job.reached = true
				job.status = "arrived"
				continue
			if not leg.has("line") or not _capable(job,cut):
				_halt(job)
				continue
			job.leg = leg
			job.origin = {"seq":cut.seq,"at":cut.at}
		var duration: int = job.leg.through-job.elapsed
		job.latest = _latest(job,scope)
		if cut.at>=job.latest or place!=Leg.pose(job.leg,job.elapsed):
			_end(job)
			continue
		job.attempt += 1
		var key := "walk/"+JSON.stringify([job.id,job.term,job.revision,job.attempt])
		var quote: Dictionary = _cost.segment.call(job.id,job.actor,"approach",0,key,{job.actor:{"us":duration}}) if job.get("approach",false) else _cost.quote.call(job.id,job.plan,0,key,{job.actor:{"us":duration}})
		if quote.is_empty():
			_end(job)
			continue
		job.status = "claiming"
		var eligible := func(): return job.status=="claiming" and not _scope(job,_facts.cursor()).is_empty()
		var track := [Leg.sample(job.leg,cut.at,job.elapsed,cut.at),Leg.sample(job.leg,cut.at,job.elapsed,cut.at+duration)]
		var window := {"actor":job.actor,"from":cut.at,"to":cut.at+duration,"paths":{job.actor:track},"roots":[job.actor]}
		if job.get("approach",false):
			_uses.approach.call(job.id,job.actor,job.revision,window,_keys(job),eligible,_receive.bind(job,quote),quote)
		else: _uses.apply_for.call(job.id,_keys(job),eligible,_receive.bind(job,quote),quote,{"window":window})
	return _issue

func _receive(granted: bool, generation: int, job: Dictionary, quote: Dictionary) -> String:
	if job.status!="claiming" or not _jobs.has(job.id): return "returned"
	if not granted:
		job.status = "occupied"
		_listen(job)
		return "returned"
	if not _cost.hold.call(quote):
		_end(job)
		return "returned"
	var now: int = _facts.cursor().at
	var due: int = now+(job.leg.through-job.elapsed)
	var ticket: Dictionary = _clock.plan("E3.walk/"+quote.attempt,0,due,{"job":job.id},true)
	if ticket.status!="scheduled":
		_cost.settle.call(quote.attempt,{})
		_end(job)
		return "returned"
	job.merge({"began":now,"offset":job.elapsed,"status":"working","lease":generation,
		"due":due,"ticket":ticket,"expense":quote.attempt},true)
	return "accepted"

func next_at() -> int:
	var due := -1
	for job in _jobs.values():
		if job.status not in ["waiting","occupied"]: continue
		var edge: int = mini(job.latest,job.get("wait",{}).get("retry",job.latest))
		due = edge if due<0 else mini(due,edge)
	return due

func collect_due(cut: Dictionary) -> Dictionary:
	for job in _jobs.values():
		if job.status in ["waiting","occupied"] and job.latest<=cut.at: _end(job)
		elif job.status=="waiting" and job.wait.get("retry",job.latest)<=cut.at:
			job.wait.erase("retry")
			job.recheck = true
	return {"error":_issue} if _issue!="" else {}

func _segment(ticket: Dictionary, through: int) -> Array:
	var job: Dictionary = _jobs[ticket.data.job]
	return [Leg.sample(job.leg,job.began,job.offset,ticket.start),Leg.sample(job.leg,job.began,job.offset,through)]

func scheduled_paths(ticket: Dictionary, through: int) -> Dictionary:
	return {_jobs[ticket.data.job].actor:_segment(ticket,through)}

func physical_paths(ticket: Dictionary) -> Dictionary:
	var job: Dictionary = _jobs[ticket.data.job]
	var report: Dictionary = _motion.report(ticket.id)
	return {job.actor:report.get("samples",[])}

func limit(ticket: Dictionary,start: int,through: int,_peers: Array) -> int:
	var job: Dictionary = _jobs[ticket.data.job]
	var span := Leg.horizon(job.leg,job.elapsed)
	if through-start>span: return start+span
	var part := ticket.duplicate()
	part.data = {"id":job.id,"team":[job.actor],"paths":{job.actor:_segment(ticket,through)},
		"plan":{"formation":job.plan.formation,"direction":job.leg.direction}}
	return _motion.limit(part,start,through,{"movement":job.plan.method},_facts.cursor())

func _final_edge(job: Dictionary) -> bool:
	if job.leg.arrival: return true
	for index in range(job.leg.index+2,job.path.usable+1):
		if job.path.nodes[index].point!=job.leg.line.back().point: return false
	return true

func prepare(ticket: Dictionary, at: int) -> Dictionary:
	var job: Dictionary = _jobs[ticket.data.job]
	var report: Dictionary = _motion.report(ticket.id)
	if at<=ticket.start or report.get("at")!=at: return {"result":{"status":report.get("status","interrupted")}}
	var cut: Dictionary = _facts.cursor()
	cut.at = ticket.start
	var draft = _facts.begin(ticket.id,job.actor,"motion",cut,str(at))
	draft.record = {"work":job.id,"expense":job.expense,"step":0,"outward":"motion","from":ticket.start,
		"to":at,"end":at==job.due and _final_edge(job),"active":[job.actor],
		"walk_edge":job.leg.index,"elapsed":job.elapsed,"edge_done":at==job.due}
	if job.has("effect"): draft.derive(job.effect)
	if not _motion.contribute(ticket,at,_facts,draft): return {"result":{"status":"displaced"}}
	return {"group":draft,"continue":at<ticket.due}

func settled(ticket: Dictionary, reply: Dictionary) -> void:
	var job: Dictionary = _jobs[ticket.data.job]
	if reply.status!="applied":
		_motion.discard(ticket.id)
		if reply.status in _motion.WAIT or reply.status=="blocked":
			_release(job)
			var cut: Dictionary = _facts.cursor()
			var scope := _scope(job,cut)
			if scope.is_empty() or _latest(job,scope)<=cut.at:
				_end(job)
				return
			if reply.status=="obsolete_geometry" and cut.at>ticket.start:
				job.status = "ready"
				return
			job.latest = _latest(job,scope)
			job.status = "waiting"
			job.wait = {"at":cut.at,"seq":cut.seq,"geometry":_local.call(_area(job))}
			var end: int = cut.at+Leg.horizon(job.leg,job.elapsed)
			var path := [Leg.sample(job.leg,cut.at,job.elapsed,cut.at),Leg.sample(job.leg,cut.at,job.elapsed,end)]
			var motion := {"actor":job.actor,"from":cut.at,"to":end,"samples":path,"authorization":job.id,"resource":"",
				"method":job.plan.method,"formation":job.plan.formation,"direction":job.leg.direction,"id":job.id,"version":1,"generation":job.attempt,"until":scope.until}
			var probe: Dictionary = clearance.call(cut,{"actor":job.actor,"roots":[job.actor],"from":cut.at,"to":end,"paths":{job.actor:path},"passage":motion})
			if probe.get("next",-1)>cut.at: job.wait.retry = probe.next
			retry_opening(job.id,cut)
		else: _halt(job)
		return
	var report: Dictionary = _motion.report(ticket.id)
	_motion.discard(ticket.id,str(reply.seq))
	var stopped: bool = reply.get("physical",{}).has("stopped")
	var done: bool = reply.at==job.due and not stopped
	var finished := done and _final_edge(job)
	job.effect = reply.effect
	job.last = {"root":reply.root,"effect":reply.effect}
	job.elapsed += reply.at-ticket.start
	var distance: float = report.samples.front().point.distance_to(report.samples.back().point)
	ticket.trace = {job.actor:{"action":job.id,"step":0,"attempt":job.attempt,"version":job.get("root_revision",job.revision),
		"outcome":"movement_ended" if finished else "motion"}}
	_feedback.record(job.actor,ticket,"motion",ticket.start,reply,reply,{"distance":distance,"finished":finished})
	if stopped:
		reply.status = "interrupted"
		_halt(job)
		return
	if not done: return
	_release(job)
	var arrived: bool = job.leg.arrival
	job.edge = job.leg.index+1
	job.elapsed = 0
	job.erase("leg")
	job.erase("origin")
	job.erase("latest")
	if arrived: job.reached = true
	job.status = "arrived" if arrived else "ready"
	if not arrived and finished:
		if job.get("approach",false): job.approach_complete = true
		_end(job)

func action_stage(id: String,actor: String) -> Dictionary:
	var row: Dictionary = _jobs.get(id,{})
	return {"step":0,"support":false} if row.get("actor")==actor else {}

func handoffs(cut: Dictionary) -> Array:
	var result := []
	for job in _jobs.values():
		if job.status!="arrived" or not _capable(job,cut) or _scope(job,cut).is_empty(): continue
		var place := _location(job,cut)
		if not place.is_empty() and Zone.contains(_zone(job),place.point):
			result.append({"work":job.id,"actor":job.actor,"zone":job.plan.exit_zone,"revision":job.revision,"term":job.term})
	return result

func participation(cut: Dictionary, rows: Dictionary) -> void:
	for job in _jobs.values():
		if not job.has("expense") or not job.has("effect") or job.elapsed==job.offset: continue
		var through: int = mini(cut.at,job.began+job.elapsed-job.offset)
		rows[job.expense] = {"action":job.id,"step":0,"revision":job.get("root_revision",job.revision),"start":job.began,"at":through,
			"people":{job.actor:{"us":through-job.began,"charge":0}},"effect":job.effect,
			"method":job.plan.method,"operator":job.actor,"duty":job.plan.get("duty","")}

func capture() -> Dictionary:
	var records := _jobs.duplicate(true)
	for job in records.values():
		if job.has("ticket"): job.ticket.erase("run")
	return {"version":1,"jobs":records,"serial":_motion.capture()}

func restore(state: Dictionary) -> bool:
	if state.get("version")!=1 or not state.get("jobs") is Dictionary or not state.get("serial") is int: return false
	_jobs = state.jobs.duplicate(true)
	_motion.restore(state.serial)
	var pending: Dictionary = _clock.pending_work()
	for id in _jobs:
		var job: Dictionary = _jobs[id]
		if job.id!=id or job.actor!=job.plan.actor or job.index!=0 or (not job.get("approach",false) and job.revision!=job.plan.revision): return false
		if job.status not in ["waiting","occupied","ready","working","paused","arrived"]: return false
		if job.status=="occupied": _listen(job)
		if job.has("wait")!=(job.status=="waiting"): return false
		if job.status=="waiting" and (not job.wait is Dictionary or not job.wait.has_all(["at","seq","geometry"])): return false
		if job.status!="working":
			if job.has("ticket") or job.has("expense") or job.has("lease") or job.has("effect"): return false
			continue
		var ticket: Dictionary = pending.get(job.ticket.id,{})
		if ticket.get("generation")!=job.ticket.generation or ticket.data.job!=id or not ticket.continuous: return false
		if job.expense!="walk/"+JSON.stringify([id,job.term,job.revision,job.attempt]): return false
		if ticket.due!=job.due or job.ticket.id!="E3.walk/"+job.expense: return false
		job.ticket = _clock.result(ticket.id)
		var launch: Dictionary = ticket.duplicate()
		launch.start = job.began
		var window := {"actor":job.actor,"from":job.began,"to":ticket.due,"paths":scheduled_paths(launch,ticket.due),"roots":[job.actor]}
		if not _uses.recover_window.call(id,_keys(job),job.lease,{"window":window,"origin":_facts.at_time(job.began)}): return false
		pending.erase(ticket.id)
	return pending.is_empty()

func reservation_valid(ticket: Dictionary) -> bool:
	var job: Dictionary = _jobs.get(ticket.data.job,{})
	if job.get("status")!="working" or job.ticket.id!=ticket.id or job.ticket.generation!=ticket.generation: return false
	if job.offset<0 or job.began>ticket.start or job.elapsed!=job.offset+(ticket.start-job.began): return false
	if ticket.due!=job.due or ticket.due!=job.began+(job.leg.through-job.offset): return false
	return ticket.start==_facts.cursor().at and ticket.due>ticket.start

# D1 asks from each live signature, including those without an active ticket.
func proves(job: Dictionary, request: Dictionary) -> bool:
	if job.get("actor")!=request.actor or job.term!=request.term or job.revision!=request.revision: return false
	if (job.status=="paused")!=request.paused: return false
	var paid: Dictionary = request.paid
	if job.get("last")!=paid.get("last"): return false
	if job.status=="working":
		var used: int = job.elapsed-job.offset
		if used<0 or job.has("effect")!=(used>0): return false
		if used>0 and (paid.get("from")!=job.began or paid.offset!=job.offset or job.effect!=paid.last.effect): return false
	if paid.is_empty(): return job.edge==0 and job.elapsed==0
	if paid.done: return job.edge==paid.edge+1 and job.elapsed==0
	return job.has("leg") and job.leg.index==paid.edge and job.elapsed==paid.offset+(paid.to-paid.from)

func evidence(cut: Dictionary, signed: Callable) -> bool:
	for job in _jobs.values():
		var request := {"id":job.id,"actor":job.actor,"term":job.term,"revision":job.revision,
			"route":job.plan.route,"plan":job.plan,"path":job.path,"index":0,"state":job.status,"approach":job.get("approach",false)}
		if job.status=="working":
			request.merge({"began":job.began,"due":job.due,"expense":job.expense})
		if not signed.call(cut,request): return false
		var place := _location(job,cut)
		if place.is_empty() or job.edge<0 or job.edge>job.path.usable: return false
		var zone = _zone(job)
		if job.plan.has("exit_zone") and not zone is AABB: return false
		if job.status=="arrived" and not job.get("reached",false): return false
		if job.get("reached",false):
			if job.status not in ["paused","arrived"] or job.has("leg"): return false
			if not zone is AABB or not Zone.contains(zone,place.point): return false
		if not job.has("leg"):
			if job.status not in ["arrived","ready","paused"] or job.elapsed!=0: return false
			continue
		var origin := {"run":cut.run,"seq":job.origin.seq,"at":job.origin.at}
		var start := _location(job,origin)
		if start.is_empty() or job.leg!=Leg.next(job.path,job.edge,start,zone,_motion.passage): return false
		if job.elapsed<0 or job.elapsed>=job.leg.through or job.elapsed>cut.at-origin.at: return false
		if place!=Leg.pose(job.leg,job.elapsed): return false
		if job.status!="paused" and not _capable(job,cut): return false
		if job.status=="waiting":
			if job.wait.at<origin.at or job.wait.at>cut.at or job.wait.seq<origin.seq or job.wait.seq>cut.seq: return false
			if not job.wait.geometry is String or (not field.active(job.id) and _changed(job,cut)): return false
		if job.status in ["occupied","waiting"]:
			var scope := _scope(job,cut)
			if scope.is_empty() or job.latest!=_latest(job,scope): return false
			if job.latest<=cut.at: return false
	return true

func close() -> void:
	field = null
	_jobs.clear()
	_facts = null
	_rights.clear()
	_uses.clear()
	_cost.clear()
	_motion.passage = null
