extends RefCounted
## D4. A hidden correction does not change a public revision.
const Assessment = preload("assessment.gd")
var _goals := {}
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
	var review: Dictionary = _assessment.call(duties.duties,cut)
	if review.has("error"): return "required/"+review.error
	_orders.conclusions.call(review.results)
	var reason := advance(cut,review.results)
	if reason!="": return "required/"+reason
	_next_due = -1
	for edge in [duties.due,review.due,due]:
		if edge>cut.at and (_next_due<0 or edge<_next_due): _next_due = edge
	var ticket: Dictionary = _clock.result("objectives")
	var change: Dictionary = _clock.revise("objectives",ticket.generation,_next_due)
	return "" if change.status in ["cancelled","scheduled"] else "required/D4/" + change.status

func install(catalog, evidence: Callable) -> String:
	_source = evidence
	var tasks := {}
	for duty in catalog.missions:
		tasks[duty.id] = duty
		if not duty.get("condition",{}).is_empty() and not Assessment.supports(duty.condition): return "D3/invalid_rule"
	for objective in catalog.objectives:
		if not objective.get("id") is String or _goals.has(objective.id) or not objective.get("label") is String: return "D4/objective"
		if not objective.get("until") is int or objective.until<=0 or objective.get("publish","always") not in ["always","met","deadline","end","never"]: return "D4/publication"
		if objective.has("task"):
			var duty: Dictionary = tasks.get(objective.task,{})
			if duty.get("condition",{}).is_empty() or objective.get("version",1)!=duty.get("version",1): return "D3/unknown_responsibility"
		elif not Assessment.supports(objective.get("fact",{})) or objective.fact.get("hold",0)>0 or objective.fact.get("signature",false):
			return "D4/missing_source"
		_goals[objective.id] = objective
	return ""

func _next(edge: int, now: int) -> void:
	if edge>now and (due<0 or edge<due): due = edge

func advance(cut: Dictionary, results: Dictionary) -> String:
	due = -1
	for id in _goals:
		var goal: Dictionary = _goals[id]
		for edge in [goal.until,goal.get("announce",0),goal.get("withdraw",-1)]: _next(edge,cut.at)
		var result: Dictionary = _actual.get(id,{})
		if not result.get("closed",false):
			var value: Dictionary = results.get(goal.task,{}) if goal.has("task") else _source.call(goal.fact,cut)
			if value.is_empty() and not goal.has("task"): return "E2/missing_public_evidence"
			if value.is_empty() and cut.at>=goal.until: return "D3/missing_outcome"
			if not value.is_empty():
				result = value.duplicate()
				result.closed = cut.at>=goal.until or result.get("closed",false) or (goal.get("once",false) and result.met)
				_actual[id] = result
		var proposal := {}
		if goal.get("announce",0)<=cut.at and cut.at<goal.get("withdraw",cut.at+1):
			proposal = {"label":goal.label,"deadline":goal.until}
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

func completion(at: int, mode: String) -> Dictionary:
	if mode not in ["finish","abandon","rules"]: return {"error":"D4/unknown_end"}
	var complete := not _goals.is_empty()
	var outcome := {}
	for id in _goals:
		var goal: Dictionary = _goals[id]
		var value: Dictionary = _actual.get(id,{})
		if not value.get("closed",false): complete = false
		if goal.get("publish")=="end" and value.get("closed",false) and goal.get("announce",0)<=at and goal.get("withdraw",at+1)>at:
			outcome[id] = {"label":goal.label,"met":value.met}
	if mode=="rules" and not complete: return {"error":"D4/unsettled"}
	return {"reason":"rules" if complete and mode!="abandon" else "abandon","at":at,"published":outcome}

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
