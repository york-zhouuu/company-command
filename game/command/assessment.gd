extends RefCounted
## D3. Maintain evidence intervals at settlement boundaries including deadlines.
var qualification: Callable
const Values = preload("../world/contract.gd")
var _facts: Callable
var _intervals := {}
var _records := []
var _reports := {}

func report(id: String, duty: Dictionary, outcome: Dictionary, send: Callable) -> void:
	var key := JSON.stringify([id,duty.version,duty.segment,outcome.revision])
	if _reports.has(key): return
	var assessment := {"id":id,"version":duty.version,"segment":duty.segment,"revision":outcome.revision,
		"attempt":duty.attempt,"met":outcome.met,"at":outcome.at}
	var sender: Dictionary = duty.receiver.duplicate()
	sender.until = duty.until
	var result: Dictionary = send.call(sender,{"kind":"assessment","id":key,"version":outcome.revision,
		"channel":duty.channel,"until":duty.until,"target":duty.report_target,
		"parts":[JSON.stringify(assessment)],"assessment":assessment})
	if result.status!="busy": _reports[key] = {"basis":assessment,"result":result.duplicate(true)}
var due := -1

func _init(facts: Callable) -> void:
	_facts = facts

static func supports(rule: Dictionary) -> bool:
	if not rule.get("subject") is String or rule.subject.is_empty():
		return false
	if not rule.get("hold",0) is int or rule.get("hold",0)<0:
		return false
	if not rule.get("responsibility",false) is bool or not rule.get("continuous",false) is bool or not rule.get("signature",false) is bool:
		return false
	match rule.get("kind",""):
		"extracted":
			return rule.get("hold",0)==0 and rule.get("continuous",false)==false and (not rule.has("zone") or (rule.zone is String and rule.zone!=""))
		"zone": return rule.get("bounds") is AABB and rule.bounds.is_finite() and rule.bounds.has_volume()
		"present": return rule.get("value",true) is bool
		"structure","hull","functions","pose","passage":
			var path = rule.get("path",[])
			return path is Array and path.all(func(part): return part is String and part!="") and rule.has("value") and Values.plain(rule.value)
	return false

# Checks the declared condition only. It cannot query whether a subject exists.
static func criteria(rule: Dictionary, zones: Dictionary, duration_us: int, version: int) -> Dictionary:
	if version!=1:
		return {"status":"unsupported_condition_version"}
	if not supports(rule):
		return {"status":"invalid_condition"}
	if duration_us<=0 or rule.get("hold",0)>duration_us:
		return {"status":"invalid_duration"}
	if rule.kind=="extracted" and rule.has("zone") and not zones.has(rule.zone):
		return {"status":"unknown_zone"}
	return {"status":"accepted","version":version,"condition":rule.duplicate(true)}

func _apply(id: String, duty: Dictionary, state: Dictionary, sample: Dictionary, eligibility: Dictionary) -> int:
	var rule: Dictionary = duty.condition
	var met: bool = sample.met and not eligibility.get("suspended",false) and eligibility.active and (not rule.get("signature",false) or eligibility.signed)
	if not met: state.since = -1
	elif state.since<0: state.since = sample.at
	var ready: int = state.since+rule.get("hold",0)
	var wake: int = ready if met and ready>sample.at and ready<=duty.until else -1
	met = met and ready<=sample.at
	if met and state.first<0: state.first = sample.at
	state.done = sample.at>=duty.until or not eligibility.active or (met and not rule.get("continuous",false))
	var old: Dictionary = state.result
	if old.get("met")!=met or old.get("closed")!=state.done or old.get("segment")!=eligibility.get("segment",duty.segment):
		state.revision += 1
		state.result = {"segment":eligibility.get("segment",duty.segment),"version":duty.version,"revision":state.revision,"prior":state.revision-1,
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
			fact.eligibility = qualification.call(duty,fact.event.seq)
			if fact.eligibility.is_empty(): return {"error":"D5/missing_duty_order"}
	var output := {}
	var prior := {}
	due = -1
	for id in facts:
		var duty: Dictionary = duties[id]
		var key := JSON.stringify([id,duty.version])
		var state: Dictionary = _intervals.get_or_add(key,{"since":-1,"first":-1,"revision":0,"done":false,"result":{}})
		var sample: Dictionary = facts[id]
		if not state.done and state.get("segment",duty.segment)!=duty.segment and (duty.condition.get("signature",false) or state.get("gap",false)):
			state.since = -1
		state.gap = duty.get("suspended",false)
		if state.gap and not state.done and not sample.has("before"):
			state.since = -1
		state.segment = duty.segment
		if not state.done and sample.has("before") and sample.exit_seq>state.get("consumed",0):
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
	var eligibility: Dictionary = qualification.call(duty,event.seq)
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
	return {"intervals":_intervals,"records":_records,"reports":_reports}

func restore(state: Dictionary) -> bool:
	if not state.get("intervals") is Dictionary or not state.get("records") is Array: return false
	_intervals = state.intervals
	_records = state.records
	_reports = state.get("reports",{})
	return true
