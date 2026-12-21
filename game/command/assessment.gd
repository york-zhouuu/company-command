extends RefCounted
## D3. Maintain evidence intervals at settlement boundaries including deadlines.
var _facts: Callable
var _intervals := {}
var _records := []
var due := -1

func _init(facts: Callable) -> void:
	_facts = facts

static func supports(rule: Dictionary) -> bool:
	if not rule.get("subject") is String or not rule.get("hold",0) is int or rule.get("hold",0)<0: return false
	match rule.get("kind",""):
		"zone": return rule.get("bounds") is AABB
		"present": return rule.get("value",true) is bool
		"structure","hull","functions","pose","passage": return rule.get("path",[]) is Array and rule.has("value")
	return false

func assess(duties: Dictionary, cut: Dictionary) -> Dictionary:
	due = -1
	var output := {}
	for id in duties:
		var duty: Dictionary = duties[id]
		var rule: Dictionary = duty.condition
		if rule.is_empty() or cut.at<duty.since: continue
		if not supports(rule): return {"error":"D3/condition"}
		var key := JSON.stringify([id,duty.version])
		var state: Dictionary = _intervals.get_or_add(key,{"since":-1,"first":-1,"revision":0,"done":false,"result":{}})
		if not state.done:
			var fact: Dictionary = _facts.call(rule,cut)
			if fact.is_empty(): return {"error":"E2/missing_task_evidence"}
			var met: bool = fact.met and duty.active and (not rule.get("signature",false) or duty.signed)
			if not met: state.since = -1
			elif state.since<0: state.since = cut.at
			var ready: int = state.since+rule.get("hold",0)
			if met and ready>cut.at and ready<=duty.until and (due<0 or ready<due): due = ready
			met = met and ready<=cut.at
			if met and state.first<0: state.first = cut.at
			state.done = cut.at>=duty.until or not duty.active or (met and not rule.get("continuous",false))
			var old: Dictionary = state.result
			if old.get("met")!=met or old.get("closed")!=state.done:
				state.revision += 1
				state.result = {"version":duty.version,"revision":state.revision,"prior":state.revision-1,
					"met":met,"first":state.first,"at":cut.at,"seq":fact.seq,"closed":state.done}
				_records.append({"id":id,"result":state.result.duplicate()})
		output[id] = state.result
	return {"results":output,"due":due}

func capture() -> Dictionary:
	return {"intervals":_intervals,"records":_records}

func restore(state: Dictionary) -> bool:
	if not state.get("intervals") is Dictionary or not state.get("records") is Array: return false
	_intervals = state.intervals
	_records = state.records
	return true
