extends RefCounted
## E3. Independent votes bind an immutable plan. A patient's presence
## never authorizes an active step. E3 records work, H4 determines effects.
const Data = preload("../world/contract.gd")
const Motion = preload("rescue_motion.gd")
var _motion = Motion.new()
var _facts
var _clock
var _catalog
var _care: Callable
var _supply: Callable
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

func _input(op: String, id: String, revision: int, plan: Dictionary, proof: Dictionary, role: String, actor: String, term: int) -> Dictionary:
	if _closed or not _facts.accepting_input():
		return {"status":"unavailable"}
	var grant: Dictionary = _authority.grant.call(proof,role)
	if grant.get("actor")!=actor or grant.get("term")!=term or id.is_empty() or revision<1 or not Data.plain(plan):
		return {"status":"forbidden"}
	var action: Dictionary = _actions.get(id,{})
	if op in ["agree","resume","handover"]:
		if not action.is_empty() and _releases.has(_token(action)):
			return {"status":"releasing"}
		var team: Array = plan.get("team",[])
		var rule: Dictionary = _catalog.methods.get(plan.get("method"),{})
		if rule.is_empty() or plan.get("version")!=_catalog.version or not plan.get("zone") is String or not plan.get("until") is int or plan.until<=_facts.cursor().at:
			return {"status":"invalid_plan"}
		if actor not in team or team.size()<rule.people or not plan.get("patient") is String:
			return {"status":"not_participant"}
		for member in team+[plan.patient]:
			if not member is String or team.count(member)>1 or (member!=actor and member not in grant.known):
				return {"status":"unconfirmed_participant"}
		if plan.has("examiner") and plan.examiner not in team:
			return {"status":"unconfirmed_examiner"}
		if plan.has("receiver") and plan.receiver not in team:
			return {"status":"unconfirmed_receiver"}
		for item in plan.get("tools",{}).values():
			if item not in grant.known:
				return {"status":"unknown_equipment"}
		for field in ["obstacle","slot"]:
			if plan.has(field) and plan[field] not in grant.known:
				return {"status":"unknown_object"}
		if action.get("status")=="supported":
			# A blocked transfer is still a real load. Personnel replacement
			# is a separate joint action. Do not rewrite carriers from a list.
			if op!="resume" or revision<=action.revision or team!=action.team: return _progress(action)
			var expected: Dictionary = action.plan.duplicate(true)
			expected.until = plan.until
			if _step(action).op=="move":
				if not plan.has("motion"): return {"status":"missing_motion"}
				expected.motion = plan.motion
			if expected!=plan: return {"status":"changed_work"}
			var offer: Dictionary = action.get("continuation",{})
			if offer.is_empty() or revision>offer.revision:
				offer = {"revision":revision,"plan":plan.duplicate(true),"votes":{}}
				action.continuation = offer
			elif offer.revision!=revision or offer.plan!=plan:
				return {"status":"conflict"}
			offer.votes[actor] = {"term":term,"until":mini(grant.until,plan.until)}
			if offer.votes.size()==team.size():
				var candidate := action.duplicate(true)
				candidate.plan = offer.plan.duplicate(true)
				candidate.votes = offer.votes.duplicate(true)
				candidate.revision = revision
				candidate.claim = _token(action)
				if not _eligible(candidate,_facts.cursor()): return {"status":"interrupted"}
				candidate.erase("continuation")
				_actions[id] = candidate
				candidate.status = "working"
				_schedule(candidate,"perform",_facts.cursor().at+_step(candidate).duration)
				return _progress(candidate)
			return _progress(action)
		if action.is_empty():
			if op!="agree":
				return {"status":"obsolete"}
			action = {"id":id,"index":0,"log":[],"spent":{},"elapsed":0}
			_actions[id] = action
		elif revision!=action.revision:
			if revision<action.revision or action.status not in ["paused","interrupted","waiting"] or op=="agree":
				return {"status":"obsolete"}
			if action.method!=plan.method or action.patient!=plan.patient or action.zone!=plan.zone:
				return {"status":"changed_work"}
			if action.team!=team and (op!="handover" or not rule.get("transferable",false)):
				return {"status":"new_team_required"}
			if action.team!=team and not rule.get("shared_progress",false):
				action.elapsed = 0
		elif plan!=action.plan:
			return {"status":"conflict"}
		elif action.status!="waiting":
			return _progress(action)
		if action.get("revision")!=revision:
			action.merge({"revision":revision,"plan":plan.duplicate(true),"team":team.duplicate(),"zone":plan.zone,
				"method":plan.method,"patient":plan.patient,"votes":{},"status":"waiting"},true)
		action.votes[actor] = {"term":term,"until":mini(grant.until,plan.until)}
		if action.votes.size()==action.team.size():
			_start(action)
		return _progress(action)
	if action.is_empty() or actor not in action.team or revision!=action.revision:
		return {"status":"unknown"}
	if op=="cancel" and action.status=="supported":
		_stop(action,"cancelled")
	if op in ["pause","cancel"] and action.status in ["waiting","working","holding","paused","interrupted"]:
		_stop(action,"paused" if op=="pause" else "cancelled")
	return _progress(action)

func _progress(action: Dictionary) -> Dictionary:
	var elapsed: int = action.elapsed
	if action.status=="working" and action.phase=="perform":
		elapsed += _facts.cursor().at-action.began
	return {"status":action.status,"revision":action.revision,"step":action.index,"elapsed":elapsed,"completed":action.log.size()}

func _step(action: Dictionary) -> Dictionary:
	return _catalog.methods[action.method].steps[action.index]

func _token(action: Dictionary) -> String:
	return action.get("claim",JSON.stringify(["rescue",action.id,action.revision]))

func _claim(action: Dictionary) -> bool:
	var rule: Dictionary = _catalog.methods[action.method]
	var keys := [[action.patient,"aid",action.zone]]
	for actor in action.team:
		for item in rule.resources:
			keys.append([actor,item])
	for tool in action.plan.get("tools",{}).values():
		keys.append(["device",tool])
	if rule.has("movement") or rule.get("transfer",false):
		for id in action.team+[action.patient]:
			keys.append([id,"move"])
		keys.append([action.patient,"support"])
	for field in ["slot","position"]:
		if action.plan.has(field):
			keys.append(["place",action.plan[field]])
	return _uses.claim.call(_token(action),keys)

func _start(action: Dictionary) -> void:
	if action.votes.values().any(func(v): return v.until<=_facts.cursor().at):
		_stop(action,"interrupted")
		return
	if not _claim(action):
		action.status = "waiting"
		return
	action.status = "working"
	_schedule(action,"open",_facts.cursor().at)

func _schedule(action: Dictionary, phase: String, due: int) -> void:
	var id := JSON.stringify([action.id,action.revision,action.index,phase])
	action.phase = phase
	action.began = _facts.cursor().at
	var step := _step(action)
	var moving: bool = phase=="perform" and step.op in ["move","load","unload"]
	var task := {"id":action.id,"team":action.team,"patient":action.patient,"plan":action.plan}
	if moving and step.op in ["load","unload"]:
		if not Motion.handling(task,step,_facts,_facts.cursor(),due):
			_stop(action,"interrupted")
			return
	elif moving and not Motion.establish(action.plan,task,_catalog.methods[action.method],action.began,due):
		_stop(action,"interrupted")
		return
	var ticket: Dictionary = _clock.plan(id,0,due,task,moving)
	if ticket.status!="scheduled":
		_stop(action,"interrupted")
		return
	action.ticket = id

func _stop(action: Dictionary, reason: String) -> void:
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
	if action.get("carrying",false) and reason in ["paused","interrupted"] and action.votes.values().all(func(v): return v.until>_facts.cursor().at) and _eligible(action,_facts.cursor()):
		action.status = "supported"
		return
	action.erase("continuation")
	if action.get("carrying",false) or action.status=="holding":
		_releases[_token(action)] = action.duplicate(true)
		action.carrying = false
	_uses.release.call(_token(action))
	action.status = reason
	action.votes.clear()

func _eligible(action: Dictionary, point: Dictionary) -> bool:
	var rule: Dictionary = _catalog.methods[action.method]
	var patient: Dictionary = _facts.position(action.patient,point)
	if patient.status!="ok":
		return false
	var subject: Dictionary = _facts.read(action.patient,["pose","identity"],point).get("facts",{})
	if not subject.has("identity"):
		return false
	var step := _step(action)
	for actor in action.team:
		if not _authority.active.call(actor,action.votes.get(actor,{}),action.plan,point.at):
			return false
		var row: Dictionary = _facts.read(actor,["skills","body_limits","stress_limits"],point).get("facts",{})
		if rule.has("skill") and rule.skill not in row.get("skills",[]):
			return false
		for name in ["body_limits","stress_limits"]:
			for item in row.get(name,{}).values():
				for block in item.get("blocks",[]):
					if block in rule.resources or block in ["rescue",action.method]:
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
		if _supply.call(_token(action),action.team,tool,step,false,mass,point)==null:
			return false
	return true

func requires_movement(job: Dictionary) -> bool:
	var action: Dictionary = _actions.get(job.data.id,{})
	return action.get("phase")=="perform" and _step(action).op in ["move","load","unload"]

func reservation_valid(job: Dictionary) -> bool:
	var action: Dictionary = _actions.get(job.data.id,{})
	if action.get("ticket")!=job.id or action.phase!="perform" or action.began>job.start: return false
	var task := {"id":action.id,"team":action.team,"patient":action.patient,"plan":action.plan}
	if _step(action).op in ["load","unload"]:
		if not action.get("carrying",false) or job.data.plan!=action.plan or job.data.patient!=action.patient or job.data.team!=action.team: return false
		var step := _step(action)
		if job.data.get("transfer")!={"formation":step.formation,"direction":step.direction,"resource":""}: return false
		if job.due!=action.began+step.duration: return false
		var desired := Motion.target(action.plan,_facts,_facts.cursor())
		if desired.is_empty(): return false
		var paths: Dictionary = job.data.paths
		if paths.size()!=action.team.size()+1: return false
		for id in action.team+[action.patient]:
			var path: Array = paths.get(id,[])
			if not preload("../world/trajectory.gd").valid(path) or path.front().at!=action.began or path.back().at!=job.due: return false
			var actual: Dictionary = _facts.read(id,["placement"]).get("facts",{})
			var here: Dictionary = preload("../world/trajectory.gd").interpolate(path,_facts.cursor().at)
			if actual.get("placement")!=preload("../world/trajectory.gd").placement(here): return false
			if path.size()!=2: return false
			if id==action.patient:
				if preload("../world/trajectory.gd").placement(path.back())!=desired: return false
			elif preload("../world/trajectory.gd").placement(path.front())!=actual.placement: return false
		return true
	return Motion.establish(action.plan,task,_catalog.methods[action.method],action.began,job.due) and task==job.data

func physical_paths(job: Dictionary) -> Dictionary:
	return Motion.paths(job.data)

func limit(job: Dictionary, start: int, through: int, peers: Array) -> int:
	var action: Dictionary = _actions[job.data.id]
	if not _eligible(action,_facts.cursor()):
		return start
	return _motion.limit(job,start,through,peers,_catalog.methods[action.method],_facts.cursor())

func _lift(action: Dictionary, step: Dictionary, draft, point: Dictionary) -> bool:
	var plan: Dictionary = action.plan
	if not plan.get("slot") is String or action.patient in action.team: return false
	var row: Dictionary = draft.read(action.patient,["placement","carriers"])
	if not row.has("placement") or not row.get("carriers",[]).is_empty(): return false
	if Motion.target(plan,_facts,point).is_empty(): return false
	var transfer = _facts.begin(draft.key,action.patient,"lift",point)
	if step.op=="unload":
		if plan.target.has("host") or row.placement.get("host")!=plan.slot or row.placement.get("relation")!="occupant": return false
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
	elif row.placement.has("host") or plan.target.get("host")!=plan.slot: return false
	transfer.set_fact(action.patient,"carriers",action.team)
	draft.include(transfer)
	return true

func _transfer(action: Dictionary, step: Dictionary, draft, point: Dictionary) -> bool:
	var plan: Dictionary = action.plan
	if not action.get("carrying",false): return false
	if step.op=="load":
		var permit = _uses.redeem.call(draft.key,action.patient,plan.slot,plan.get("token",""),point)
		if permit==null: return false
		draft.require("D2")
		draft.include(permit)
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
	if not _eligible(action,point):
		return {"result":{"status":"interrupted"}}
	var performing: bool = action.phase=="perform"
	var final: bool = performing and at==job.due
	var handling: bool = step.op in ["load","unload"]
	var moving: bool = performing and (step.op=="move" or handling)
	if moving:
		point.at = job.start
	var draft = _facts.begin(job.id,action.team.front(),"rescue_step",point,str(at))
	draft.record = {"outward":"rescue","carried":handling or (step.op=="move" and rule.get("carry",false)),"end":final,"method":action.method,"index":action.index,"from":job.start,"to":at,
		"participants":action.team,"recipient":action.patient,"phase":action.phase}
	if not _supply_step(action,draft,step,point,final):
		return {"result":{"status":"supply_changed"}}
	if handling and action.phase=="open" and not _lift(action,step,draft,point):
		return {"result":{"status":"lift_unavailable"}}
	if moving and not _motion.contribute(job,at,_facts,draft,action.plan.target if handling and final else {}):
		return {"result":{"status":"blocked"}}
	if step.op=="move" and rule.get("carry",false) and action.patient not in action.team:
		if action.phase=="open" or final:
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
		var care = _care.call(action,action.index,_facts.cursor())
		if care==null:
			return {"result":{"status":"no_contact"}}
		draft.include(care.part)
		signs = care.get("signs",{})
	if moving and not final:
		return {"group":draft,"continue":true}
	for actor in action.team:
		var feedback = draft if actor==draft.subject else _facts.begin(draft.key,actor,"rescue_contact",point)
		var cue: Dictionary = rule.get("feedback",{}).duplicate(true)
		cue.sensation = step.op if final else "contact"
		cue.area = action.zone
		cue.intensity = cue.get("intensity",1.0)
		if not signs.is_empty() and actor==action.plan.get("examiner",action.team.front()):
			cue.examination = signs
		feedback.feedback(cue,at)
		if feedback!=draft:
			draft.include(feedback)
	return {"group":draft,"continue":moving and not final}

func settled(job: Dictionary, reply: Dictionary) -> void:
	var action: Dictionary = _actions[job.data.id]
	var step := _step(action)
	if reply.status!="applied":
		_stop(action,"interrupted")
		return
	if action.phase=="perform" and step.op in ["move","load","unload"]:
		_motion.discard(job.id,str(reply.seq))
	if reply.get("physical",{}).has("stopped"):
		_stop(action,"interrupted")
		reply.status = "interrupted"
		return
	if reply.at<job.due:
		return
	action.erase("ticket")
	if action.phase=="open":
		if step.get("charge")=="start" and step.get("cost",0)>0 and not action.spent.has(action.index):
			action.spent[action.index] = reply.effect
		if step.op in ["load","unload"] or (step.op=="move" and _catalog.methods[action.method].get("carry",false) and action.patient not in action.team):
			action.carrying = true
		_schedule(action,"perform",reply.at+step.duration-action.elapsed)
		return
	if action.phase=="perform":
		action.carrying = false
		action.log.append({"effect":reply.effect,"at":reply.at,"team":action.team,"index":action.index})
		if step.op=="support":
			action.status = "holding"
			_schedule(action,"hold",reply.at+step.hold)
			return
	action.elapsed = 0
	action.index += 1
	if action.index==_catalog.methods[action.method].steps.size():
		action.status = "completed"
		_uses.release.call(_token(action))
	else:
		action.status = "working"
		_schedule(action,"open",reply.at)

func next_at() -> int:
	var edge: int = -1 if _releases.is_empty() else _facts.cursor().at
	for action in _actions.values():
		if action.status not in ["working","holding","supported"]:
			continue
		for vote in action.votes.values():
			if edge<0 or vote.until<edge:
				edge = vote.until
	return edge

func collect_due(cut: Dictionary) -> Dictionary:
	for action in _actions.values():
		if action.status in ["working","holding","supported"] and (action.votes.values().any(func(v): return v.until<=cut.at) or not _eligible(action,cut)):
			_stop(action,"interrupted")
	var groups := []
	for key in _releases:
		var action: Dictionary = _releases[key]
		var part = _facts.begin(key,action.patient,"release_assistance",cut)
		if action.get("carrying",false):
			part.set_fact(action.patient,"carriers",[])
			part.deliver("E3",{"type":"released_support"})
		if action.status=="holding":
			var release = _care.call(action,action.index,cut,true)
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
	return {"version":1,"serial":_motion.capture(),"actions":_actions.duplicate(true),"releases":_releases.duplicate(true)}

func restore(saved: Dictionary) -> bool:
	if saved.get("version")!=1 or not saved.get("actions") is Dictionary or not saved.get("releases") is Dictionary:
		return false
	_actions = saved.actions.duplicate(true)
	_releases = saved.releases.duplicate(true)
	_motion.restore(saved.serial)
	for action in _actions.values():
		if not _catalog.methods.has(action.method):
			return false
		if action.get("carrying",false):
			var carried: Dictionary = _facts.read(action.patient,["carriers","placement"]).get("facts",{})
			if carried.get("carriers")!=action.team or carried.get("placement",{}).has("host"): return false
		if action.status=="supported":
			if action.has("ticket") or not action.get("carrying",false) or not _claim(action): return false
		elif action.status in ["working","holding"]:
			if not action.has("ticket") or _clock.result(action.ticket).status!="pending" or not _claim(action):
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
	_reach = Callable()
