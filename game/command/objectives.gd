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
		if goal.has("task") or _actual.get(id,{}).get("closed",false): continue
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

static func _supported(rule: Dictionary, rules: Dictionary) -> bool:
	if not Assessment.supports(rule): return false
	return rule.kind!="extracted" or not rule.has("zone") or rules.zones.has(rule.zone)

func install(catalog, evidence: Callable, rules: Dictionary) -> String:
	_required = rules.required
	_control = rules.control
	_source = evidence
	var tasks := {}
	for duty in catalog.missions:
		tasks[duty.id] = duty
		if not duty.get("condition",{}).is_empty() and not _supported(duty.condition,rules): return "D3/invalid_rule"
	for objective in catalog.objectives:
		if not objective.get("id") is String or _goals.has(objective.id) or not objective.get("label") is String: return "D4/objective"
		if not objective.get("until") is int or objective.until<=0 or objective.get("publish","always") not in ["always","met","deadline","end","never"]: return "D4/publication"
		if objective.has("task"):
			var duty: Dictionary = tasks.get(objective.task,{})
			if duty.get("condition",{}).is_empty() or objective.get("version",1)!=duty.get("version",1): return "D3/unknown_responsibility"
		elif not _supported(objective.get("fact",{}),rules) or objective.fact.get("hold",0)>0 or objective.fact.get("signature",false):
			return "D4/missing_source"
		var condition: Dictionary = tasks[objective.task].condition if objective.has("task") else objective.fact
		if condition.kind=="extracted": _event_goals[objective.id] = condition
		_goals[objective.id] = objective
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
			if goal.has("task"):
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
