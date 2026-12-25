extends RefCounted
## J06 / J07 / J14. Each request is bound to a product-supplied caller and
## its own proof, not a caller name or a return address inside the request.
const Protocol = preload("protocol.gd")
const Id = preload("../runtime/vault.gd")
const Deadlines = preload("../core/deadlines.gd")
const OWNERS := {"choose":"C3","plan":"C1"}
const FINAL := ["confirmed","withdrawn","superseded","lost","expired","rejected"]
var _entry: WeakRef
var _bundle: Dictionary
var _notify := {}
var materials
var _optional := {}
var deferred_device := false
var current := {}
var _latest := {}
var jobs := {}
var now := 0
var sequence := 0
var _submitting := false

func _init(entry, bundle: Dictionary) -> void:
	_entry = weakref(entry)
	_bundle = bundle
	materials = preload("materials.gd").new(entry)

func clock(at: int) -> void:
	now = at

func _active() -> bool:
	var entry = _entry.get_ref()
	return entry != null and entry.authorized()

func _thread(owner: String, q: Dictionary) -> String:
	var entry = _entry.get_ref()
	var key := JSON.stringify([entry.battle,entry.branch,owner,q.actor,q.term,q.post,q.purpose,q.work])
	var newest := {}
	var subject := JSON.stringify([owner,q.actor,q.term,q.post,q.purpose,q.work])
	for previous in _latest.values():
		var prior: Dictionary = jobs[previous]
		if prior.get("subject")!=subject: continue
		if newest.is_empty() or prior.q.generation>newest.q.generation: newest = prior
	if not newest.is_empty() and (newest.state not in FINAL or q.generation<=newest.q.generation): return newest.thread
	return key

func _approve(owner: String, q: Dictionary, use: String) -> Dictionary:
	var entry = _entry.get_ref()
	if not _active() or not entry.approvals.has(owner) or not entry.approvals[owner].is_valid(): return {}
	var grant = entry.approvals[owner].call({"run":entry.run,"branch":entry.branch,"operation":use,"request":q.duplicate(true)})
	if not grant is Dictionary or grant.get("run") != entry.run or grant.get("request") != q or grant.get("operation") != use: return {}
	if not grant.get("side") is String or grant.side == "" or not grant.get("until") is int or not Deadlines.before(now,grant.until):
		return {}
	if grant.get("local") != true or not grant.get("version") is int: return {}
	var approved := {"side":grant.side,"until":grant.until,"version":grant.version,"retain":grant.get("retain")==true}
	if not q.has("operation"): approved.continuity = grant.get("continuity")==true
	return approved

func _expired(q: Dictionary) -> bool:
	if q.deadline.is_empty(): return false
	if q.deadline.inclusive: return not Deadlines.through(now,q.deadline.at)
	return not Deadlines.before(now,q.deadline.at)

# Compare mandatory authority first. Only a matching approval can
# narrow the optional history rights already attached to this work.
static func _same_scope(original: Dictionary, renewal: Dictionary) -> bool:
	if renewal.is_empty(): return false
	var allow_detail: bool = renewal.retain
	renewal.retain = original.retain
	if original!=renewal: return false
	if not allow_detail: original.retain = false
	return true

func _renew(job: Dictionary, grant: Dictionary) -> bool:
	var before: bool=job.grant.retain
	if not _same_scope(job.grant,grant): return false
	if before and not job.grant.retain: _entry.get_ref()._timeline.restrict(job)
	return true

func _permitted(job: Dictionary, use: String) -> bool:
	if not _active() or _expired(job.q): return false
	var grant := _approve(job.owner,job.q,use)
	if job.has("purpose"): return grant==job.grant
	return _renew(job,grant)

func authorize(proof: Dictionary) -> Dictionary:
	return materials.authorize(proof) if _active() else {}

func _context(job: Dictionary, use: String) -> Dictionary:
	if not _active() or _expired(job.q): return {}
	if job.get("purpose")=="process":
		if use!="submit" and materials.device(job.q.guard,"current").get("status")!="current": return {}
		return {"until":job.grant.until}
	if not _permitted(job,use): return {}
	return materials.view(job,use)

func _bound(owner: String) -> bool:
	return _notify.has(owner) and _notify[owner].is_valid()

static func _digest(value) -> String:
	return JSON.stringify(value,"",true,true).sha256_text()

func _parent(q: Dictionary, last: Dictionary, thread: String, owner: String, grant: Dictionary) -> bool:
	if q.turn != last.q.turn + 1 or q.deadline != last.q.deadline or q.get("parent") != last.attempt or last.state != "confirmed":
		return false
	if not last.has("tool") or _digest(q.feedback.tool) != last.tool or q.feedback.at < last.confirmed_at or q.feedback.at > now:
		return false
	for old in jobs.values():
		if old.thread != thread or old.q.generation != q.generation: continue
		if old.q.package == q.package or old.get("receipt") == q.feedback.receipt: return false
	return _same_scope(grant,_approve(owner,q,"tool_receipt"))

func submit(kind: String, request: Dictionary, owner: String) -> Dictionary:
	if _submitting: return {"status":"busy"}
	_submitting = true
	var result := _submit(kind,request,owner)
	_submitting = false
	return result

func _submit(kind: String, request: Dictionary, owner: String) -> Dictionary:
	if not _active() or OWNERS.get(kind) != owner or not _bound(owner): return {"status":"unavailable"}
	var q := request.duplicate(true)
	var issue := Protocol.validate(q,kind,_bundle.models[kind])
	if issue != "": return {"status":issue}
	var grant := _approve(owner,q,"submit")
	if grant.is_empty(): return {"status":"forbidden"}
	var thread := _thread(owner,q)
	var key := JSON.stringify([thread,q.generation,q.turn])
	if jobs.has(key):
		var previous: Dictionary = jobs[key]
		if previous.digest != _digest(q) or not _renew(previous,grant): return {"status":"conflict"}
		return {"status":previous.get("reason",previous.state),"ref":previous.ref,"key":key}
	var last: Dictionary = jobs.get(_latest.get(thread,""),{})
	if not grant.continuity: return {"status":"continuity_required"}
	var check := {"owner":owner,"q":q,"grant":grant}
	var scope: Dictionary = materials.view(check,"recheck")
	if scope.is_empty(): return {"status":"invalid_material"}
	if not permits_result(kind,scope): return {"status":"continuity_required"}
	if last.is_empty() and q.turn != 0: return {"status":"missing_parent"}
	if not last.is_empty():
		if q.generation < last.q.generation: return {"status":"obsolete"}
		if q.generation == last.q.generation:
			if not _parent(q,last,thread,owner,grant):
				return {"status":"wrong_parent"}
		else:
			if q.turn != 0 or not _same_scope(grant,_approve(owner,q,"replace")): return {"status":"replacement_forbidden"}
			close_job(last,"superseded")
	var entry = _entry.get_ref()
	sequence += 1
	var job := {"owner":owner,"kind":kind,"grant":grant,"thread":thread,"key":key,"q":q,"ref":Id.identity(),
		"state":"queued","attempt":Id.identity(),"segment":0,"order":sequence,"entered":now,
		"run":entry.run,"branch":entry.branch,"answer":{},"noticed":false,"received":false}
	job.scope = scope
	job.subject = JSON.stringify([owner,q.actor,q.term,q.post,q.purpose,q.work])
	job.digest = _digest(q)
	if q.has("feedback"): job.receipt = q.feedback.receipt
	jobs[key] = job
	current[thread] = key
	_latest[thread] = key
	var error := ""
	if _expired(q): error = "expired"
	elif not entry.can_dispatch(): error = "backend_unavailable"
	else:
		var view := _context(job,"submit")
		if view.is_empty(): error = "invalid_material"
		else:
			job.until = mini(grant.until,view.until)
			var size := JSON.stringify(Protocol.payload(q,view),"",false,true).to_utf8_buffer().size() + var_to_bytes(q).size()
			if size > int(_bundle.limits.frame_bytes) - 1024: error = "frame_limit"
			else: job.bytes = size
	if error == "": error = _admit(job)
	if error == "": error = entry.admission(job)
	if error != "":
		close_job(job,"rejected")
		job.reason = error
		return {"status":error,"ref":job.ref,"key":key}
	return {"status":"queued","ref":job.ref,"key":key}

func _admit(job: Dictionary) -> String:
	var count := 0
	var side := 0
	var actor := 0
	var bytes := 0
	for charge in _entry.get_ref().draining():
		count += 1
		if charge.side == job.grant.side: side += 1
		if charge.actor == job.q.actor: actor += 1
		bytes += charge.bytes + int(_bundle.limits.answer)
	for other_key in current.values():
		var row: Dictionary = jobs[other_key]
		if row.state in FINAL: continue
		count += 1
		if row.grant.side == job.grant.side: side += 1
		if row.q.actor == job.q.actor: actor += 1
		bytes += row.bytes + int(_bundle.limits.answer)
	var limits: Dictionary = _bundle.limits
	if count > limits.queue or side > limits.side or actor > limits.subject: return "queue_full"
	if bytes > limits.lease: return "queue_memory"
	return ""

func close_job(job: Dictionary, reason: String) -> void:
	if job.state in FINAL: return
	if job.has("purpose"):
		_optional.erase(job.q.operation)
		if not job.get("settled",false) and not job.get("revoked",false) and reason!="rejected":
			if job.get("close_prior",false): materials.finish_prior(job)
			else: materials.finish(job,{"reason":reason})
	_entry.get_ref().dropped(job.key)
	if current.get(job.thread) == job.key: current.erase(job.thread)
	if job.kind == "plan" and (job.segment > 0 or job.state in ["inflight","writing"]):
		_entry.get_ref().forget(job.attempt)
	# Keep only the ordering and idempotency facts. Permission to keep a
	# restricted history is decided separately, never implied by submitting.
	var q: Dictionary = job.q
	job.q = {"generation":q.generation,"turn":q.turn,"deadline":q.deadline,"package":q.package}
	if job.has("purpose"): job.q.operation = q.operation
	job.state = reason
	job.ended = now
	job.answer = {}
	job.noticed = false
	if not job.has("purpose") and reason in ["lost","expired","superseded"]:
		if job.has("delivery"): job.prior_delivery = job.delivery
		job.delivery = Id.identity()
		notify(job)

func withdraw(request: Dictionary, owner: String) -> Dictionary:
	if not _active(): return {"status":"unavailable"}
	var row := _locate(request,owner)
	if row.is_empty(): return {"status":"forbidden"}
	if row.state in FINAL: return {"status":"ended"}
	var permit := _approve(owner,row.q,"withdraw")
	if permit.is_empty(): return {"status":"forbidden"}
	if row.grant.retain and not permit.retain:
		row.grant.retain=false
		_entry.get_ref()._timeline.restrict(row)
	close_job(row,"withdrawn")
	return {"status":"withdrawn"}

func _locate(data: Dictionary, owner: String) -> Dictionary:
	if not data.has_all(["key","ref"]) or not data.key is String or not data.ref is String: return {}
	var job: Dictionary = jobs.get(data.key,{})
	if job.get("owner") != owner or job.get("ref") != data.ref: return {}
	return job

func reply(action: String, data: Dictionary, owner: String) -> Dictionary:
	if not _active() or owner not in OWNERS.values(): return {"status":"unavailable"}
	if action == "bind":
		if not data.get("notify") is Callable or not data.notify.is_valid(): return {"status":"invalid_receiver"}
		_notify[owner] = data.notify
		for job in jobs.values():
			if job.owner == owner and not job.noticed: notify(job)
		return {"status":"bound"}
	var job := _locate(data,owner)
	if job.is_empty(): return {"status":"forbidden"}
	if action not in ["take","confirm"]: return {"status":"invalid_request"}
	if job.state != "ready": return {"status":job.state}
	if job.get("lost_on_resume",false): return {"status":"lost"}
	if data.get("delivery") != job.delivery or data.get("attempt") != job.attempt: return {"status":"obsolete"}
	if _context(job,action).is_empty():
		close_job(job,"lost")
		return {"status":"lost"}
	if action == "take":
		job.received = true
		job.taken_at = now
		if not job.has("answer_digest"): job.answer_digest = delivery_digest(job)
		return {"status":"ok","answer":job.answer.duplicate(true),"answer_digest":job.answer_digest}
	if not job.received: return {"status":"invalid_request"}
	var handoff = data.get("handoff")
	if not Protocol._text(handoff) or not _has_handoff(job,handoff):
		return {"status":"handoff_required"}
	if job.state!="ready" or job.delivery!=data.delivery: return {"status":"obsolete"}
	job.handoff = handoff
	job.confirmed_at = now
	if job.answer.get("intent",{}).get("kind")=="tool": job.tool = _digest(job.answer.intent)
	close_job(job,"confirmed")
	return {"status":"confirmed"}

static func delivery_digest(job: Dictionary) -> String:
	return _digest([job.key,job.ref,job.attempt,job.delivery,job.digest,job.answer])

func _has_handoff(job: Dictionary, handoff: String) -> bool:
	var entry = _entry.get_ref()
	var receipt := {"run":entry.run,"branch":entry.branch,"operation":"handoff","key":job.key,
		"ref":job.ref,"attempt":job.attempt,"delivery":job.delivery,"handoff":handoff}
	var proof = entry.approvals[job.owner].call(receipt.duplicate(true))
	receipt.answer_digest = job.answer_digest
	return proof is Dictionary and proof==receipt

func notify(job: Dictionary) -> void:
	if job.has("purpose") or not _entry.get_ref().accepting(): return
	if job.get("lost_on_resume",false) and job.state not in FINAL: return
	if job.state not in ["ready","lost","expired","superseded"] or job.noticed or not _bound(job.owner) or not _active(): return
	if job.state == "ready" and _context(job,"notify").is_empty():
		close_job(job,"lost")
		return
	job.noticed = true
	var address := {"key":job.key,"ref":job.ref,"attempt":job.attempt,"delivery":job.delivery}
	var state: String = job.state
	address.status = state
	var accepted = _notify[job.owner].call(address)
	if accepted != true and job.state == state: job.noticed = false

func preparation(job: Dictionary) -> Dictionary:
	if job.kind!="choose" or job.has("purpose") or job.segment!=0 or job.state!="queued" or job.q.has("request_digest"): return {}
	var view := _context(job,"prepare")
	if view.is_empty(): return {}
	var prompt := _payload(job,view)
	return {"input":prompt,"binding":binding(job,prompt)}

func binding(job: Dictionary, prompt: Dictionary) -> String:
	# The byte order of the actual JSON is significant, including object order.
	return JSON.stringify([job.run,job.branch,job.key,job.attempt,job.grant.version,
		job.scope,job.digest,_bundle.version,prompt],"",false,true).sha256_text()

func material(job: Dictionary, index: int) -> Dictionary:
	if job.q.has("request_digest"): return {}
	var view := _context(job,"dispatch")
	if view.is_empty(): return {}
	var row := {"attempt":job.attempt,"segment":job.segment,"row":index}
	if job.segment == 0: row.input = _payload(job,view)
	return row

func deliver(job: Dictionary, event: Dictionary) -> void:
	if job.state != "inflight" or job.attempt != event.get("attempt") or job.segment != event.get("segment"): return
	if _context(job,"return").is_empty():
		close_job(job,"lost")
		return
	if event.status=="complete" and not materials.used(job):
		event = {"status":"failed","reason":"missing_input_receipt"}
	if event.status == "segment":
		job.segment += 1
		job.queued_at = now
		job.state = "queued"
		return
	if job.has("purpose"):
		job.settled = true
		job.adopted = materials.finish(job,event)
		close_job(job,"confirmed" if job.adopted else "rejected")
		return
	if event.status == "complete":
		job.answer = event.sealed if event.has("sealed") else Protocol.parse(job.kind,event,job.q)
	else:
		job.answer = {"status":event.get("reason","invalid_result")}
	job.delivery = Id.identity()
	job.state = "ready"
	notify(job)

func close() -> void:
	_notify.clear()
	_optional.clear()
	jobs.clear()
	current.clear()
	_latest.clear()


func _payload(job: Dictionary, view: Dictionary) -> Dictionary:
	match job.get("purpose",""):
		"process": return {"operation":"process","context":{"kind":job.q.guard.processing,"source":job.q.source}}
		"organize": return {"operation":"organize","context":{"question":view.question,"items":view.items}}
	return Protocol.payload(job.q,view)

func revoke_operation(operation: String, status := "revoked") -> void:
	if not _optional.has(operation): return
	var job: Dictionary = jobs[_optional[operation]]
	job.revoked = true
	job.conclusion = status
	close_job(job,"lost")

func device_event(action: String, guard: Dictionary) -> String:
	if not _entry.get_ref().accepting():
		deferred_device = true
		return "deferred"
	if action=="withdraw":
		revoke_operation(guard.process)
		return "withdrawn"
	if action!="ready": return "unavailable"
	var offered: Dictionary = materials.device(guard,"take")
	if offered.is_empty(): return "obsolete"
	var source: Dictionary = offered.page
	var result := "unavailable"
	if source.get("local_only")==true and source.get("source") is String and source.source!="" and source.generation_key==guard.generation and source.version==guard.version and source.part==guard.part:
		var q := {"guard":guard,"operation":guard.process,"source":source.source,"actor":guard.actor,"term":guard.term,
			"package":guard.process,"generation":0,"turn":0,"deadline":{}}
		var grant := {"side":"device","until":guard.until,"retain":false}
		result = _queue_optional("B1","process",q,grant)
	if not materials.confirm(offered):
		revoke_operation(guard.process)
		return "unconfirmed"
	if result=="queued":
		var job: Dictionary = jobs[_optional[guard.process]]
		job.cursor = offered.next
		job.identity = _digest(guard)
	return result

func organize(request: Dictionary, owner: String) -> Dictionary:
	if not _active() or owner not in ["C1","C3"] or not Protocol._fields(request,["actor","term","post","purpose","work","generation","turn","package","version","operation","deadline"]):
		return {"status":"invalid_request"}
	var q := request.duplicate(true)
	for field in ["actor","purpose","work","package","operation"]:
		if not Protocol._text(q[field]): return {"status":"invalid_request"}
	for field in ["term","generation","turn","version"]:
		if not q[field] is int or q[field]<0: return {"status":"invalid_request"}
	if not q.post is String or q.turn!=0 or not q.deadline is Dictionary or not q.deadline.is_empty(): return {"status":"invalid_request"}
	var grant := _approve(owner,q,"organize")
	if grant.is_empty(): return {"status":"forbidden"}
	return {"status":_queue_optional(owner,"organize",q,grant),"operation":q.operation}

func _queue_optional(owner: String, purpose: String, q: Dictionary, grant: Dictionary) -> String:
	var entry = _entry.get_ref()
	var key := JSON.stringify([owner,purpose,q.operation])
	if jobs.has(key):
		var old: Dictionary = jobs[key]
		return old.state if old.digest==_digest(q) and old.grant==grant else "conflict"
	var job := {"owner":owner,"kind":"plan","purpose":purpose,"grant":grant,"thread":key,"key":key,"q":q,
		"ref":Id.identity(),"state":"queued","attempt":Id.identity(),"segment":0,"entered":now,
		"run":entry.run,"branch":entry.branch,"answer":{},"noticed":false,"received":false,"digest":_digest(q)}
	if purpose=="organize":
		var scope: Dictionary = materials.memory(job,"material_scope")
		if scope.get("status")!="current" or scope.get("phase")!="queued" or scope.get("version")!=q.version: return "invalid_material"
		var claim: Dictionary = materials.memory(job,"organize")
		if claim.get("status")!="claimed": return "unclaimed"
		job.claim = claim.claim
		job.claim_run = job.run
		job.claim_history = []
		job.claim_actor = q.actor
		job.claim_version = q.version
		job.claimed_at = claim.at
		job.claim_until = claim.until
	var view := _context(job,"submit")
	var reason := ""
	if view.is_empty(): reason = "invalid_material"
	else:
		job.until = mini(grant.until,view.until)
		job.bytes = JSON.stringify(_payload(job,view),"",false,true).to_utf8_buffer().size()+var_to_bytes(q).size()
		if job.bytes > int(_bundle.limits.frame_bytes)-1024: reason = "frame_limit"
		elif not entry.spare(job.bytes): reason = "no_capacity"
	if reason!="" and purpose!="organize": return reason
	sequence += 1
	job.order = sequence
	jobs[key] = job
	current[key] = key
	_optional[q.operation] = key
	if reason=="": reason = _admit(job)
	if reason=="": reason = entry.admission(job)
	if reason!="":
		if purpose=="organize": materials.finish(job,{"reason":reason})
		close_job(job,"rejected")
		return reason
	return "queued"

func review_active() -> void:
	for key in current.values():
		var job: Dictionary = jobs[key]
		if job.state in FINAL: continue
		if not job.get("lost_on_resume",false) and _context(job,"recheck").is_empty(): close_job(job,"lost")

static func permits_result(kind: String, scope: Dictionary) -> bool:
	return scope.get("continuity")==true and (kind=="choose" or scope.get("text_result")==true)

static func detail(job: Dictionary) -> bool:
	return not job.has("purpose") and job.grant.get("retain")==true and job.get("scope",{}).get("retain")==true

static func keep_progress(job: Dictionary) -> bool:
	if job.state in FINAL: return false
	if job.has("purpose"):
		return job.purpose=="organize" and job.grant.get("retain")==true and job.get("scope",{}).get("order_allowed")==true
	return job.grant.get("continuity")==true and permits_result(job.kind,job.get("scope",{}))

func restart_attempt(job: Dictionary) -> void:
	job.queued_at = now
	job.prior_attempt = job.attempt
	job.attempt = Id.identity()
	job.segment = 0
	job.state = "queued"
	job.rebuild = false
	for k in ["input","full","input_receipt","dispatched","failure","prepared_attempt","length","segment_sent","unissued_closed"]: job.erase(k)
