extends RefCounted
## H4. The only mutable body is the E2 fact. The queue stores deadlines,
## the receipts store attribution. Neither is a second health store.
const Body = preload("body.gd")
const Contact = preload("../spatial/body_contact.gd")
var _port
var _book
var _kit
var _gear
var _since := 0
var _due := {}
var _pending := {}
var _shares := {}
var _history := []
var _closed := false

func install(book, port, gear, queue) -> String:
	_book = book
	_port = port
	_gear = gear
	_kit = book.medical
	for id in book.actors:
		var current: Dictionary = port.read(id,["injuries","body_limits"])
		if current.status in ["absent","retired"]:
			if current.status=="absent" and not book.expected(id):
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
	return result

func _physical(id: String, state: Dictionary, rule: Dictionary, message: Dictionary, basis: Dictionary, ledger: Dictionary, key: String) -> Dictionary:
	var input: Dictionary = message.data
	var hit: Dictionary = input.get("basis",{})
	if input.type in ["lost_support","support_failed","acquisition_lost"]:
		return {"status":"control"}
	if input.type=="pressure" and input.get("basis",{}).get("change")=="end":
		var last: Dictionary = state.pressure.get(hit.part,{})
		if last.get("since")!=hit.from:
			return {"error":"pressure_gap"}
		state.pressure.erase(hit.part)
		return {"status":"released"}
	var weights := Contact.coverage(_port,id,basis,hit,rule)
	if weights.is_empty():
		return {"error":"unmapped_contact/"+id}
	var portions := {}
	if input.type=="pressure":
		if hit.change=="change" and state.pressure.get(hit.part,{}).get("since")!=hit.from:
			return {"error":"pressure_gap"}
		for zone in weights:
			portions[zone] = weights[zone]*hit.load
		state.pressure[hit.part] = {"since":message.at,"loads":portions,"source":key}
		return {"status":"loaded","areas":weights.keys()}
	if input.type!="impact" or not hit.get("normal") is Vector3 or hit.get("work",-1)<0:
		return {"error":"missing_contact"}
	for zone in weights:
		portions[zone] = hit.work*weights[zone]
	var shield: Dictionary = _gear.layers(id,basis,portions,hit.get("processed",[]),ledger)
	if shield.has("error"):
		return shield
	var local := Body.hit(state,rule,portions,key)
	var exits: bool = hit.get("exit") is Vector3 and local.remaining>0
	return {"status":"absorbed" if local.used==0 else "contact","used":local.used+shield.used,
		"processed":shield.processed,"remaining":local.remaining if exits else 0.0,
		"stopped":0.0 if exits else local.remaining,"exit":hit.exit if exits else null,"areas":local.affected.keys()}

func _combine(id: String, notices: Array, cut: Dictionary) -> Dictionary:
	var draft = _port.begin("H4/"+str(cut.seq+1),id,"body",cut)
	var row: Dictionary = draft.read(id,["injuries","body_limits"])
	if not row.has("injuries"):
		return {"error":"missing_body/"+id}
	var state: Dictionary = row.injuries.duplicate(true)
	var profile: Dictionary = _kit.bodies[state.profile]
	var prior: Dictionary = row.body_limits.physical
	Body.advance(state,profile,cut.at)
	var ledger := {}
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
		var key := JSON.stringify([id,source.get("allocation",notice.effect),source.get("share",notice.branch)])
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
				local = _physical(id,state,profile,notice,evidence.cut,ledger,key)
			if local.has("error"):
				return local
			areas.append_array(local.get("areas",[]))
			local.erase("areas")
			var link := {"corrects":source.get("corrects",""),"effect":notice.effect,"root":notice.root,"branch":notice.branch,"at":notice.at,"share":key}
			causes.append(link)
			results[key] = {"owner":notice.from,"source":link,"input":source,"response":local}
		draft.acknowledge(notice.id)
		draft.cause(notice.seq)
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
	_gear.contribute(draft,ledger,cut)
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
		"receiver":action.plan.get("receiver",""),"team":action.team,"zone":action.zone,"allocation":action.id,"release":release,"share":[action.revision,index,release]}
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

func seal() -> Dictionary:
	if not _pending.is_empty() or not _port.inbox().is_empty():
		return {"error":"unsettled_bodies"}
	return _book.seal(_port)

func close() -> void:
	_closed = true
	_port.revoke()
