extends RefCounted
## H4. The only mutable body is the E2 fact. The queue stores deadlines,
## the receipts store attribution. Neither is a second health store.
const Body = preload("body.gd")
const Contact = preload("../spatial/body_contact.gd")
var _port
var _book
var _kit
var _gear
var _protection: Callable
var _since := 0
var _due := {}
var _pending := {}
var _shares := {}
var _history := []
var _closed := false

func install(book, port, gear, protection: Callable, queue) -> String:
	_protection = protection
	_book = book
	_port = port
	_gear = gear
	_kit = book.medical
	for id in book.actors:
		var current: Dictionary = port.read(id,["injuries","body_limits"])
		if current.status in ["absent","retired"]:
			if current.status=="absent" and not book.expected.call(id):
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

func next_at() -> int:
	var edge := -1
	for at in _due.values():
		if at>=0 and (edge<0 or at<edge):
			edge = at
	return edge

func collect_due(cut: Dictionary) -> Dictionary:
	var due := {}
	var roster: Dictionary = _port.attendance_changes(_since)
	if roster.has("error"):
		return roster
	for id in roster.changes:
		if not roster.changes[id]:
			_due.erase(id)
		else:
			var current: Dictionary = _port.read(id,["body_limits"])
			if current.status!="present" or not current.facts.has("body_limits"):
				return {"error":"missing_deployment/"+id}
			_due[id] = current.facts.body_limits.physical.review
	_since = roster.seq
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

func layer_demands(actor: String, cut: Dictionary) -> Dictionary:
	# The equipment owner receives only per-zone amounts and their evidence.
	var impacts := []
	for letter in _port.inbox():
		if letter.subject==actor and letter.data.type=="impact":
			impacts.append(letter)
	if impacts.is_empty():
		return {"demands":{}}
	var profile: String = _book.bindings[actor]
	return _contacts(actor,impacts,_kit.bodies[profile],cut,true)

func _contacts(id: String, notices: Array, profile: Dictionary, cut: Dictionary, amounts_only := false) -> Dictionary:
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
		var weights := Contact.coverage(_port,id,proof.cut,basis,profile)
		if letter.from=="H3" and data.has("zone"):
			if not weights.has(data.zone): return {"error":"coverage_changed"}
			weights = {data.zone:1.0}
		if weights.is_empty():
			return {"error":"unmapped_contact/"+id}
		var portions := {}
		for zone in weights:
			portions[zone] = weights[zone]*basis.work
		demands[key] = {"cut":proof.cut,"point":basis.point,"portions":portions,"coverage":data.get("coverage",{})}
	return {"demands":demands} if amounts_only else _gear.protect.call(id,demands,cut)

func _key(actor: String, message: Dictionary) -> String:
	var input: Dictionary = message.data
	return JSON.stringify([actor,input.get("allocation",message.effect),input.get("share",message.branch)])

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
		var weights := Contact.coverage(_port,id,basis,hit,rule)
		if message.from=="H3" and not hit.get("zones",{}).is_empty():
			var total := 0.0
			for amount in hit.zones.values(): total += amount
			weights.clear()
			for zone in hit.zones:
				if not rule.zones.has(zone) or total<=0: return {"error":"invalid_exposed_zone"}
				weights[zone] = hit.zones[zone]/total
		if weights.is_empty():
			return {"error":"unmapped_contact/"+id}
		var loads := {}
		for zone in weights:
			loads[zone] = weights[zone]*hit.load
		state.pressure[hit.part] = {"since":message.at,"loads":loads,"source":key,"medium":hit.get("medium","pressure")}
		if message.from=="H3" and hit.get("medium","pressure")!="pressure":
			state.pressure[hit.part].unprotected = loads.duplicate()
		return {"status":"loaded","areas":weights.keys()}
	if not responses.has(key):
		return {"error":"unallocated_input"}
	var applied: Dictionary = responses[key]
	var local := Body.hit(state,rule,applied.portions,key)
	var continued: bool = hit.get("exit") is Vector3 and local.remaining>0 and input.has("parent")
	return {"status":"contact" if local.used>0 else "absorbed","used":local.used+applied.used,
		"processed":applied.processed,"remaining":local.remaining if continued else 0.0,
		"stopped":0.0 if continued else local.remaining,"exit":hit.exit if continued else null,"areas":local.affected.keys()}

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

func _combine(id: String, notices: Array, cut: Dictionary) -> Dictionary:
	var draft = _port.begin("H4/"+str(cut.seq+1),id,"body",cut)
	var row: Dictionary = draft.read(id,["injuries","body_limits"])
	if not row.has("injuries"):
		return {"error":"missing_body/"+id}
	var state: Dictionary = row.injuries.duplicate(true)
	var profile: Dictionary = _kit.bodies[state.profile]
	var prior: Dictionary = row.body_limits.physical
	Body.advance(state,profile,cut.at)
	var armor := _contacts(id,notices,profile,cut)
	if armor.has("error"):
		return armor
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
				local = _physical(id,state,profile,notice,evidence.cut,armor.results,key)
			if local.has("error"):
				return local
			if local.get("remaining",0)>0:
				issues[key] = {"amount":local.remaining,"unit":source.unit,"kind":source.kind,"until":source.until,"exit":local.exit,"delegate":notice.from}
				if notice.from=="H3": issues[key].residual = {"key":source.allocation,"share":source.share}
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
		"from":row.injuries.at,"outcome":reports}
	draft.record.issues = issues
	_gear.apply.call(draft,armor.ledger,cut)
	if not amended.is_empty() or limits.blocks!=prior.blocks or limits.sensory.dead!=prior.sensory.dead or limits.sensory.conscious!=prior.sensory.conscious:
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
		var zone: String = areas.front()
		var tissue: Dictionary = profile.zones[zone]
		if tissue.has("sensation"):
			var cue: Dictionary = tissue.sensation.duplicate(true)
			cue.area = zone
			draft.feedback(cue,state.at)
		var external := {}
		for key in areas:
			external.merge(profile.zones[key].get("external",{}))
		if not external.is_empty():
			draft.emit_here(external,state.at)
	elif prior.sensory.conscious!=limits.sensory.conscious and profile.has("awareness"):
		draft.emit_here(profile.awareness,state.at)

func applied(receipts: Dictionary) -> String:
	var issue := ""
	for draft in receipts:
		var reply: Dictionary = receipts[draft]
		if reply.status!="applied":
			issue = "body/"+reply.status
			continue
		var work: Dictionary = _pending[draft]
		for item in work.results.values():
			item.response.confirmed = reply.effect.duplicate()
		_shares.merge(work.results)
		_due[work.subject] = work.due
		_history.append({"subject":work.subject,"effect":reply.effect,"body":work.record})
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
	return {"version":3,"prior":_book.previous.duplicate(),"actors":_book.actors.duplicate(),
		"due":_due.duplicate(),"shares":_shares.duplicate(true),"history":_history.duplicate(true)}

func restore(saved: Dictionary) -> bool:
	if saved.get("version")!=3 or saved.get("actors")!=_book.actors or saved.get("due")!=_due or not saved.get("shares") is Dictionary or not saved.get("history") is Array:
		return false
	_shares = saved.shares.duplicate(true)
	_history = saved.history.duplicate(true)
	return true

func history() -> Dictionary:
	return {"status":"recorded","changes":_history.duplicate(true),"shares":_shares.duplicate(true)}

func seal(proof: Dictionary) -> Dictionary:
	if not _pending.is_empty() or not _port.inbox().is_empty():
		return {"error":"unsettled_bodies"}
	return _book.seal.call(_port,proof)

func close() -> void:
	_closed = true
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

func occupied(actor: String,cut: Dictionary) -> Dictionary:
	if _closed or not _book.bindings.has(actor): return {}
	var pose = _port.read(actor,["pose"],cut).get("facts",{}).get("pose")
	return _kit.bodies[_book.bindings[actor]].poses.get(pose,{}).duplicate(true)
