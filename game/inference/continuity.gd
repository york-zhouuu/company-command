extends RefCounted
## The request can be discarded once only delivery remains. No code can
## dispatch a compact address as a prompt.
const Protocol = preload("protocol.gd")
const Work = preload("work.gd")
const Materials = preload("materials.gd")
const HEADER := ["actor","term","post","purpose","work","generation","turn","package","version","deadline"]

static func address(q: Dictionary) -> Dictionary:
	var fields := {}
	for k in HEADER:
		if q.has(k): fields[k] = q[k]
	if q.has("operation"): fields.operation = q.operation
	return fields

static func compact(job: Dictionary) -> void:
	if job.q.has("request_digest"): return
	var q := address(job.q)
	q.request_digest = job.digest
	if job.kind=="choose":
		q.options = []
		for item in job.q.options:
			q.options.append({"id":item.id,"method":item.method,"target":item.target,"version":item.version})
	else:
		q.tools = job.q.tools
		if job.q.has("parent"): q.parent = job.q.parent
	job.q = q
	job.mapping = Work._digest(q)

static func valid_result(job: Dictionary, answer: Dictionary) -> bool:
	if not Protocol._text(answer.get("status")): return false
	if answer.status not in ["ok","tie"]: return answer.size()==1
	if job.kind=="choose":
		if not answer.get("scores") is Array or answer.scores.size()!=job.q.options.size(): return false
		var raw := []
		for item in answer.scores:
			if not item is Dictionary or not item.has("value"): return false
			raw.append({"slot":raw.size(),"score":item.value})
		return Protocol._parse_scores(raw,job.q)==answer
	var intent = answer.get("intent")
	if answer.status!="ok" or answer.size()!=2 or not intent is Dictionary: return false
	match intent.get("kind"):
		"draft": return intent.size()==2 and Protocol._text(intent.get("text"))
		"wait": return intent.size()==1
		"tool":
			if not Protocol._fields(intent,["kind","name","arguments","version"]) or not intent.arguments is Dictionary: return false
			for tool in job.q.tools:
				if tool.name!=intent.name or typeof(tool.version)!=typeof(intent.version) or tool.version!=intent.version: continue
				if not Protocol._fields(intent.arguments,tool.arguments.keys()): return false
				for k in tool.arguments:
					var arg = intent.arguments[k]
					if not tool.arguments[k].any(func(v): return typeof(v)==typeof(arg) and v==arg): return false
				return true
	return false

static func valid_request(job: Dictionary) -> bool:
	var q: Dictionary = job.q
	if not q.has_all(HEADER) or Work.OWNERS.get(job.kind)!=job.owner: return false
	if not q.has("request_digest"):
		return job.digest==Work._digest(q) and not job.has("mapping")
	if q.request_digest!=job.digest or job.get("mapping")!=Work._digest(q): return false
	if job.kind=="choose":
		if not Protocol._fields(q,HEADER+["request_digest","options"]) or not q.options is Array or q.options.size()<2: return false
		var ids := {}
		for option in q.options:
			if not Protocol._fields(option,["id","method","target","version"]) or ids.has(option.id): return false
			ids[option.id] = true
		return true
	return Protocol._fields(q,HEADER+["request_digest","tools"],["parent"]) and q.tools is Array

static func capture_job(job: Dictionary) -> void:
	job.keep = Work.keep_progress(job)
	if job.state in Work.FINAL: return
	if not job.keep:
		job.stop = "no_retention_grant"
		job.answer = {}
		job.q = address(job.q)
	elif job.state=="ready":
		compact(job)

# An unsent rejection may have no registered input. Once a row was
# dispatched, the original registration is required even for an empty view.
static func valid_input(job: Dictionary, has_row: bool) -> bool:
	var registered: Dictionary = job.get("registered",{})
	if registered.has(job.attempt):
		return job.get("input")==registered[job.attempt]
	if job.has("input") or job.has("input_receipt") or job.get("full",false): return false
	if has_row or job.has("dispatched") or job.segment>0: return false
	return job.answer.get("status") not in ["ok","tie"]

# The already charged segments plus the inbound row must be sufficient
# for a successful answer. This never pays time or issues a B3 receipt.
static func payable(job: Dictionary, result: Dictionary, history: Dictionary, late: bool) -> bool:
	if late or not job.keep or job.has("purpose") or result.get("status")!="complete": return true
	if result.get("unknown",false) or not result.get("consumed",[]) is Array: return false
	var count = result.get("count",result.get("consumed",[]).size())
	if not count is int or count<0 or (result.has("consumed") and result.consumed.size()!=count): return false
	var covered = Materials.covered_refs(job,result)
	if covered==null or (count==0 and not covered.is_empty()): return false
	var offset := 0
	if history.size()!=job.segment: return false
	for segment in job.segment:
		var step: Dictionary = history.get(segment,{})
		if step.get("offset")!=offset or step.count<0: return false
		if step.state!=("proved" if step.count>0 else "not_consumed"): return false
		offset += step.count
		covered.append_array(step.refs)
	if result.get("offset")!=offset: return false
	if not ((count>0 and result.get("full")==true) or (offset>0 and job.get("full")==true)): return false
	for ref in job.scope.refs:
		if ref not in covered: return false
	return true

static func valid_job(job: Dictionary) -> bool:
	if not job.get("keep") is bool or not job.get("answer") is Dictionary or job.keep!=Work.keep_progress(job): return false
	if job.has("purpose"):
		if job.keep: return job.digest==Work._digest(job.q)
		return job.state in Work.FINAL or (job.get("stop")=="no_retention_grant" and job.answer.is_empty() and job.q==address(job.q))
	if job.state in Work.FINAL:
		if not job.answer.is_empty(): return false
		if job.state=="confirmed":
			if not job.received or not job.has("confirmed_at"): return false
			if job.get("legacy_confirmed",false): return not job.has("handoff")
			return Protocol._text(job.get("handoff")) and Protocol._text(job.get("answer_digest"))
		if job.has("handoff") or job.has("confirmed_at"): return false
		if job.received and not job.get("legacy_ended",false) and not job.get("legacy_gap",false):
			return job.has("answer_digest") and (job.state=="withdrawn" or job.has("prior_delivery"))
		return true
	if not job.keep:
		return job.get("legacy_gap",false) and job.get("stop")=="no_retention_grant" and job.answer.is_empty() and job.q==address(job.q)
	if job.grant.get("local",true)!=true or job.scope.get("local")!=true or job.scope.get("external")!=false: return false
	if not valid_request(job) or job.has("stop") or job.has("handoff"): return false
	if job.state=="ready":
		if not job.has("delivery") or not job.q.has("request_digest") or not valid_result(job,job.answer): return false
		if job.received and job.get("answer_digest")!=Work.delivery_digest(job): return false
		if job.answer.status in ["ok","tie"] and (not job.get("full",false) or (not job.scope.refs.is_empty() and not job.has("input_receipt"))): return false
	elif job.received or not job.answer.is_empty(): return false
	return job.state!="queued" or not job.q.has("request_digest")

# v1 actually granted ordinary resumption only for a proved empty packet.
# Its positive grants must survive without broadening the negative ones.
static func from_v1(job: Dictionary) -> bool:
	if job.has("purpose"):
		if job.get("purpose")=="organize" and job.has("scope"): job.scope.erase("retain")
		return true
	if not job.has("grant") or not job.has("keep") or not job.get("answer") is Dictionary: return false
	if job.state in Work.FINAL:
		if job.state=="confirmed": job.legacy_confirmed = true
		elif job.received: job.legacy_ended = true
		return not job.keep
	var scope: Dictionary = job.get("scope",{})
	var permitted: bool = job.grant.get("retain")==true and scope.get("retain")==true
	if permitted!=job.keep: return false
	if not permitted:
		if job.get("stop")!="no_retention_grant" or not job.answer.is_empty(): return false
		job.legacy_gap = true
		return true
	if scope.get("refs")!=[] or job.digest!=Work._digest(job.q): return false
	job.grant.continuity = true
	scope.merge({"continuity":true,"stamp":"empty","text_result":true})
	if job.state=="ready":
		if not job.has("delivery") or job.answer.is_empty(): return false
		if job.received: job.answer_digest = Work.delivery_digest(job)
		compact(job)
	return true
