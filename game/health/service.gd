extends RefCounted
## H4. The only mutable body is the E2 fact. The queue stores deadlines,
## the receipts store attribution. Neither is a second health store.
const Body = preload("body.gd")
const Contact = preload("../spatial/body_contact.gd")
var _port
var _book
var _kit
var _receipt: Callable
var _joint := {}
var joint: Callable
var _protection: Callable
var _since := 0
var _due := {}
# Derived alarms only. A save needs no second body or timer ledger.
var _rear_due := {}

func _rear_alarm(id: String, at: int) -> bool:
	var last: Dictionary = _port.last_present(id,["injuries"])
	if not last.has("departure") or not last.facts.has("injuries"): return false
	var profile: Dictionary = _kit.bodies.get(_book.bindings[id],{})
	if profile.is_empty() or last.facts.injuries.profile!=_book.bindings[id]: return false
	var state := Body.after_handoff(last,profile,at)
	var edge := Body.deadline(state,profile)
	if edge<0: _rear_due.erase(id)
	else: _rear_due[id] = edge
	return true

var _pending := {}
var _shares := {}
var _history := []
var _closed := false

func install(book, port, receipt_check: Callable, protection: Callable, queue) -> String:
	_protection = protection
	_book = book
	_port = port
	_receipt = receipt_check
	_kit = book.medical
	for id in book.actors:
		var current: Dictionary = port.read(id,["injuries","body_limits"])
		if current.status=="retired":
			if not _rear_alarm(id,port.cursor().at): return "missing_handoff/"+id
			continue
		if current.status=="absent":
			if not book.expected.call(id):
				return "unbound_attendance"
			continue
		var row: Dictionary = current.get("facts",{})
		var state: Dictionary = row.get("injuries",{})
		if state.get("version")!=_kit.version or state.get("profile")!=book.bindings[id] or not _kit.bodies.has(state.get("profile")) or state.get("at",-1)>port.cursor().at:
			return "inconsistent_body/"+id
		var rules: Dictionary = _kit.bodies[state.profile]
		var limits := Body.limits(state,rules)
		if row.get("body_limits")!={"physical":limits}:
			return "inconsistent_functions/"+id
		_due[id] = limits.review
	_since = port.cursor().seq
	queue.before_observation(self)
	return ""

var _deferred_layer := -1

func next_at() -> int:
	if _deferred_layer>=0: return _deferred_layer
	var edge := -1
	for at in _due.values()+_rear_due.values():
		if at>=0 and (edge<0 or at<edge):
			edge = at
	return edge

var layer_status: Callable

func collect_due(cut: Dictionary) -> Dictionary:
	if layer_status.call(cut,"receive")!="ready":
		_deferred_layer = cut.at
		return {}
	_deferred_layer = -1
	var due := {}
	var roster: Dictionary = _port.attendance_changes(_since)
	if roster.has("error"):
		return roster
	for id in roster.changes:
		if not roster.changes[id]:
			_due.erase(id)
			if not _rear_alarm(id,cut.at): return {"error":"missing_handoff/"+id}
		else:
			var current: Dictionary = _port.read(id,["body_limits"])
			if current.status!="present" or not current.facts.has("body_limits"):
				return {"error":"missing_deployment/"+id}
			_due[id] = current.facts.body_limits.physical.review
	_since = roster.seq
	for id in _rear_due.keys():
		if _rear_due[id]<=cut.at and not _rear_alarm(id,cut.at): return {"error":"lost_handoff/"+id}
	for id in _due:
		if _due[id]>=0 and _due[id]<=cut.at:
			due[id] = []
		if not due.has(id):
			var body: Dictionary = _port.read(id,["injuries"],cut).get("facts",{}).get("injuries",{})
			var change := _update_protection(id,body,cut)
			if change.has("error"): return change
			if change.changed: due[id] = []
	for notice in _port.inbox():
		due.get_or_add(notice.subject,[]).append(notice)
	_pending.clear()
	var result := {"groups":[]}
	for id in due:
		if _held(id): continue
		var proposal := _combine(id,due[id],cut)
		if proposal.has("error"):
			result.error = proposal.error
			continue
		_pending[proposal.group] = proposal
		result.groups.append(proposal.group)
		result.again = true
	return result

# Plan all coverage from the delivered cut before applying any injury.
# External posture only. Diagnoses, cause and prognosis stay in H4.
static func outward(row: Dictionary) -> Array:
	var signs := []
	for limit in row.get("body_limits",{}).values():
		if not limit.get("sensory",{}).get("conscious",true):
			signs.append("fallen")
			break
	return signs

func expected(actor: String) -> bool:
	return _book.expected.call(actor)

# E2 releases rejected reservations. E5 retains a published handle through
# the last receipt, even when the medical owner needs to retry.
func _release_unissued() -> void:
	for id in _joint.keys():
		if _joint[id].token.get_ref()==null: _joint.erase(id)

func settled() -> bool:
	_release_unissued()
	return _joint.is_empty() and _pending.is_empty()

func _held(actor: String) -> bool:
	for pending in _joint.values():
		if pending.people.has(actor): return true
	return false

static func _body_wave(cut: Dictionary) -> String:
	return "H4/"+str(cut.seq+1)

# A second delivery may confirm a closed group, never a later wound.
func _accept_group(cut: Dictionary,batch: Dictionary) -> bool:
	if not batch.get("handle") is RefCounted or not batch.get("actors") is Array or not batch.get("effect") is Array: return false
	var handle = batch.handle
	var pending: Dictionary = _joint.get(handle.get_instance_id(),{})
	var keys := {}
	if not pending.is_empty():
		if pending.token.get_ref()!=handle or pending.cut!=cut: return false
		for actor in pending.people:
			keys[actor] = pending.people[actor].group.key
	else:
		for record in _history:
			if record.effect!=batch.effect: continue
			if record.body.at!=cut.at or keys.has(record.subject): return false
			keys[record.subject] = preload("../world/proposal.gd").identifier(_body_wave(cut),record.subject,"body","")
	if keys.is_empty() or keys.size()!=batch.actors.size(): return false
	for actor in keys:
		if actor not in batch.actors: return false
	if _receipt.call(handle,cut,batch.effect,keys)!="matched": return false
	if not pending.is_empty():
		for work in pending.people.values(): _commit(work,batch.effect)
		_joint.erase(handle.get_instance_id())
	return true

func protection_batch(operation: String, cut: Dictionary, batch: Dictionary) -> Dictionary:
	if _closed: return {"error":"closed_body"}
	if operation=="accept":
		return {} if _accept_group(cut,batch) else {"error":"unconfirmed_protection"}
	if _port.cursor()!=cut: return {"error":"stale_body_batch"}
	if operation=="demand":
		_release_unissued()
		var incoming := {}
		for letter in _port.inbox():
			if letter.data.type=="impact": incoming.get_or_add(letter.subject,[]).append(letter)
		var requests := {}
		for actor in incoming:
			var profile: Dictionary = _kit.bodies[_book.bindings[actor]]
			var result := _contacts(actor,incoming[actor],profile,cut)
			if result.has("error"): return result
			requests[actor] = result.demands
		return {"actors":requests}
	if operation!="include": return {"error":"invalid_body_batch"}
	if not batch.get("handle") is RefCounted or _joint.has(batch.handle.get_instance_id()) or batch.actors.is_empty():
		return {"error":"wrong_body_wave"}
	var grouped := {}
	for notice in _port.inbox():
		if batch.actors.has(notice.subject): grouped.get_or_add(notice.subject,[]).append(notice)
	var people := {}
	for actor in batch.actors:
		if _held(actor) or not grouped.has(actor): return {"error":"wrong_body_wave"}
		var proposal := _combine(actor,grouped[actor],cut,batch.actors[actor])
		if proposal.has("error"): return proposal
		if joint.call(cut,batch.handle,proposal.group)==null: return {"error":"incomplete_body_group"}
		people[actor] = proposal
	_joint[batch.handle.get_instance_id()] = {"token":weakref(batch.handle),"cut":cut.duplicate(),"people":people}
	return {}

func _contacts(id: String, notices: Array, profile: Dictionary, cut: Dictionary) -> Dictionary:
	var demands := {}
	var inputs := {}
	for letter in notices:
		var proof: Dictionary = _port.delivered(letter.id)
		if proof.get("letter")!=letter or letter.at!=cut.at:
			return {"error":"missing_delivery/"+id}
		var data: Dictionary = letter.data
		if data.type!="impact":
			continue
		var basis: Dictionary = data.basis
		if basis.has("processed") or not basis.get("normal") is Vector3 or basis.get("work",-1)<0:
			return {"error":"invalid_contact"}
		var key := _key(id,letter)
		if inputs.has(key) and inputs[key]!=data:
			return {"error":"conflicting_share"}
		inputs[key] = data
		if _shares.has(key) or demands.has(key):
			continue
		var weights := {}
		if letter.from=="H5":
			if not profile.zones.has(data.zone) or basis.zone!=data.zone: return {"error":"coverage_changed"}
			weights[data.zone] = 1.0
		else:
			weights = Contact.coverage(_port,id,proof.cut,basis,profile)
		if letter.from=="H3" and data.has("zone"):
			if not weights.has(data.zone): return {"error":"coverage_changed"}
			weights = {data.zone:1.0}
		if weights.is_empty():
			return {"error":"unmapped_contact/"+id}
		var portions := {}
		for zone in weights:
			portions[zone] = weights[zone]*basis.work
		demands[key] = {"incident":data.get("incident",[letter.from,letter.at,id,basis,letter.branch]),"cut":proof.cut,"point":basis.point,"portions":portions,"coverage":data.get("coverage",{})}
	return {"demands":demands}

func _key(actor: String, message: Dictionary) -> String:
	var input: Dictionary = message.data
	return JSON.stringify([actor,input.get("allocation",message.effect),input.get("share",message.branch)])

static func _portions(zones: Dictionary,rule: Dictionary) -> Dictionary:
	if not rule.zones.has_all(zones.keys()): return {}
	return preload("../world/load_sources.gd").fractions(zones)

static func _amounts(weights: Dictionary,load: float) -> Dictionary:
	var loads := {}
	for zone in weights: loads[zone] = weights[zone]*load
	return loads

func direct_match(proof: Dictionary,active: Dictionary) -> bool:
	if active.size()!=proof.rows.size(): return false
	for label in proof.rows:
		var recipients: Dictionary = active.get(label,{})
		if recipients.size()!=proof.rows[label].size(): return false
		for actor in proof.rows[label]:
			if not recipients.has(actor) or not _book.bindings.has(actor): return false
			var segment: Dictionary = recipients[actor]
			var hit: Dictionary = proof.rows[label][actor]
			var key := _key(actor,{"data":{},"effect":hit.effect,"branch":hit.branch})
			var reply: Dictionary = _shares.get(key,{})
			if segment.get("source")!=key or reply.get("owner")!="H5" or reply.response.get("status")!="loaded": return false
			if reply.get("input")!=hit.input: return false
			if reply.source!={"corrects":"","effect":hit.effect,"root":hit.root,"branch":hit.branch,"at":hit.since,"share":key}: return false
			if hit.since!=segment.since or hit.medium!=segment.medium: return false
			var rule: Dictionary = _kit.bodies[_book.bindings[actor]]
			var weights := _portions(hit.zones,rule)
			if weights.is_empty() or (hit.medium!="pressure")!=segment.has("unprotected"): return false
			if _amounts(weights,hit.load)!=segment.get("unprotected",segment.loads): return false
	return true

func _physical(id: String, state: Dictionary, rule: Dictionary, message: Dictionary, basis: Dictionary, responses: Dictionary, key: String) -> Dictionary:
	var input: Dictionary = message.data
	var hit: Dictionary = input.get("basis",{})
	if input.type in ["lost_support","support_failed","acquisition_lost"]:
		return {"status":"control"}
	if input.type=="pressure":
		var last: Dictionary = state.pressure.get(hit.part,{})
		if hit.change in ["change","end"] and last.get("since")!=hit.from:
			return {"error":"pressure_gap"}
		if hit.change=="end":
			state.pressure.erase(hit.part)
			return {"status":"released"}
		var weights := {}
		if message.from in ["H3","H5"] and not hit.get("zones",{}).is_empty():
			weights = _portions(hit.zones,rule)
		else:
			weights = Contact.coverage(_port,id,basis,hit,rule)
		if weights.is_empty():
			return {"error":"unmapped_contact/"+id}
		var loads := _amounts(weights,hit.load)
		state.pressure[hit.part] = {"since":message.at,"loads":loads,"source":key,"medium":hit.get("medium","pressure")}
		if message.from in ["H3","H5"] and hit.get("medium","pressure")!="pressure":
			state.pressure[hit.part].unprotected = loads.duplicate()
		return {"status":"loaded"}
	if not responses.has(key):
		return {"error":"unallocated_input"}
	var applied: Dictionary = responses[key]
	var local := Body.hit(state,rule,applied.portions,key)
	var residual := 0.0
	if hit.get("exit") is Vector3 and local.remaining>0 and input.has("parent"):
		residual = preload("../world/measure.gd").transferable(local.remaining,input.quantum) if message.from=="H5" else local.remaining
	return {"status":"contact" if local.used>0 else "absorbed","used":local.used+applied.used,
		"processed":applied.processed,"remaining":residual,
		"stopped":local.remaining-residual,"exit":hit.exit if residual>0 else null,"areas":local.affected.keys()}

func _update_protection(id: String,state: Dictionary,cut: Dictionary) -> Dictionary:
	var changed := false
	for pressure in state.get("pressure",{}).values():
		if not pressure.has("unprotected"): continue
		var effective: Dictionary = _protection.call(id,pressure.medium,pressure.unprotected,cut)
		if effective.has("error"): return effective
		if effective.loads==pressure.loads: continue
		changed = true
		pressure.loads = effective.loads
	return {"changed":changed}

func _combine(id: String, notices: Array, cut: Dictionary, protection = null) -> Dictionary:
	var draft = _port.begin(_body_wave(cut),id,"body",cut)
	var row: Dictionary = draft.read(id,["injuries","body_limits"])
	if not row.has("injuries"):
		return {"error":"missing_body/"+id}
	var state: Dictionary = row.injuries.duplicate(true)
	var profile: Dictionary = _kit.bodies[state.profile]
	var prior: Dictionary = row.body_limits.physical
	var previous_load := Body.exposure(state,profile)
	Body.advance(state,profile,cut.at)
	var responses := {}
	if protection==null:
		var contacts := _contacts(id,notices,profile,cut)
		if contacts.has("error"): return contacts
		for key in contacts.demands:
			responses[key] = {"used":0.0,"processed":[],"portions":contacts.demands[key].portions}
	else:
		responses = protection
	var issues := {}
	var results := {}
	var causes := []
	var aid := []
	var areas := []
	var reports := []
	var amended := []
	for notice in notices:
		var evidence: Dictionary = _port.delivered(notice.id)
		if evidence.is_empty() or evidence.letter!=notice or notice.at!=cut.at:
			return {"error":"missing_delivery/"+id}
		var source: Dictionary = notice.data
		if source.get("corrects","")!="":
			amended.append(source.corrects)
		var key := _key(id,notice)
		var reply: Dictionary = results.get(key,_shares.get(key,{}))
		if not reply.is_empty():
			if reply.input!=source or reply.owner!=notice.from:
				return {"error":"conflicting_share"}
		else:
			var local := {}
			if notice.from=="H4" and source.type=="care":
				aid.append(source)
				local = {"status":"achieved"}
			else:
				local = _physical(id,state,profile,notice,evidence.cut,responses,key)
			if local.has("error"):
				return local
			if local.get("remaining",0)>0:
				issues[key] = {"amount":local.remaining,"unit":source.unit,"kind":source.kind,"until":source.until,"exit":local.exit,"delegate":notice.from}
				if notice.from in ["H3","H5"]: issues[key].residual = {"key":source.allocation,"share":source.share}
				local.slot = key
			if source.has("parent"):
				local.merge({"share":source.share,"at":cut.at,"point":source.basis.point,"unit":source.unit,"version":state.revision})
			areas.append_array(local.get("areas",[]))
			local.erase("areas")
			var link := {"corrects":source.get("corrects",""),"effect":notice.effect,"root":notice.root,"branch":notice.branch,"at":notice.at,"share":key}
			causes.append(link)
			results[key] = {"owner":notice.from,"source":link,"input":source,"response":local}
		draft.acknowledge(notice.id)
		draft.cause(notice.seq)
	var updated := _update_protection(id,state,cut)
	if updated.has("error"): return updated
	var current_load := Body.exposure(state,profile)
	for zone in current_load:
		if current_load[zone]>previous_load.get(zone,0.0): areas.append(zone)
	for action in aid:
		var step: Dictionary = _kit.methods[action.method].steps[action.index]
		Body.care(state,action,{"op":"release"} if action.get("release",false) else step,cut.at)
		reports.append({"action":action.action,"op":"release" if action.get("release",false) else step.op,"team":action.team})
	Body.finish(state,profile)
	var limits := Body.limits(state,profile)
	state.revision += 1
	if not causes.is_empty():
		state.last = causes
	draft.set_fact(id,"injuries",state)
	draft.set_entry(id,"body_limits","physical",limits)
	draft.record = {"revision":state.revision,"at":cut.at,"sources":causes,"prior":row.injuries.revision,
		"from":row.injuries.at,"outcome":reports,
		"fatal":limits.sensory.dead and not prior.sensory.dead,
		"incapacitated":prior.sensory.conscious and not limits.sensory.conscious and not limits.sensory.dead}
	draft.record.issues = issues
	if protection!=null: draft.record.protection = protection.duplicate(true)
	var changed_parts: bool = profile.get("exclusive",{}).keys().any(func(fn):return Body.options(row.injuries,profile,fn)!=Body.options(state,profile,fn))
	if not amended.is_empty() or changed_parts or limits.blocks!=prior.blocks or limits.sensory.dead!=prior.sensory.dead or limits.sensory.conscious!=prior.sensory.conscious:
		for role in ["C2","D1","D3","D4"]:
			var publication := {"corrects":amended,"type":"capacity","revision":state.revision,"at":cut.at,
				"dead":state.dead,"able":limits.sensory.conscious}
			if role in ["C2","D1"]:
				publication.blocks = limits.blocks
			draft.deliver(role,publication)
	for report in reports:
		for role in ["D3","D4"]:
			draft.deliver(role,{"type":"assistance","step":report,"revision":state.revision,"at":cut.at})
	_stimuli(draft,state,profile,prior,limits,areas)
	return {"group":draft,"subject":id,"due":limits.review,"results":results,"record":draft.record}

func _stimuli(draft, state: Dictionary, profile: Dictionary, prior: Dictionary, limits: Dictionary, areas: Array) -> void:
	if not areas.is_empty():
		var unique := {}
		for key in areas: unique[key] = true
		var ordered := unique.keys()
		ordered.sort()
		for zone in ordered:
			var tissue: Dictionary = profile.zones[zone]
			if tissue.has("sensation"):
				var cue: Dictionary = tissue.sensation.duplicate(true)
				cue.area = zone
				draft.feedback(cue,state.at,zone)
			if not tissue.get("external",{}).is_empty():
				draft.emit_here(tissue.external,state.at,zone)
	if prior.sensory.conscious!=limits.sensory.conscious and profile.has("awareness"):
		draft.emit_here(profile.awareness,state.at)

func _commit(work: Dictionary, effect: Array) -> void:
	for item in work.results.values(): item.response.confirmed = effect.duplicate()
	_shares.merge(work.results)
	_due[work.subject] = work.due
	_history.append({"subject":work.subject,"effect":effect,"body":work.record})

func applied(receipts: Dictionary) -> String:
	var issue := ""
	for draft in receipts:
		var reply: Dictionary = receipts[draft]
		if reply.status not in ["applied","already_applied"]:
			issue = "body/"+reply.status
			continue
		_commit(_pending[draft],reply.effect)
	_pending.clear()
	return issue

func receipt(subject: String, allocation, share, owner: String) -> Dictionary:
	var entry: Dictionary = _shares.get(JSON.stringify([subject,allocation,share]),{})
	if _closed or entry.get("owner")!=owner:
		return {"status":"unknown"}
	return entry.response.duplicate(true)

func care_part(action: Dictionary, index: int, cut: Dictionary, release := false):
	var id: String = action.patient
	var part = _port.begin(action.id,id,"release_care" if release else "care",cut,str(index)+"/"+str(action.revision))
	var state: Dictionary = part.read(id,["injuries"]).get("injuries",{})
	if state.is_empty() or not _kit.bodies[state.profile].zones.has(action.zone):
		return null
	var step: Dictionary = _kit.methods[action.method].steps[index]
	var event := {"type":"care","action":action.id,"index":index,"method":action.method,
		"receiver":action.receiver,"operator":action.operator,"team":action.team,"zone":action.zone,"allocation":action.id,"release":release,"share":[action.revision,index,release]}
	part.require("E3")
	part.deliver("H4",event)
	if step.op=="inspect":
		var profile: Dictionary = _kit.bodies[state.profile]
		Body.advance(state,profile,cut.at)
		return {"part":part,"signs":Body.signs(state,profile,action.zone)}
	return {"part":part}

func capture() -> Dictionary:
	return {"version":5,"withheld":_book.withheld.duplicate(true),"reserves":_book.reserves.duplicate(true),"prior":_book.previous.duplicate(),"actors":_book.actors.duplicate(),
		"due":_due.duplicate(),"shares":_shares.duplicate(true),"history":_history.duplicate(true)}

func restore(saved: Dictionary) -> bool:
	if saved.get("version") not in [3,4,5] or saved.get("actors")!=_book.actors or saved.get("due")!=_due or not saved.get("shares") is Dictionary or not saved.get("history") is Array:
		return false
	_shares = saved.shares.duplicate(true)
	_history = saved.history.duplicate(true)
	return true

func history() -> Dictionary:
	return {"status":"recorded","changes":_history.duplicate(true),"shares":_shares.duplicate(true)}

func attendance(cut: Dictionary) -> Dictionary:
	return _book.attendance.call(_port,cut)

func seal(proof: Dictionary) -> Dictionary:
	if not settled() or not _port.inbox().is_empty():
		return {"error":"unsettled_bodies"}
	return _book.seal.call(_port,proof)

func close() -> void:
	_closed = true
	_joint.clear()
	_pending.clear()
	layer_status = Callable()
	_receipt = Callable()
	joint = Callable()
	_protection = Callable()
	_port.revoke()

# H4.12. G3 gets coverage, E3/H3 only the answer for this action.
func station(actor: String,operation: String,cut: Dictionary) -> Dictionary:
	if _closed or _port.cursor()!=cut: return {"status":"obsolete"}
	var limits: Dictionary = _port.read(actor,["body_limits"],cut).get("facts",{}).get("body_limits",{}).get("physical",{})
	if limits.is_empty(): return {"status":"missing_basis"}
	if not _book.bindings.has(actor): return {"status":"missing_basis"}
	var profile: Dictionary = _kit.bodies[_book.bindings[actor]]
	if operation!="" and not profile.functions.has(operation): return {"status":"missing_basis"}
	var possible: bool = limits.sensory.conscious and operation not in limits.blocks
	return {"status":"ok" if possible else "blocked","until":limits.review}

func occupied(actor: String,cut: Dictionary, reached_pose = null) -> Dictionary:
	if _closed or not _book.bindings.has(actor): return {}
	var pose = _port.read(actor,["pose"],cut).get("facts",{}).get("pose")
	if pose==null: return {}
	return _kit.bodies[_book.bindings[actor]].poses.get(pose if reached_pose==null else reached_pose,{}).duplicate(true)

# Wounds, assistance and confirmed deaths are separate observations.
func consequences(changes: Dictionary) -> Array:
	var result := []
	var previous := {}
	var removed := []
	for actor in changes:
		for item in changes[actor]:
			var prior := _key(actor,{"data":{"allocation":item.allocation,"share":item.share},"effect":[],"branch":""})
			if not _shares.has(prior): continue
			if item.tokens.is_empty(): removed.append({"actor":actor,"effect":item.effect,"at":item.at,"removed":prior})
			for token in item.tokens:
				var next := _key(actor,{"data":{"allocation":item.replacement,"share":token},"effect":[],"branch":""})
				previous.get_or_add(next,[]).append(prior)
	for record in _history:
		var body: Dictionary = record.body
		var roots := []
		var corrected := []
		for source in body.sources:
			if source.get("corrects","")!="": corrected.append(source.corrects)
			for original in previous.get(source.share,[]):
				if original not in corrected: corrected.append(original)
			if source.get("root") is Array and source.root not in roots: roots.append(source.root.duplicate())
		result.append({"actor":record.subject,"effect":record.effect.duplicate(),"at":body.at,"revision":body.revision,
			"sources":body.sources.map(func(link):return link.share),"roots":roots,"corrects":corrected,"aid":body.outcome.duplicate(true),
			"fatal":body.get("fatal",false),"down":body.get("incapacitated",false)})
	return result+removed

# Only alternatives for the named function leave H4. No zone damage or diagnosis.
var recovering_parts := false

func usable_parts(actor: String, function: String, cut: Dictionary, permitted := [], required := false) -> Dictionary:
	if _closed or (_port.cursor()!=cut and not recovering_parts): return {"status":"obsolete"}
	if not _book.bindings.has(actor): return {"status":"absent"}
	var row: Dictionary = _port.read(actor,["injuries","body_limits"],cut).get("facts",{})
	if not row.has("injuries"): return {"status":"absent"}
	var profile: Dictionary = _kit.bodies[_book.bindings[actor]]
	if not profile.functions.has(function): return {"status":"unmapped"}
	if not profile.get("exclusive",{}).has(function) and required: return {"status":"unmapped"}
	var choices := Body.options(row.injuries,profile,function)
	if not permitted.is_empty():
		choices = permitted.filter(func(parts):return parts in choices)

	return {"status":"blocked" if choices.is_empty() else "ok","choices":choices,
		"until":row.body_limits.physical.review,"at":cut.duplicate()}
