extends RefCounted
## D3. Maintain evidence intervals at settlement boundaries including deadlines.
const Orders = preload("orders.gd")
var _facts: Callable
var _intervals := {}
var _records := []
var due := -1

func _init(facts: Callable) -> void:
	_facts = facts

static func supports(rule: Dictionary) -> bool:
	if not rule.get("subject") is String or not rule.get("hold",0) is int or rule.get("hold",0)<0: return false
	match rule.get("kind",""):
		"extracted":
			return rule.get("hold",0)==0 and rule.get("continuous",false)==false and (not rule.has("zone") or (rule.zone is String and rule.zone!=""))
		"zone": return rule.get("bounds") is AABB
		"present": return rule.get("value",true) is bool
		"structure","hull","functions","pose","passage": return rule.get("path",[]) is Array and rule.has("value")
	return false

func _apply(id: String, duty: Dictionary, state: Dictionary, sample: Dictionary, eligibility: Dictionary) -> int:
	var rule: Dictionary = duty.condition
	var met: bool = sample.met and eligibility.active and (not rule.get("signature",false) or eligibility.signed)
	if not met: state.since = -1
	elif state.since<0: state.since = sample.at
	var ready: int = state.since+rule.get("hold",0)
	var wake: int = ready if met and ready>sample.at and ready<=duty.until else -1
	met = met and ready<=sample.at
	if met and state.first<0: state.first = sample.at
	state.done = sample.at>=duty.until or not eligibility.active or (met and not rule.get("continuous",false))
	var old: Dictionary = state.result
	if old.get("met")!=met or old.get("closed")!=state.done:
		state.revision += 1
		state.result = {"version":duty.version,"revision":state.revision,"prior":state.revision-1,
			"met":met,"first":state.first,"at":sample.at,"seq":sample.seq,"closed":state.done}
		_records.append({"id":id,"result":state.result.duplicate()})
	return wake

func assess(duties: Dictionary, cut: Dictionary) -> Dictionary:
	var facts := {}
	for id in duties:
		var duty: Dictionary = duties[id]
		if duty.condition.is_empty() or cut.at<duty.since: continue
		if not supports(duty.condition): return {"error":"D3/condition"}
		var key := JSON.stringify([id,duty.version])
		if _intervals.get(key,{}).get("done",false):
			facts[id] = {}
			continue
		facts[id] = _facts.call(duty.condition,cut)
		var fact: Dictionary = facts[id]
		if fact.is_empty(): return {"error":"E2/missing_task_evidence"}
		if fact.has("before") or (duty.condition.kind=="extracted" and fact.met):
			fact.eligibility = Orders.qualifications(duty,fact.event.seq)
			if fact.eligibility.is_empty(): return {"error":"D5/missing_duty_order"}
	var output := {}
	var prior := {}
	due = -1
	for id in facts:
		var duty: Dictionary = duties[id]
		var key := JSON.stringify([id,duty.version])
		var state: Dictionary = _intervals.get_or_add(key,{"since":-1,"first":-1,"revision":0,"done":false,"result":{}})
		var sample: Dictionary = facts[id]
		if sample.has("before") and sample.exit_seq>state.get("consumed",0):
			_apply(id,duty,state,sample.before,sample.eligibility)
			prior[id] = state.result
			state.consumed = sample.exit_seq
		if not state.done:
			var eligibility := duty
			if duty.condition.kind=="extracted" and sample.met:
				if sample.seq<=state.get("consumed",0): sample.met = false
				else:
					state.consumed = sample.seq
					eligibility = sample.eligibility
			var wake := _apply(id,duty,state,sample,eligibility)
			if not state.done and not duty.active: wake = _apply(id,duty,state,sample,duty)
			if wake>=0 and (due<0 or wake<due): due = wake
		output[id] = state.result
	return {"results":output,"prior":prior,"due":due}

static func closed_before(result: Dictionary, event: Dictionary) -> bool:
	if not result.get("closed",false) or event.is_empty(): return false
	return result.at<event.at or (result.at==event.at and result.seq<event.seq)

func departure_basis(duty: Dictionary,state: Dictionary,point: Dictionary) -> String:
	var rule: Dictionary = duty.condition
	var result: Dictionary = state.get("result",{})
	if not state.is_empty() and (result.get("version")!=duty.version or state.get("done")!=result.get("closed")):
		return "invalid_duty_outcome"
	var fact: Dictionary = _facts.call({"kind":"extracted","subject":rule.subject} if rule.kind!="extracted" else rule,point)
	if fact.is_empty(): return "missing_exit_evidence"
	var event: Dictionary = fact.event
	var consumed: int = state.get("consumed",0)
	var relevant: bool = not event.is_empty() and event.at>=duty.since and event.at<=duty.until
	if not relevant:
		if consumed!=0 or (rule.kind=="extracted" and result.get("met",false)): return "unearned_exit"
		return ""
	var eligibility := Orders.qualifications(duty,event.seq)
	if eligibility.is_empty(): return "missing_original_duty"
	var locked := closed_before(result,event)
	if consumed!=event.seq:
		if consumed==0 and (locked or not eligibility.active) and not (rule.kind=="extracted" and result.get("met",false)): return ""
		return "missing_consumption"
	if rule.kind=="extracted":
		var earned: bool = eligibility.active and (not rule.get("signature",false) or eligibility.signed)
		if result.get("met")!=earned or (earned and (not result.closed or result.seq!=event.seq or result.at!=event.at)):
			return "unconfirmed_extraction"
	return ""

func capture() -> Dictionary:
	return {"intervals":_intervals,"records":_records}

func restore(state: Dictionary) -> bool:
	if not state.get("intervals") is Dictionary or not state.get("records") is Array: return false
	_intervals = state.intervals
	_records = state.records
	return true
