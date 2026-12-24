extends RefCounted
## D4. A hidden correction does not change a public revision.
const Assessment = preload("assessment.gd")
var _goals := {}
var _event_goals := {}
var _required := []
var _control := []
var _source: Callable
var _actual := {}
var _public := {}
var _revisions := []
var _edition = preload("../runtime/edition.gd").new()
var due := -1
var _clock
var _assessment
var _orders
var _time: Callable
var _next_due := -1

func schedule(clock, orders, evaluation, point: Callable) -> void:
	_clock = clock
	_assessment = evaluation
	_orders = orders
	_time = point

func prepare(_job: Dictionary, _at: int) -> Dictionary:
	return {"result":{"status":"applied"}}

func settle(cut: Dictionary, _serial: int) -> String:
	var duties: Dictionary = _orders.update.call(cut.at)
	var samples := {}
	for id in _goals:
		var goal: Dictionary = _goals[id]
		if goal.has("task") or goal.has("items") or _actual.get(id,{}).get("closed",false): continue
		samples[id] = _source.call(goal.fact,cut)
		if samples[id].is_empty(): return "required/E2/missing_public_evidence"
	var review: Dictionary = _assessment.call(duties.duties,cut)
	if review.has("error"): return "required/"+review.error
	var reason := advance(cut,review,samples)
	if reason!="": return "required/"+reason
	_orders.conclusions.call(review.results)
	_next_due = -1
	for edge in [duties.due,review.due,due]:
		if edge>cut.at and (_next_due<0 or edge<_next_due): _next_due = edge
	var ticket: Dictionary = _clock.result("objectives")
	var change: Dictionary = _clock.revise("objectives",ticket.generation,_next_due)
	return "" if change.status in ["cancelled","scheduled"] else "required/D4/" + change.status

func install(catalog, evidence: Callable, rules: Dictionary, criteria: Callable) -> String:
	_required = rules.required
	_control = rules.control
	_source = evidence
	var tasks := {}
	for duty in catalog.missions:
		tasks[duty.id] = duty
		if not duty.get("condition",{}).is_empty():
			if not duty.get("until") is int or not duty.get("since",0) is int:
				return "D3/invalid_rule"
			var side: String = catalog.posts[duty.post].side
			if criteria.call(duty.condition,duty.until-duty.get("since",0),side).get("status")!="accepted":
				return "D3/invalid_rule"
	for objective in catalog.objectives:
		if not objective.get("id") is String or _goals.has(objective.id) or not objective.get("label") is String: return "D4/objective"
		if not objective.get("until") is int or objective.until<=0 or objective.get("publish","always") not in ["always","met","deadline","end","never"]: return "D4/publication"
		if objective.has("items"):
			for item in objective.items:
				var duty: Dictionary = tasks.get(item.task,{})
				if duty.get("condition",{}).is_empty() or duty.get("version",1)!=item.version or duty.post!=item.post: return "D4/missing_goal_item"
			_goals[objective.id] = objective.duplicate(true)
			continue
		if objective.has("task"):
			var duty: Dictionary = tasks.get(objective.task,{})
			if duty.get("condition",{}).is_empty() or objective.get("version",1)!=duty.get("version",1): return "D3/unknown_responsibility"
		else:
			var fact = objective.get("fact")
			if not fact is Dictionary or criteria.call(fact,objective.until,"").get("status")!="accepted":
				return "D4/missing_source"
			if fact.get("hold",0)>0 or fact.get("signature",false):
				return "D4/invalid_direct_condition"
		var condition: Dictionary = tasks[objective.task].condition if objective.has("task") else objective.fact
		if condition.kind=="extracted": _event_goals[objective.id] = condition
		_goals[objective.id] = objective
	return ""

func opening_evidence(catalog, at: Dictionary) -> String:
	for initial in catalog.missions:
		var condition: Dictionary = initial.get("condition",{})
		if not condition.is_empty() and _source.call(condition,at).is_empty():
			return "invalid_initial_duty_source/"+initial.id
	for goal in _goals.values():
		if goal.has("task") or goal.has("items"):
			continue
		if _source.call(goal.fact,at).is_empty():
			return "invalid_goal_source/"+goal.id
	return ""

func _next(edge: int, now: int) -> void:
	if edge>now and (due<0 or edge<due): due = edge

func _value(goal: Dictionary, value: Dictionary, deadline: bool) -> Dictionary:
	var result := value.duplicate()
	result.erase("before")
	result.erase("exit_seq")
	result.erase("event")
	var once: bool = goal.get("once",false) or goal.get("fact",{}).get("kind")=="extracted"
	result.closed = deadline or result.get("closed",false) or (once and result.met)
	return result

func _aggregate(goal: Dictionary, results: Dictionary) -> Dictionary:
	var every: bool = goal.aggregate=="all"
	var met := every
	var closed := true
	var decisive := false
	var evidence := {}
	var seq := 0
	var at := 0
	for item in goal.items:
		var result: Dictionary = results.get(item.task,{})
		if result.get("version")!=item.version: return {}
		evidence[item.task] = result.duplicate(true)
		at = maxi(at,result.at)
		seq = maxi(seq,result.seq)
		met = (met and result.met) if every else (met or result.met)
		closed = closed and result.closed
		decisive = decisive or (result.closed and result.met!=every)
	return {"seq":seq,"at":at,"met":met,"closed":closed or decisive,"items":evidence}

func advance(cut: Dictionary, review: Dictionary, samples: Dictionary) -> String:
	due = -1
	for id in _goals:
		var goal: Dictionary = _goals[id]
		for edge in [goal.until,goal.get("announce",0),goal.get("withdraw",-1)]: _next(edge,cut.at)
		var result: Dictionary = _actual.get(id,{})
		if not result.get("closed",false):
			var deadline: bool = cut.at>=goal.until
			var value: Dictionary = samples.get(id,{})
			var prior: Dictionary = value.get("before",{})
			if goal.has("items"):
				value = _aggregate(goal,review.results)
				if not review.prior.is_empty():
					var before: Dictionary = review.results.duplicate()
					before.merge(review.prior,true)
					prior = _aggregate(goal,before)
			elif goal.has("task"):
				value = review.results.get(goal.task,{})
				prior = review.prior.get(goal.task,{})
				for item in [value,prior]:
					if not item.is_empty() and item.version!=goal.get("version",1): return "D3/wrong_goal_version"
			if value.is_empty() and deadline: return "D3/missing_outcome"
			if not prior.is_empty() and prior.seq>=result.get("seq",0):
				result = _value(goal,prior,deadline)
			if not result.get("closed",false) and not value.is_empty():
				result = _value(goal,value,deadline)
			if not result.is_empty(): _actual[id] = result
		var proposal := {}
		if goal.get("publish")!="never" and goal.get("announce",0)<=cut.at and (not goal.has("withdraw") or cut.at<goal.withdraw):
			proposal = {"label":goal.label,"deadline":goal.until,"required":id in _required,"control":id in _control}
			var show: String = goal.get("publish","always")
			if not result.is_empty() and (show=="always" or (show=="met" and result.met) or (show=="deadline" and cut.at>=goal.until)):
				proposal.met = result.met
				proposal.closed = result.closed
		var previous: Dictionary = _public.get(id,{})
		if previous.get("value",{})!=proposal:
			var row := {"value":proposal,"version":previous.get("version",0)+1,"at":cut.at}
			_public[id] = row
			_revisions.append({"id":id,"record":row})
	return ""

func public_goals() -> Dictionary:
	var values := {}
	for id in _public:
		if not _public[id].value.is_empty(): values[id] = _public[id]
	_edition.publish({"purpose":"public"},values)
	return _edition.port()

# Eligibility uses exactly the public revision consumed by B4. Control
# objectives may be optional, so their outcome cannot block normal closure.
func _closed(ids: Array, require_success: bool) -> bool:
	for id in ids:
		var shown: Dictionary = _public.get(id,{}).get("value",{})
		if not shown.get("closed",false) or (require_success and not shown.get("met",false)):
			return false
	return true

func options() -> Array:
	return ["rules","abandon"] if _closed(_required,false) else ["abandon"]

func completion(at: int, mode: String) -> Dictionary:
	if mode not in options(): return {"error":"D4/unavailable_end"}
	var outcome := {}
	for id in _goals:
		var goal: Dictionary = _goals[id]
		var value: Dictionary = _actual.get(id,{})
		var shown: Dictionary = _public.get(id,{}).get("value",{})
		var disclosed: bool = shown.has("met") or (goal.get("publish")=="end" and not shown.is_empty())
		if not disclosed: continue
		var locked: bool = value.get("closed",false)
		outcome[id] = {"label":goal.label,"closed":locked,"met":value.get("met",false) and (locked or mode!="abandon")}
	var transfer := mode=="rules" and not _control.is_empty() and _closed(_control,true)
	return {"reason":mode,"at":at,"published":outcome,"takeover":transfer}

func confirm_extractions(point: Dictionary, assessment: Callable) -> String:
	for id in _goals:
		var bound: Dictionary = _goals[id]
		if not bound.has("items"): continue
		var stored: Dictionary = _actual.get(id,{})
		if stored.is_empty():
			if point.at>=bound.until: return "missing_goal_set"
			continue
		var proof: Dictionary = stored.get("items",{})
		for item in bound.items:
			if not proof.has(item.task) or assessment.call(point,item.task,item.version,proof[item.task]).is_empty(): return "unproven_goal_item"
		var aggregate := _aggregate(bound,proof)
		if aggregate.is_empty() or _value(bound,aggregate,point.at>=bound.until)!=stored: return "different_goal_set"
	for id in _event_goals:
		var goal: Dictionary = _goals[id]
		var result: Dictionary = _actual.get(id,{})
		var fact: Dictionary = _source.call(_event_goals[id],point)
		if fact.is_empty(): return "missing_exit_evidence"
		var event: Dictionary = fact.event
		var earned: bool = not event.is_empty() and event.at<=goal.until and not Assessment.closed_before(result,event)
		if goal.has("task"):
			var prior: Dictionary = assessment.call(point,goal.task,goal.get("version",1))
			earned = earned and prior.get("met",false) and prior.get("seq")==event.seq
		if earned!=result.get("met",false): return "unmatched_exit_outcome"
		if earned and (not result.get("closed",false) or result.get("seq")!=event.seq or result.get("at")!=event.at):
			return "misplaced_exit_outcome"
		var display: Dictionary = _public.get(id,{}).get("value",{})
		if display.has("met") and (display.met!=earned or display.get("closed")!=result.get("closed")):
			return "unconfirmed_exit_display"
	return ""

func capture() -> Dictionary:
	return {"actual":_actual,"public":_public,"history":_revisions,"edition":_edition.capture()}

func restore(saved: Dictionary) -> bool:
	if not saved.get("actual") is Dictionary or not saved.get("public") is Dictionary or not saved.get("history") is Array: return false
	for id in saved.actual.keys()+saved.public.keys():
		if not _goals.has(id): return false
	_actual = saved.actual
	_public = saved.public
	_revisions = saved.history
	return _edition.restore(saved.get("edition",{}))
