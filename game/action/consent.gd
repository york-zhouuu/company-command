extends RefCounted
const Deadlines = preload("../core/deadlines.gd")
## D1 issues a non-transferable input at actor binding. No request may name its
## own signer or carry an "approved" boolean.
const Data = preload("../world/contract.gd")
const Track = preload("../world/trajectory.gd")
var _choices := {}
# A late result may be the first answer from that signer that we ever see.
# Keep the serial through the appointment, even after a shorter choice expires.
var _versions := {}
var _expiry := -1
var _attending: Callable
const FieldChoice = preload("interaction_choice.gd")
var personal_basis: Callable
var path_for: Callable
var route_for: Callable
var exit_for: Callable
var _term_for: Callable
var _votes := {}
var _delegations := {}
var _facts
var _active: Callable

func _init(port, active: Callable, attending: Callable, term_for: Callable) -> void:
	_term_for = term_for
	_attending = attending
	_facts = port
	_active = active

func reservation_authority() -> Dictionary:
	return {"tool_current":tool_current,"field_terms":locate,"field_cost":field_cost,"transferable":transferable,"allocation":allocation,"submission":submission,"adopt_submission":adopt_submission,"contribute":contribute,"agreement":agreement,"authorized_scope":authorized_scope,
		"joint_until":joint_until,"release_motion":release_motion,
		"seat_budget":seat_budget,"step":step,"term":_term,"wait_version":_wait_version}

func bind_decisions(proof: Dictionary, role: String, changed: Callable, wait: Callable) -> Dictionary:
	if role not in ["C1","C3"] or not Data.plain(proof):
		return {}
	var grant: Dictionary = _attending.call(proof,role)
	if grant.is_empty():
		return {}
	var signer := {"actor":grant.actor,"term":grant.term,"until":grant.until,"role":role,"proof":proof.duplicate(true)}
	var transfer := func(slot: String, reference: String, holder: String, recipient: String, agree: bool, revision: int, request := {}):
		return _respond(slot,reference,holder,recipient,agree,revision,signer,request)
	return {"transfer":transfer,"reserve":_reserve.bind(signer),"delegate":_delegate.bind(signer),"motion":_choose.bind(signer),
		"wait_here":_wait_here.bind(signer,wait)}

func _term(actor: String) -> int:
	return _term_for.call(actor).get("term",0)

func _wait_version(actor: String, action: String, vote: Dictionary) -> bool:
	return _matches_version("wait",action,actor,vote) and vote.until > 0 and _versions[_version_key("wait",action,actor)].get("wait_until") == vote.until

func _wait_here(action: String, revision: int, until: int, signer: Dictionary, wait: Callable) -> String:
	if not _current(signer) or not _facts.accepting_input() or action.is_empty() or until < 0 or until >= signer.until:
		return "unavailable"
	if not _newer("wait",action,signer,revision):
		return "obsolete"
	var vote := {"revision":revision,"term":signer.term,"until":until}
	var status: String = wait.call(signer.actor,action,vote)
	if status in ["scheduled","cancelled"]:
		var serial := _remember("wait",action,signer,revision)
		serial.wait_until = until
	return status

func _current(signer: Dictionary) -> bool:
	if not _active.call() or not Deadlines.before(_facts.cursor().at,signer.until):
		return false
	var current: Dictionary = _attending.call(signer.proof,signer.role)
	if current.get("actor") != signer.actor or current.get("term") != signer.term:
		return false
	signer.until = mini(signer.until,current.until)
	signer.known = current.known
	return true

static func _version_key(kind: String, id: String, actor: String) -> String:
	return JSON.stringify([kind,id,actor])

func _newer(kind: String, id: String, signer: Dictionary, revision: int) -> bool:
	var last: Dictionary = _versions.get(_version_key(kind,id,signer.actor),{})
	return revision >= 0 and (last.get("term") != signer.term or revision > last.revision)

func _record(kind: String, id: String, signer: Dictionary, revision: int) -> bool:
	if not _newer(kind,id,signer,revision):
		return false
	_remember(kind,id,signer,revision)
	return true

func _remember(kind: String, id: String, signer: Dictionary, revision: int) -> Dictionary:
	var key := _version_key(kind,id,signer.actor)
	var end: int = _term_for.call(signer.actor).get("until",9223372036854775807) - 1
	_versions[key] = {"term":signer.term,"until":end,"revision":revision}
	_note_expiry(end)
	return _versions[key]

# A name identifies the actor's request. Only E2 can issue the actual grant.
func _reserve(id: String, revision: int, intent: Dictionary, choice: Dictionary, signer: Dictionary) -> String:
	if id.is_empty() or not _current(signer): return "unavailable"
	var address := "reserve/"+JSON.stringify([signer.actor,signer.term,id])
	if intent.is_empty():
		var last: Dictionary = _versions.get(_version_key("action",address,signer.actor),{})
		if last.get("term")==signer.term and last.revision>=revision:
			if last.revision!=revision: return "obsolete"
			return last.reply if last.get("request")==[{},choice] else "conflict"
		var prior: Dictionary = _choices.get(address,{}).get(signer.actor,{})
		var slot: String = choice.get("slot",prior.get("plan",{}).get("slot",""))
		if slot.is_empty(): return "invalid_reservation"
		var answer := _submit("motion",address,revision,{},choice,signer.proof,signer.role,"cancel")
		if answer=="withdrawn":
			_changed.call("return/"+JSON.stringify([signer.actor,signer.term,slot,id,revision]))
		return answer
	var plan := _reservation_plan(id,intent,signer.actor)
	if plan.is_empty(): return "invalid_reservation"
	return _submit(_reserve_family(plan),address,revision,plan,choice,signer.proof,signer.role)

static func _reserve_family(plan: Dictionary) -> String:
	return "tool" if plan.get("resource_kind")=="tool" else "motion"

static func _reservation_plan(name: String, intent: Dictionary, actor: String) -> Dictionary:
	if name.is_empty() or not intent.get("slot") is String or not intent.get("area") is AABB or not intent.area.has_volume(): return {}
	if intent.has("permit") or not intent.get("participants",[]).is_empty() or not intent.get("cargo",[]).is_empty(): return {}
	var plan := intent.duplicate(true)
	if plan.get("resource_kind","seat") not in ["seat","tool"]: return {}
	if plan.get("resource_kind")=="tool":
		if not plan.has("model") or plan.get("work","")=="" or plan.get("function","")=="": return {}
		if not plan.get("index") is int or plan.index<0 or not plan.get("root_revision") is int: return {}
		plan.item = plan.slot
	plan.merge({"actor":actor,"enter":true,"team":[actor],"participants":[],"cargo":[],"reservation":name},true)
	return plan

func _respond(slot: String, permit: String, holder: String, recipient: String, agree: bool, revision: int, signer: Dictionary, request: Dictionary) -> String:
	var actor: String = signer.actor
	if not _current(signer) or not _facts.accepting_input() or not actor in [holder,recipient] or holder==recipient:
		return "not_authorized"
	if permit.is_empty() or slot.is_empty(): return "invalid_reference"
	var key := JSON.stringify([slot,permit,holder,recipient])
	if not Data.plain(request): return "invalid_request"
	if not _newer("transfer",key,signer,revision):
		var prior: Dictionary = _versions.get(_version_key("transfer",key,actor),{})
		if prior.get("revision")!=revision: return "obsolete"
		return "recorded" if prior.get("request")==[agree,request] else "conflict"
	if actor==recipient:
		var plan := {}
		if agree:
			plan = _reservation_plan(request.get("name",""),request.get("intent",{}),actor)
			if plan.get("slot")!=slot: return "invalid_reservation"
		var result := _submit(_reserve_family(plan),"transfer/"+key,revision,plan,request.get("choice",{}),signer.proof,signer.role)
		if result not in ["recorded","withdrawn"]: return result
	var stamp := _remember("transfer",key,signer,revision)
	stamp.request = [agree,request.duplicate(true)]
	if agree:
		# Record only the caller's choice in the reply. Internally each vote
		# must be about the identical live grant, never a future use of a name.
		var grant: Dictionary = _facts.read(slot,["reservation"]).get("facts",{}).get("reservation",{})
		var applies: bool = grant.get("holder")==holder and grant.get("reference",grant.get("token"))==permit and grant.get("term",_term(holder))==_term(holder)
		var until: int = signer.until-1
		_votes.get_or_add(key,{})[actor] = {"token":grant.token if applies else "","pair":[_term(holder),_term(recipient)],"seq":_facts.cursor().seq,"term":signer.term,"until":until,"revision":revision}
		_note_expiry(until)
	elif _votes.has(key):
		_votes[key].erase(actor)
		if _votes[key].is_empty(): _votes.erase(key)
	_dirty["transfer/"+key] = true
	_clock.earlier("received",_facts.cursor().at,{})
	return "recorded"

func transferable(id: String, input: Dictionary, grant: Dictionary, point: Dictionary) -> bool:
	var key := JSON.stringify([input.slot,grant.get("reference",grant.token),grant.holder,input.actor])
	var consent: Dictionary = _votes.get(key, {})
	if not grant.order.is_empty() or not grant.personal or grant.holder == input.actor:
		return false
	for actor in [grant.holder, input.actor]:
		if not consent.has(actor) or consent[actor].get("token")!=grant.token or consent[actor].get("pair")!=[_term(grant.holder),_term(input.actor)] or not Deadlines.through(_facts.cursor().at,consent[actor].until) or _term_for.call(actor).get("term") != consent[actor].term:
			return false
		var scope: Dictionary = _scope.call(actor,consent[actor].term,{"id":id,"resource":input.slot,"use":"transfer"},point.at)
		if not scope.ok: return false
	return true

func contribute(job: Dictionary, grant: Dictionary, point: Dictionary):
	var input: Dictionary = job.data
	if not transferable(job.id,input,grant,point): return null
	var key := JSON.stringify([input.slot,grant.get("reference",grant.token),grant.holder,input.actor])
	var proof = _facts.begin(job.id,input.slot,"transfer_consent",point)
	for actor in [grant.holder,input.actor]:
		proof.cause(_votes[key][actor].seq)
	proof.require("D2")
	return proof

# Only an authorized decision owner receives this input. A proposal naming
# an actor cannot issue advance permission on the actor's behalf.
func _delegate(action: String, revision: int, limits: Dictionary, advance: Dictionary, until: int, signer: Dictionary) -> String:
	var actor: String = signer.actor
	if not _current(signer) or not _facts.accepting_input() or not _facts.read(actor, ["identity"]).has("facts") or action.is_empty():
		return "unavailable"
	var key := JSON.stringify([actor, action])
	if not Data.plain([limits, advance]):
		return "invalid_request"
	until = mini(until,signer.until - 1)
	var scope := limits.duplicate(true)
	scope.erase("advance")
	if not advance.is_empty():
		if until < _facts.cursor().at or not advance.get("rooms") is Array or not advance.has("risk") or not advance.has("delay"):
			return "invalid_request"
		scope.advance = advance.duplicate(true)
		scope.advance.by_agent = true
	if not _record("delegate",key,signer,revision):
		return "obsolete"
	if advance.is_empty():
		_delegations.erase(key)
	else:
		_delegations[key] = {"actor":actor,"revision":revision,"term":signer.term,"until":until,"scope":scope}
		_note_expiry(until)
	return "recorded"

func authorized_scope(actor: String, action: String, choice: Dictionary, through: int) -> Dictionary:
	var base: Dictionary = choice.get("scope", {}).duplicate(true)
	base.erase("advance")
	var record: Dictionary = _delegations.get(JSON.stringify([actor, action]), {})
	if record.is_empty() or not Deadlines.through(maxi(through,_facts.cursor().at),record.until) or record.revision != choice.get("delegation") or _term_for.call(actor).get("term") != record.term:
		return base
	var selected: Dictionary = record.scope.duplicate(true)
	selected.erase("advance")
	return record.scope.duplicate(true) if selected == base else base

static func _inside(intent: Dictionary, path: Array, frame: Transform3D) -> bool:
	if not Track.valid(path):
		return false
	var local: bool = path.front().has("host")
	if local and (intent.enter or path.front().host != intent.slot):
		return false
	for knot in path:
		if not intent.area.has_point(frame * knot.point if local else knot.point):
			return false
	return true

static func _matches(intent: Dictionary, task: Dictionary, frame: Transform3D) -> bool:
	var choice: Dictionary = task.choice
	if task.actor != intent.actor or task.slot != intent.slot or task.enter != intent.enter or choice.get("method") != intent.method:
		return false
	if choice.get("participants") != intent.participants or not choice.get("together") is Dictionary or choice.together.size() != intent.participants.size():
		return false
	if not _inside(intent,task.samples,frame) or (not task.enter and not intent.area.has_point(task.target.point)):
		return false
	for actor in intent.participants:
		if not choice.together.get(actor) is Array or not _inside(intent,choice.together[actor],frame):
			return false
	var cargo := []
	for item in choice.get("cargo",[]):
		if not item is Dictionary:
			return false
		cargo.append(item.get("id"))
	return cargo == intent.cargo

func release_motion(id: String) -> void:
	# An ended physical step cannot be restarted by a late perception.
	# Pending personal follow-ups retain their own original deadline.
	for row in _choices.get(id,{}).values(): row.ended = true

func _note_expiry(until: int) -> void:
	if _expiry < 0 or until < _expiry:
		_expiry = until

func expire(at: int) -> void:
	if _expiry < 0 or at <= _expiry:
		return
	_expiry = -1
	for book in [_votes]:
		for key in book.keys():
			var decisions: Dictionary = book[key]
			for actor in decisions.keys():
				var end: int = decisions[actor].until
				if not Deadlines.through(at,end):
					decisions.erase(actor)
				else:
					_note_expiry(end)
			if decisions.is_empty():
				book.erase(key)
	for table in [_delegations,_versions]:
		for key in table.keys():
			if not Deadlines.through(at,table[key].until):
				table.erase(key)
			else:
				_note_expiry(table[key].until)


var _staff: Callable
var _skills_at: Callable
var _scope: Callable
var _cue: Callable
var _terms: Callable
var _changed: Callable
var _clock
var stage_for: Callable
var _dirty := {}
var _spent := {}
var _history := {}
var _pending := {}
var _quotes := {}
var _attempts := {}

func attach(staff: Callable, scope: Callable, cue: Callable, terms: Callable, changed: Callable, channel, skills_at: Callable) -> void:
	_staff = staff
	_skills_at = skills_at
	_scope = scope
	_cue = cue
	_terms = terms
	_changed = changed
	_clock = channel

func listen() -> void:
	_staff.call("listen","",0,{"change":invalidate})
	_scope.call("",0,{"listen":invalidate},0)
	_cue.call("",0,{"listen":invalidate})

func invalidate(actor: String) -> void:
	for id in _choices:
		if actor=="" or _choices[id].has(actor): _dirty[id] = true

# Payment and attribution retain the signature. A person may keep doing
# their own work after an unrelated office changes. Delegated acts, rear
# handovers and communications have separate, term-bound credentials.
func _continues(row: Dictionary) -> bool:
	var current := _term(row.actor)
	if current<=0: return false
	if row.kind=="tool":
		var root: Dictionary = _choices.get(row.plan.work,{}).get(row.actor,{})
		if root.get("revision")!=row.plan.root_revision or root.get("ended",false) or root.get("term")!=current: return false
	if row.has("interaction") and current!=row.term: return false
	if row.term==current: return true
	if row.plan.has("rear_post") or row.permission.has("assessor") or row.permission.has("assessment"): return false
	if not row.permission.get("after",[]).is_empty() or not row.permission.get("backup",{}).is_empty(): return false
	return _staff.call("continuing",row.actor,row.term,{"index":row.index,"at":row.at})==true

func refresh(point: Dictionary, _round: int) -> String:
	var due := -1
	_quotes.clear()
	for id in _choices:
		var rows: Dictionary = _choices[id]
		for actor in rows.keys():
			var row: Dictionary = rows[actor]
			if row.until<point.at or not _continues(row):
				rows.erase(actor)
				_dirty[id] = true
				continue
			if row.until<9223372036854775806:
				due = row.until+1 if due<0 else mini(due,row.until+1)
			for deadline in row.get("deadlines",[]):
				if deadline<=point.at: _dirty[id] = true
				elif due<0 or deadline<due: due = deadline
			row.deadlines = row.get("deadlines",[]).filter(func(t): return t>point.at)
	for id in _choices.keys():
		if _choices[id].is_empty(): _choices.erase(id)
	for id in _choices:
		for row in _choices[id].values():
			var rules: Array = row.permission.get("after",[])
			for index in rules.size():
				var rule: Dictionary = rules[index]
				var cancelled: Dictionary = row.get_or_add("cancelled",{})
				if rule.has("cancel_when") and not condition(row,rule.cancel_when,point.at).is_empty():
					cancelled[index] = true
				if cancelled.has(index): continue
				var proof := condition(row,rule.when,point.at)
				if proof.is_empty(): continue
				row.get_or_add("triggers",{}).get_or_add(index,proof)
	for item in events():
		if item.op not in ["stop","resume"] or _attempts.has(item.key): continue
		var row: Dictionary = _choices[item.id][item.actor]
		# Timed rules belong to the signed decision, not to a later manual pause.
		if row.get("manual_pause",false): continue
		row.paused = item.op=="stop"
		_attempts[item.key] = point.at
		_dirty[item.id] = true
	for id in _dirty.keys():
		_dirty.erase(id)
		_changed.call(id)
	if due>=0 and _clock.earlier("expiry",due,{}).status!="scheduled": return "D1/expiry"
	return ""

func prepare(_job: Dictionary,_at: int) -> Dictionary:
	return {"result":{"status":"elapsed"}}

func settled(_job: Dictionary,_receipt: Dictionary) -> void:
	pass

func _grant(proof: Dictionary, role: String) -> Dictionary:
	if role not in ["C1","C3"] or not _active.call() or not Data.plain(proof): return {}
	return _attending.call(proof,role)

# The expense survives completion. It proves the paid movement, not an
# indefinite right to submit a new group after a blocked arrival.
static func covers_arrival(paid: Dictionary, effect: Array, at: int) -> bool:
	return paid.get("effect")==effect and paid.at<=at and at<=paid.scope.until

func vehicle_exit(attempt: String, effect: Array, plan: Dictionary, at: int) -> bool:
	var paid: Dictionary = _attempts.get(attempt,{})
	if not covers_arrival(paid,effect,at): return false
	var ref: Dictionary = paid.scope
	var terms: Dictionary = _terms.call("vehicle",plan.model,plan.method)
	if terms.is_empty() or ref.step>=terms.steps.size(): return false
	for actor in plan.team:
		if not ref.signers.has(actor): return false
		var term: int = ref.signers[actor]
		if _term(actor)!=term and not owner(ref.action,actor,term): return false
		var skills := _method_skills(actor,plan,terms,ref.step)
		if not skills.is_empty() and _skills_at.call(actor,_term(actor),skills,terms.scope,at).is_empty():
			return false
		var signature := _expense_qualification_choice(ref,actor)
		if signature.is_empty():
			return false
		for other in plan.team:
			if other in signature.plan.team or other in signature.partners.get("people",[]):
				continue
			if not signature.partners.has("skill") or not ref.signers.has(other):
				return false
			if _skills_at.call(other,_term(other),[signature.partners.skill],terms.scope,at).is_empty():
				return false
		for resource in resources_for(plan,terms.steps[ref.step]):
			if not _task(actor,term,ref.action,plan,resource,at).ok: return false
	return true

func _expense_qualification_choice(ref: Dictionary, actor: String) -> Dictionary:
	var revision: int = ref.get("signature_revisions",{}).get(actor,-1)
	if revision<0:
		for item in ref.items.values():
			if item.actor==actor and (revision<0 or revision==item.revision):
				revision = item.revision
			elif item.actor==actor:
				return {}
	if revision<0: return {}
	var key := JSON.stringify([_version_key("action",ref.action,actor),ref.signers[actor],revision])
	var stored: Dictionary = _history.get(key,{})
	if stored.is_empty() or stored.at>ref.began or stored.until<ref.began:
		return {}
	return stored.get("qualification_choice",{})

func work_authority() -> Dictionary:
	return {"resume_control":resume_control,"specialist":specialist,"continue_work":continue_work,"allocation":allocation,"segment":segment,"proposal":proposal,"locate":locate,"vehicle_exit":vehicle_exit,"backup":backup,"grant":_grant,"submit":_submit,"step":step,"status":status,"owner":owner,"stop":release_motion,"events":events,"subscriptions":subscriptions,"pause":paused,"start_before":start_before,"exchange":exchange,"support":support,"end_exchange":end_exchange,"suspend":suspend,"invited":_invited,"decline":decline,"prior":prior_decision,"trace":trace_scope,"can_finish":can_finish,"adopt":adopt_scope}

func owner(id: String, actor: String, term: int) -> bool:
	var row: Dictionary = _choices.get(id,{}).get(actor,{})
	return row.get("term")==term and not row.get("ended",false) and _continues(row)

func _choose(id: String, revision: int, intent: Dictionary, choice: Dictionary, signer: Dictionary) -> String:
	if not _current(signer) or id.is_empty(): return "unavailable"
	var plan := intent.duplicate(true)
	if not plan.is_empty():
		if plan.has("reservation") or (plan.has("permit") and (not plan.permit is String or plan.permit.is_empty() or not plan.get("enter",false))): return "invalid_reservation"
		if not plan.get("actor") is String or not plan.get("participants",[]) is Array or not plan.get("enter") is bool or not plan.get("area") is AABB or not plan.area.has_volume(): return "invalid_intent"
		plan.participants = plan.get("participants",[])
		plan.cargo = plan.get("cargo",[])
		plan.team = [plan.actor]+plan.participants
	return _submit("motion", "joint/"+id,revision,plan,choice,signer.proof,signer.role)

static func _bounded(value) -> bool:
	return (value is int or value is float) and value>=0 and is_finite(value)

static func _purpose(plan: Dictionary) -> Dictionary:
	return {"subject":plan.get("subject",plan.get("patient",plan.get("item",plan.get("actor")))) if plan.has("label") else plan.get("patient",plan.get("item",plan.get("actor"))),
		"duty":plan.get("duty",""),"version":plan.get("duty_version",0),"objective":plan.get("objective",""),
		"obstacle":plan.get("obstacle"),"seat":plan.has("slot"),"reservation":plan.get("reservation"),"permit":plan.get("permit"),"enter":plan.get("enter"),"zone":plan.get("zone"),"cargo":plan.get("cargo",[])}

func _task(actor: String, term: int, id: String, plan: Dictionary, resource: String, at: int, risk := -1.0, choice = null, physical := []) -> Dictionary:
	var permission: Dictionary = _choices.get(id,{}).get(actor,{}).get("permission",{}) if choice==null else choice
	var root := id
	if plan.get("resource_kind")=="tool" and (id.begins_with("reserve/") or id.begins_with("transfer/")):
		root = plan.work
		var signed: Dictionary = _choices.get(root,{}).get(actor,{})
		if signed.get("revision")!=plan.root_revision or signed.get("term")!=term: return {"ok":false}
		plan = _actual(signed.plan,plan.method,_purpose(signed.plan).subject)
		permission = signed.permission
	return _scope.call(actor,term,{"id":root,"promise":permission.get("promise",{}),"duty":plan.get("duty",""),"version":plan.get("duty_version",0),
		"use":plan.get("method",""),"resource":resource,"physical":physical,"subject":_purpose(plan).subject,
		"risk":risk if risk>=0 else _terms.call(_choices.get(id,{}).get(actor,{}).get("kind",""),plan.get("model",""),plan.get("method","")).get("risk",0) if _choices.get(id,{}).has(actor) else 0},at)

static func invitation_matches(original: Dictionary,plan: Dictionary) -> bool:
	if original==plan: return true
	if original.get("handover",[])!=plan.team: return false
	var next := original.duplicate(true)
	next.team = next.handover
	next.actor = next.team.front()
	next.operator = next.actor
	next.revision += 1
	next.roles = original.get("next_roles",{})
	for key in ["handover","next_roles","operators"]: next.erase(key)
	return plan==next

func _invited(id: String, plan: Dictionary, reference, grant: Dictionary) -> bool:
	var actor: String = grant.actor
	var now: int = _facts.cursor().at
	if plan.has("label"):
		if not reference is Dictionary or reference.get("role") not in ["C1","C3"]: return false
		var known := FieldChoice.signed_source(reference,grant,reference.role,"invitation",now,personal_basis)
		if known.is_empty(): return false
		var issuer: Dictionary = _choices.get(id,{}).get(known.author,{})
		if issuer.has("retaining"): issuer = issuer.retaining
		if issuer.get("kind")!="interaction" or issuer.actor!=issuer.plan.actor or not owner(id,issuer.actor,issuer.term) or issuer.until<now: return false
		if known.sent_at<issuer.at or known.sent_at>now: return false
		if issuer.plan!=plan and issuer.permission.get("handover",[])!=plan.team: return false
		if not invitation_matches(issuer.plan,plan): return false
		return known.text==FieldChoice.text(id,issuer.plan,actor)
	return reference!=null and grant.known.any(func(k): return k is Dictionary and k.get("kind")=="invitation" and k.get("plan")==plan and k.get("ref")==reference and k.get("action")==id and k.get("subject")==_purpose(plan).subject and k.get("assignment","")==plan.get("roles",{}).get(actor,"") and k.get("actor")==actor and k.get("version")==plan.get("revision",1) and k.get("term")==grant.term and k.get("until",0)>now)

# Declining an invitation is scoped to that proposal, not a withdrawal
# from any other work the person may already be doing for the casualty.
func decline(id: String, plan: Dictionary, reference, revision: int, grant: Dictionary) -> String:
	if not _facts.accepting_input() or grant.actor not in plan.team or not _invited(id,plan,reference,grant): return "unknown"
	var row: Dictionary = _choices.get(id,{}).get(grant.actor,{})
	if not _newer("action",id,grant,revision): return "obsolete"
	if not row.is_empty() and row.term==grant.term:
		# Even a finished signature can still anchor a late personal cue.
		if row.plan==plan and not row.get("ended",false): return "already_signed"
		row.control_revision = revision
		var prior: Dictionary = _versions[_version_key("action",id,grant.actor)]
		prior.revision = revision
		prior.op = "decline"
		prior.reply = "withdrawn"
		prior.invitation = reference
	else:
		if not row.is_empty(): _choices[id].erase(grant.actor)
		var stamp := _remember("action",id,grant,revision)
		stamp.op = "decline"
		stamp.reply = "withdrawn"
		stamp.invitation = reference
	_dirty[id] = true
	_clock.earlier("received",_facts.cursor().at,{})
	return "withdrawn"

func _submit(kind: String, id: String, revision: int, plan: Dictionary, choice: Dictionary, proof: Dictionary, role: String, op := "agree", first_step := 0) -> String:
	var grant := _grant(proof,role)
	if grant.is_empty() or not _facts.accepting_input(): return "unavailable"
	if id=="" or revision<0 or not Data.plain([plan,choice]): return "invalid_request"
	var actor: String = grant.actor
	var latest: Dictionary = _versions.get(_version_key("action",id,actor),{})
	if latest.get("term")==grant.term and latest.revision>=revision:
		if latest.revision!=revision: return "obsolete"
		return latest.reply if latest.get("request")==[plan,choice] else "conflict"
	var now: int = _facts.cursor().at
	var reply := "withdrawn"
	var professional := []
	var request_promise := {}
	var duty_reference := {}
	var interaction := {}
	var retained_issuer := 0
	if plan.is_empty():
		if _choices.has(id):
			_choices[id].erase(actor)
			if _choices[id].is_empty(): _choices.erase(id)
	else:
		var team: Array = plan.get("team",[])
		if not _roles(plan,team) or actor not in team or not team.all(func(a): return a is String and team.count(a)==1): return "invalid_team"
		if plan.has("token") or plan.has("motion") or plan.has("exit_basis"): return "invalid_subject"
		var terms := _tool_method(plan,grant.term,now) if kind=="tool" else FieldChoice.terms(_terms,kind,plan,maxi(first_step,0))
		if terms.is_empty() or plan.get("version")!=terms.version or team.size()<terms.people: return "unknown_method"
		if kind=="interaction":
			if first_step!=0 or not id.begins_with("E3.interact/"): return "invalid_root"
			interaction = FieldChoice.select(plan,choice,grant,role,now,personal_basis,path_for)
			if interaction.is_empty(): return "unconfirmed"
			if not interaction.approach.is_empty():
				var walk_method: Dictionary = _terms.call("walk","",interaction.approach.method)
				if walk_method.is_empty() or walk_method.risk>choice.get("risk",-1): return "outside_limits"
				if not _task(actor,grant.term,id,_actual(plan,interaction.approach.method,plan.subject),"",now,walk_method.risk,choice).ok: return "not_authorized"
			if plan.actor==actor and _choices.get(id,{}).has(actor):
				var prior: Dictionary = _choices[id][actor].plan
				if prior!=plan and plan.revision<=prior.get("revision",0): return "obsolete"
			if plan.actor==actor and choice.has("invitation") and not choice.get("reply",false): return "invalid_initiator"
			var initiator: String = JSON.parse_string(id.trim_prefix("E3.interact/"))[0]
			if (plan.actor!=actor or actor!=initiator) and not choice.has("invitation"):
				var previous: Dictionary = _choices.get(id,{}).get(actor,{})
				var retained: Dictionary = previous.get("retaining",previous)
				retained_issuer = retained.get("revision",0)
				if retained.get("plan",{}).get("actor")!=actor or retained.plan.get("handover")!=plan.team or retained.permission.get("handover")!=plan.team or not invitation_matches(retained.plan,plan): return "invitation_required"
		elif plan.has("label") or plan.has("sequence"): return "invalid_purpose"
		if choice.has("opening"):
			if kind not in ["walk","rescue"] or not choice.opening is Dictionary: return "invalid_opening"
			var opening: Dictionary = choice.opening
			var child: Dictionary = opening.get("plan",{})
			if child.get("team")!=[actor] or child.get("actor")!=actor or child.has("handover") or opening.has("approach"): return "invalid_opening"
			if not _roles(child,[actor]) or child.get("until",0)<=now or child.until>plan.until: return "invalid_limits"
			if child.get("duty","")!=plan.get("duty","") or child.get("duty_version",0)!=plan.get("duty_version",0): return "invalid_duty"
			var work := FieldChoice.terms(_terms,"interaction",child)
			if work.get("version")!=child.get("version") or work.is_empty() or work.people!=1 or work.risk>choice.get("risk",-1): return "outside_limits"
			if work.steps.any(func(s):return s.op not in ["open","press","release"] or not s.inputs.is_empty() or s.get("people",1)!=1 or not s.get("routine",false)): return "not_routine"
			var permit: Dictionary = opening.duplicate(true)
			permit.limits = choice.get("limits",{})
			interaction = FieldChoice.select(child,permit,grant,role,now,personal_basis,path_for)
			if interaction.is_empty() or not _task(actor,grant.term,id,child,"",now,work.risk,choice).ok: return "unconfirmed"
			interaction.opening = child.duplicate(true)
			var on_step = opening.get("during",0)
			if not on_step is int or on_step<0 or on_step>=terms.steps.size(): return "invalid_root"
			if kind=="rescue" and terms.steps[on_step].op not in ["move","carry"]: return "not_in_transit"
			interaction.during = on_step
		if plan.has("exit_zone") and (kind not in ["vehicle","walk","rescue"] or not plan.exit_zone is String): return "invalid_exit"
		if plan.has("route") or kind=="walk":
			if kind!="walk" or not id.begins_with("E3.walk/") or team!=[actor] or plan.get("actor")!=actor or plan.has("slot"): return "invalid_walk"
			if not plan.get("route") is Dictionary or plan.route not in grant.known: return "unconfirmed"
			if not route_for.call(plan,actor,grant.term,role,now,{}): return "unknown_route"
		if kind=="rescue" and plan.has("exit_zone"):
			var last: Dictionary = terms.steps.back()
			if last.op!="move" or not last.get("carry",false) or plan.patient in team: return "invalid_extraction_method"
			var reference = choice.get("exit_basis")
			if not reference is Dictionary or reference not in grant.known: return "unconfirmed"
			if not exit_for.call(reference,plan.exit_zone,actor,grant.term,role,now,{}): return "unknown_exit"
		if kind=="vehicle":
			for index in terms.steps.size():
				if preload("../resources/action_methods.gd").vehicle_operator(plan,index)=="": return "missing_operator"
			if plan.has("exit_zone"):
				if plan.has("rear_post"): return "ambiguous_handoff"
				var basis = choice.get("exit_basis")
				if not basis is Dictionary or basis not in grant.known: return "unconfirmed"
				if not exit_for.call(basis,plan.exit_zone,actor,grant.term,role,now,{}): return "unknown_exit"
				var legs: Array = terms.steps.filter(func(phase): return phase.op in ["drive","tow"])
				if legs.size()!=1 or terms.steps.back().op not in ["drive","tow"]: return "invalid_extraction_method"
		if plan.get("patient","") in team and (kind!="rescue" or terms.steps.any(func(s): return s.op in ["lift","carry","load","unload","lower"] or s.get("carry",false))): return "passive_subject"
		if kind=="tool":
			var root: Dictionary = _choices[plan.work][actor]
			if choice.get("promise",{})!=root.permission.get("promise",{}): return "invalid_promise"
		var request := _task(actor,grant.term,id,plan,plan.slot if kind=="tool" else "",now,terms.risk,choice)
		if not request.get("ok",false): return "not_authorized"
		duty_reference = request.get("reference",{})
		request_promise = request.get("promise",{})
		if not choice.get("until") is int or not _bounded(choice.get("risk")) or not plan.get("until") is int: return "invalid_limits"
		var end := mini(mini(grant.until-1,request.until),mini(choice.until,plan.until-1 if kind!="motion" else plan.until))
		if end<=now or terms.risk>choice.risk: return "outside_limits"
		if choice.has("wait_until") and (not choice.wait_until is int or choice.wait_until<now): return "invalid_wait"
		var index: int = _staff.call("current",actor,grant.term,{})
		if index<0: return "not_authorized"
		var knows := func(item): return actor==item or item in grant.known or grant.known.any(func(k): return k is Dictionary and k.get("item")==item and k.get("until",-1)>now)
		var targets: Array = choice.get("targets",[plan.slot] if plan.has("slot") else [])
		var required: Array = team+targets+plan.get("cargo",[])+plan.get("tools",{}).values()+plan.get("materials",{}).values()
		for key in ["patient","item","tractor","obstacle","slot"]:
			if plan.get(key,"")!="": required.append(plan[key])
		if kind=="equipment" and plan.has("protection"): required.append(plan.protection.protect)
		if plan.has("then"):
			if kind!="interaction" or not plan.then is Dictionary or plan.has("handover"): return "invalid_continuation"
			var family: String = plan.then.get("family","")
			var next: Dictionary = plan.then.get("plan",{})
			if family not in ["equipment","vehicle","rescue"] or next.has("then") or next.has("label"): return "invalid_continuation"
			if not _roles(next,team) or next.get("team")!=team or next.get("revision")!=plan.revision or next.get("until",0)>plan.until or next.get("until",0)<=now: return "invalid_team"
			if next.get("duty","")!=plan.get("duty","") or next.get("duty_version",0)!=plan.get("duty_version",0): return "invalid_duty"
			if next.has("exit_zone") or next.has("rear_post") or next.has("protection") or next.has("backup") or next.has("motion") or next.has("token"): return "separate_authorization"
			var next_method := FieldChoice.terms(_terms,family,next)
			if next_method.is_empty() or next_method.version!=next.get("version") or team.size()<next_method.people or next_method.risk>choice.risk: return "unknown_method"
			if family=="rescue":
				if not next.get("zone") is String or not next.get("patient") is String: return "invalid_patient"
				if next.patient in team and next_method.steps.any(func(s):return s.op in ["lift","carry","load","unload","lower"] or s.get("carry",false)): return "passive_subject"
			elif not next.get("item") is String: return "invalid_subject"
			if family=="vehicle" and not grant.known.any(func(k):return k is Dictionary and k.get("kind")=="vehicle" and k.get("actor")==actor and k.get("term")==grant.term and k.get("item")==next.item and k.get("until",-1)>now and next.method in k.get("methods",[])): return "unconfirmed"
			for name in ["patient","item","tractor","slot","station","obstacle","socket"]:
				if next.has(name): required.append(next[name])
			required.append_array(next.get("cargo",[])+next.get("tools",{}).values()+next.get("materials",{}).values())
			if not _task(actor,grant.term,id,next,next.get("item",""),now,next_method.risk,choice).ok: return "not_authorized"
		if not required.all(knows): return "unconfirmed"
		if kind=="vehicle" and not grant.known.any(func(k): return k is Dictionary and k.get("kind")=="vehicle" and k.get("actor")==actor and k.get("term")==grant.term and k.get("item")==plan.item and k.get("until",-1)>now and plan.method in k.get("methods",[])): return "unconfirmed"
		if not choice.has("assessor") and not _bounded(choice.get("known_risk")): return "risk_required"
		if choice.has("assessor") and not choice.assessor is Dictionary: return "invalid_assessor"
		if not id.begins_with("reserve/") and not id.begins_with("transfer/") and _choices.has(id) and not _choices[id].is_empty() and not owner(id,actor,grant.term) and not choice.get("reply",false): return "invitation_required"
		if choice.get("reply",false) and not choice.has("invitation"):
			# The issuer already knows the exact handover it proposed.
			var live_choice: Dictionary = _choices.get(id,{}).get(actor,{})
			var original: Dictionary = live_choice.get("retaining",live_choice)
			if kind!="interaction" or original.get("plan",{}).get("actor")!=actor or original.plan.get("handover")!=team or original.permission.get("handover")!=team: return "invitation_required"
		if choice.has("invitation") and not _invited(id,plan,choice.invitation,grant): return "unconfirmed"
		for amount in choice.get("limits",{}).values():
			if not _bounded(amount): return "invalid_limits"
		if first_step>=terms.steps.size(): return "unknown_work_step"
		# Pending choices with an unconfirmed physical stage are recorded
		# independently of the equipment's hidden progress.
		if first_step>=0:
			var required_skills := _method_skills(actor,plan,terms,first_step)
			if not required_skills.is_empty():
				var evidence: Dictionary = _skills_at.call(actor,grant.term,required_skills,terms.scope,now)
				if evidence.is_empty():
					return "outside_qualification"
				professional.append(evidence)
		var start: int = _cue.call(actor,grant.term,{}).get("position",0)
		var deadlines := []
		for follow in choice.get("after",[]):
			if follow.get("op") not in ["review","stop","send","resume","signal"] or not follow.get("when") is Dictionary: return "invalid_condition"
			if not _conditions(follow.when,deadlines): return "invalid_condition"
			if follow.has("cancel_when") and (not follow.cancel_when is Dictionary or not _conditions(follow.cancel_when,deadlines)): return "invalid_condition"
			if follow.op=="send":
				var message: Dictionary = follow.get("message",{})
				if not message.has("version") or not message.get("parts") is Array or message.has("attachments") or message.get("kind") not in ["report","request","mark"] or not message.has("parts") or not message.get("target") is Dictionary or not message.has("channel"): return "invalid_followup"
			if follow.op=="send" and follow.message.kind=="mark":
				var proof_mark: Dictionary = grant.get("evidence",{})
				if proof_mark.get("parts")!=follow.message.parts or not proof_mark.has("version") or proof_mark.version!=follow.message.get("basis") or follow.message.get("mark") not in proof_mark.get("marks",[]): return "unconfirmed"
			if follow.op=="signal":
				var cue: Dictionary = terms.signals.get(follow.get("signal"),{})
				if cue.is_empty() or not follow.get("step") is int or follow.step<0 or follow.step>=terms.steps.size(): return "unknown_signal"
				if cue.get("meaning")=="assessment":
					var assessment: Dictionary = choice.get("assessment",{})
					if assessment.get("step")!=follow.step or assessment.get("risk")!=cue.risk: return "unknown_assessment"
				if cue.get("meaning")=="direction" and (not plan.has("slot") or follow.get("slot",plan.slot)!=plan.slot): return "unknown_direction"
				if cue.sense=="body" and (follow.get("recipient") not in team or follow.recipient==actor): return "unknown_partner"
		var row := {"actor":actor,"term":grant.term,"index":index,"at":now,"revision":revision,"signed":revision,"kind":kind,
			"plan":plan.duplicate(true),"permission":choice.duplicate(true),"targets":targets.duplicate(),"first_step":first_step,
			"until":end,"mark_evidence":grant.get("evidence",{}).duplicate(true) if choice.get("after",[]).any(func(item):return item.get("message",{}).get("kind")=="mark") else {},"start":start,"deadlines":deadlines,"role":role}
		if not interaction.is_empty():
			interaction.start = start
			row.interaction = interaction
			if kind=="interaction" and choice.has("invitation"): row.interaction.invitation = choice.invitation.duplicate(true)
		var live: Dictionary = _choices.get(id,{}).get(actor,{})
		if kind=="interaction" and live.has("plan") and live.plan.get("handover",[])==team and live.plan!=plan and live.term==grant.term and not live.get("ended",false):
			row.retaining = live.duplicate(true)
		elif live.has("retaining") and live.plan==plan and live.term==grant.term and not live.get("ended",false):
			row.retaining = live.retaining.duplicate(true)
		_choices.get_or_add(id,{})[actor] = row
		reply = "recorded"
	var stamp := _remember("action",id,grant,revision)
	stamp.request = [plan.duplicate(true),choice.duplicate(true)]
	stamp.reply = reply
	stamp.op = op
	if reply=="recorded":
		var key := JSON.stringify([_version_key("action",id,actor),grant.term,revision])
		_history[key] = {"actor":actor,"action":id,"term":grant.term,"revision":revision,"at":now,"index":_choices[id][actor].index,
			"until":_choices[id][actor].until,"posts":_term_for.call(actor).get("posts",[]).duplicate(),"duty":plan.get("duty",""),"duty_version":plan.get("duty_version",0),
			"limits":choice.get("limits",{}).duplicate(true),"backup":choice.get("backup",{}).duplicate(true)}
		if kind=="tool":
			_history[key].tool_origin = _choices[plan.work][actor].revision
			_history[key].tool_cut = _facts.cursor().seq
			_history[key].tool_stage = _choices[plan.work][actor].kind
		if not interaction.is_empty():
			_history[key].interaction = interaction.duplicate(true)
			if kind=="interaction" and retained_issuer>0:
				_history[key].prior_issuer = retained_issuer
		if not duty_reference.is_empty(): _history[key].duty_reference = duty_reference
		if not request_promise.is_empty(): _history[key].promise = request_promise
		_history[key].appointment_basis = _staff.call("signature_basis",actor,grant.term,{})
		_history[key].qualification_proofs = professional
		_history[key].qualification_choice = {"family":kind,"plan":plan.duplicate(true),
			"partners":choice.get("partners",{}).duplicate(true),"first_step":first_step}
		if kind=="walk":
			_history[key].walk = {"route":plan.route.duplicate(true),"method":plan.method,"formation":plan.formation,"role":role}
			if plan.has("exit_zone"): _history[key].walk.exit_zone = plan.exit_zone
		if kind in ["rescue","vehicle"] and plan.has("exit_zone"):
			_history[key]["vehicle_exit" if kind=="vehicle" else "rescue_exit"] = {"role":role,"zone":plan.exit_zone,"basis":choice.exit_basis.duplicate(true)}
		if kind=="vehicle" and plan.has("rear_post"):
			_history[key].receipt = {"post":plan.rear_post,"item":plan.item,"recipient":plan.get("recipient",""),
				"operator":plan.get("operator",plan.team.front()),"operators":plan.get("operators",{}).duplicate()}
	_dirty[id] = true
	_clock.earlier("received",now,{})
	return reply

func _proof(row: Dictionary, type: String, fields: Dictionary, fresh := true) -> Dictionary:
	var filter := {"kind":type,"equals":fields,"after":row.start if fresh else -1}
	return _cue.call(row.actor,row.term,filter)

func _delegate_now(row: Dictionary, rule: Dictionary, team: Dictionary) -> Dictionary:
	var result := {}
	for candidate in team.values():
		if candidate.actor==row.actor: continue
		if rule.has("person") and rule.person==candidate.actor: return candidate
		if not rule.has("post"): continue
		if _staff.call("current",candidate.actor,candidate.term,{"post":rule.post})<0: continue
		if _proof(row,"appointment",{"actor":candidate.actor,"term":candidate.term,"post":rule.post},false).is_empty(): continue
		if not result.is_empty(): return {}
		result = candidate
	return result

func _accepts(row: Dictionary, team: Dictionary, plan: Dictionary, terms: Dictionary, index: int, id: String, now: int, bounds: Dictionary) -> bool:
	var limits: Dictionary = row.permission
	if index<row.get("first_step",0): return false
	if row.kind=="interaction":
		if row.plan!=plan or row.term!=_term(row.actor): return false
		if terms.scope.method not in limits.get("methods",row.plan.get("sequence",[row.plan.method])): return false
		if row.plan.get("limits",{}).get("risk",INF)<terms.risk: return false
		if not _task(row.actor,row.term,id,_actual(plan,terms.scope.method,plan.subject),"",now,terms.risk).get("ok",false): return false
	elif plan.has("label"): return false
	if row.kind=="walk" and (plan!=row.plan or plan.team!=[row.actor]): return false
	if row.get("ended",false) or row.until<now or not _continues(row) or _purpose(row.plan)!=_purpose(plan): return false
	if not _task(row.actor,_term(row.actor),id,plan,plan.get("slot",plan.get("item","")),now,terms.risk).get("ok",false): return false
	if (row.kind!="interaction" and plan.method not in limits.get("methods",[row.plan.method])) or terms.version!=plan.version or row.plan.get("model","")!=plan.get("model",""): return false
	if plan.get("stage","") not in limits.get("stages",[row.plan.get("stage","")]): return false
	var assignment: String = plan.get("roles",{}).get(row.actor,"")
	if assignment!=row.plan.get("roles",{}).get(row.actor,""): return false
	var operator: String = plan.get("operators",{}).get(index,plan.get("operator",plan.team.front()))
	if row.kind=="vehicle":
		operator = preload("../resources/action_methods.gd").vehicle_operator(plan,index)
		if operator=="" or operator!=preload("../resources/action_methods.gd").vehicle_operator(row.plan,index): return false
	if operator==row.actor and row.plan.get("operators",{}).get(index,row.plan.get("operator",row.plan.team.front()))!=row.actor: return false
	if row.plan.get("target")!=plan.get("target"):
		if not plan.has("slot") or not row.plan.get("target") is Dictionary or not plan.get("target") is Dictionary: return false
		var destination: Dictionary = row.plan.target.duplicate()
		if destination.get("host")!=row.plan.slot or row.plan.slot==plan.slot: return false
		destination.host = plan.slot
		if destination!=plan.target: return false
	for key in ["route","backup","protection","direction","frame","region","formation","receiver","examiner","recipient","rear_post","exit_zone","destination","area","position","tools","materials","station","socket","tractor"]:
		if row.plan.get(key)!=plan.get(key): return false
	var skills := _method_skills(row.actor,plan,terms,index)
	if _staff.call("current",row.actor,_term(row.actor),{"extraction":plan.has("exit_zone")})<0: return false
	var method: Dictionary = terms.scope
	if not _include_qualification(bounds,row.actor,_term(row.actor),skills,method,now): return false
	for other in team:
		if other in row.plan.team: continue
		var replacement: Dictionary = limits.get("partners",{})
		if other in replacement.get("people",[]): continue
		if not replacement.has("skill"): return false
		if not _include_qualification(bounds,other,_term(other),[replacement.skill],method,now): return false
	var risk: float = maxf(terms.risk,limits.get("known_risk",0))
	if limits.has("assessor"):
		var assessor := _delegate_now(row,limits.assessor,team)
		if assessor.is_empty() or assessor.permission.has("assessor"): return false
		var assessment: Dictionary = assessor.permission.get("assessment",{})
		if assessment.get("step")!=index or not _bounded(assessment.get("risk")): return false
		var expected := {"actor":assessor.actor,"term":assessor.term,"action":id,"version":plan.get("revision",1),"step":index,"risk":assessment.risk}
		if _proof(row,"judgement",expected).is_empty():
			var symbol: String = limits.assessor.get("signal","")
			if symbol=="" or not terms.signals.has(symbol): return false
			expected.signal = symbol
			if _proof(row,"signal_cue",expected).is_empty(): return false
		risk = maxf(risk,assessment.risk)
	if risk>limits.risk: return false
	if plan.has("slot"):
		if plan.slot not in row.targets: return false
		if plan.slot!=row.plan.slot:
			var guide := _delegate_now(row,limits.get("follow",{}),team)
			if guide.is_empty() or guide.plan.slot!=plan.slot: return false
			var signal_id := {"actor":guide.actor,"term":guide.term,"action":id,"version":plan.get("revision",1),"step":index,"slot":plan.slot}
			var symbol: String = limits.follow.get("signal","")
			if symbol=="" or not terms.signals.has(symbol): return false
			signal_id.signal = symbol
			if _proof(row,"signal_cue",signal_id).is_empty(): return false
	return true

static func _method_skills(actor: String, plan: Dictionary, terms: Dictionary, index: int) -> Array:
	var current: Dictionary = terms.steps[index]
	var assignment: String = plan.get("roles",{}).get(actor,"")
	var operator: String = plan.get("operators",{}).get(index,plan.get("operator",plan.team.front()))
	if terms.scope.family=="vehicle":
		operator = preload("../resources/action_methods.gd").vehicle_operator(plan,index)
	var skills: Array = current.skills.get("all",[]).duplicate()
	if assignment!="": skills.append_array(current.skills.get(assignment,[]))
	if operator==actor: skills.append_array(current.skills.get("operator",[]))
	var unique := []
	for skill in skills:
		if skill not in unique: unique.append(skill)
	unique.sort()
	return unique

func _include_qualification(bounds: Dictionary, actor: String, term: int, skills: Array, method: Dictionary, at: int) -> bool:
	var view: Dictionary = _skills_at.call(actor,term,skills,method,at)
	if view.get("until",-1)<at:
		return false
	bounds.until = mini(bounds.until,view.until)
	if not skills.is_empty() and view not in bounds.proofs:
		bounds.proofs.append(view)
	return true

# First invalid start, independent of the deadline for a step in progress.
# The bound applies even before all of the other signatures have arrived.
func start_before(id: String, plan: Dictionary) -> int:
	var end: int = plan.until
	for actor in plan.team:
		var row: Dictionary = _choices.get(id,{}).get(actor,{})
		if row.is_empty() or row.get("ended",false) or _purpose(row.plan)!=_purpose(plan): continue
		var last: int = mini(row.until,row.permission.get("wait_until",row.until))
		if last<end: end = last+1
	return end

func step(id: String, plan: Dictionary, index: int, now: int, support_only := false) -> Dictionary:
	var rows: Dictionary = _choices.get(id,{})
	var team := {}
	var limit: int = plan.until
	var risk := INF
	for actor in plan.team:
		if not rows.has(actor) or (rows[actor].get("paused",false) and not support_only): return {}
		var primary: Dictionary = rows[actor]
		if primary.get("retaining",{}).get("plan")==plan and not primary.get("ended",false): primary = primary.retaining
		team[actor] = primary
		limit = mini(limit,primary.until)
		risk = minf(risk,primary.permission.risk)
	if team.is_empty() or not _roles(plan,team.keys()): return {}
	var terms := _tool_method(plan,team[plan.actor].term,now) if team.values()[0].kind=="tool" else FieldChoice.terms(_terms,team.values()[0].kind,plan,index)
	if terms.is_empty() or index<0 or index>=terms.steps.size() or team.size()<terms.people: return {}
	for key in terms.roles:
		if plan.get("roles",{}).values().count(key)<terms.roles[key]: return {}
	var appointments := {}
	var signatures := {}
	var allocations := []
	var assignment_origin := {}
	var bounds := {"until":limit,"proofs":[]}
	for row in team.values():
		if not _accepts(row,team,plan,terms,index,id,now,bounds): return {}
		appointments[row.actor] = row.term
		signatures[row.actor] = [row.term,row.revision]
		var source: Dictionary = _task(row.actor,_term(row.actor),id,plan,"",now,terms.risk)
		if not source.ok: return {}
		limit = mini(limit,source.until)
		if assignment_origin.is_empty():
			var basis: Dictionary = _staff.call("signature_basis",row.actor,_term(row.actor),{})
			if source.get("origin",{}).is_empty() or basis.is_empty(): return {}
			assignment_origin = {"duty":source.origin,"appointment":basis.through}
		for resource in resources_for(plan,terms.steps[index]):
			var phase_plan := _actual(plan,terms.scope.method,plan.subject) if row.kind=="interaction" else plan
			var scoped := _task(row.actor,_term(row.actor),id,phase_plan,resource,now,terms.risk)
			if not scoped.ok: return {}
			limit = mini(limit,scoped.until)
			if not _assignments(scoped.allocations,allocations): return {}
	limit = mini(limit,bounds.until)
	if limit<now: return {}
	var receiving := {}
	if terms.steps[index].op=="receive" and team.values()[0].kind=="vehicle":
		var receiver = plan.get("recipient")
		var operator = plan.get("operators",{}).get(index,plan.get("operator",plan.team.front()))
		if receiver==operator or not team.has(receiver) or not team.has(operator): return {}
		if plan.has("rear_post"):
			if not plan.rear_post is String or plan.rear_post=="": return {}
			for signer in [receiver,operator]:
				var chosen: Dictionary = team[signer].plan
				if chosen.get("operators",{}).get(index,chosen.get("operator",chosen.team.front()))!=operator: return {}
				if chosen.get("recipient")!=receiver or chosen.get("item")!=plan.item: return {}
			receiving = _staff.call("rear",receiver,appointments[receiver],{"post":plan.rear_post,"operator":operator,"item":plan.item})
			if receiving.is_empty(): return {}
			receiving.signatures = {receiver:signatures[receiver],operator:signatures[operator]}
			receiving.action = id
			receiving.step = index
			receiving.bases = {}
			for signer in [receiver,operator]:
				var term: int = appointments[signer]
				var original: Dictionary = _staff.call("signature_basis",signer,term,{})
				if original.is_empty(): return {}
				receiving.bases[signer] = original
	return {"rear":receiving,"intent":plan.duplicate(true),"start_before":start_before(id,plan),"signatures":signatures,"until":limit,"risk":risk,"signers":team.keys(),"appointments":appointments,"allocations":allocations,"assignment_origin":assignment_origin,"method_version":terms.version,"qualification_proofs":bounds.proofs,"qualification_method":terms.scope}

func _assignments(sources: Array, allocations: Array) -> bool:
	for source in sources:
		var assignment: Dictionary = source.duplicate(true)
		assignment.index = _staff.call("current",source.holder,source.term,{"post":source.post})
		assignment.basis = _staff.call("signature_basis",source.holder,source.term,{})
		if assignment.index<0 or assignment.basis.is_empty(): return false
		if assignment not in allocations: allocations.append(assignment)
	return true

func tool_current(grant: Dictionary) -> bool:
	var actor: String = grant.holder
	var origin: Dictionary = _choices.get(grant.source,{}).get(actor,{})
	if origin.get("revision")!=grant.revision or origin.term!=grant.term or origin.get("ended",false): return false
	var plan: Dictionary = origin.plan
	if plan.get("work")!=grant.tool.work or plan.root_revision!=grant.tool.revision or plan.index!=grant.tool.step: return false
	if step(grant.source,plan,0,_facts.cursor().at).is_empty(): return false
	var job: Dictionary = _choices.get(plan.work,{}).get(actor,{})
	return job.get("revision")==plan.root_revision and job.term==grant.term and not job.get("ended",false) and job.until>=_facts.cursor().at and _continues(job)

func agreement(id: String) -> Dictionary:
	var token := ""
	if id.begins_with("transfer/"):
		var pair: Dictionary = _votes.get(id.trim_prefix("transfer/"),{})
		if pair.size()!=2: return {}
		for vote in pair.values():
			if vote.get("token","")=="" or (token!="" and token!=vote.token) or vote.until<_facts.cursor().at: return {}
			token = vote.token
	var rows: Dictionary = _choices.get(id,{})
	for row in rows.values():
		if (row.kind=="motion" or row.plan.get("resource_kind")=="tool") and row.actor==row.plan.actor:
			var scope := step(id,row.plan,0,_facts.cursor().at)
			if row.kind=="tool" and not scope.is_empty():
				var signed: Dictionary = _choices[row.plan.work][row.actor]
				var work := FieldChoice.terms(_terms,signed.kind,signed.plan,row.plan.index)
				if work.is_empty(): return {}
				var phase: Dictionary = work.steps[row.plan.index]
				scope.tool = {"model":row.plan.model,"function":row.plan.function,"cost":phase.get("cost",0),
					"reach":phase.get("reach",0),"work":row.plan.work,"revision":row.plan.root_revision,"step":row.plan.index}
			if token!="" and not scope.is_empty(): scope.transfer_token = token
			return scope
	return {}

func joint_until(id: String, task: Dictionary, risk: float, limit: int, frame: Transform3D) -> int:
	var decision := agreement(id)
	if decision.is_empty() or task.choice.get("action")!=id or not _matches(decision.intent,task,frame): return -1
	if not _bounded(risk) or risk>decision.risk: return -1
	return mini(limit,decision.until)

func events() -> Array:
	var results := []
	var now: int = _facts.cursor().at
	for id in _choices:
		for row in _choices[id].values():
			if row.until<now or not _continues(row) or not _task(row.actor,_term(row.actor),id,row.plan,"",now).ok: continue
			for n in row.permission.get("after",[]).size():
				var item: Dictionary = row.permission.after[n]
				if item.op not in ["send","review"]:
					if row.get("ended",false) or (row.get("paused",false) and item.op=="signal"): continue
					if item.has("step") and stage_for.call(id,row.actor).get("step")!=item.step: continue
				var ref := JSON.stringify([id,row.actor,row.term,row.revision,n])
				if row.get("cancelled",{}).has(n): continue
				if item.has("cancel_when") and not condition(row,item.cancel_when,now).is_empty(): continue
				var proof: Dictionary = row.get("triggers",{}).get(n,{})
				if not proof.is_empty() and _still_valid(row,proof,now):
					results.append({"id":id,"key":ref,"actor":row.actor,"term":row.term,"op":item.op,"role":row.role,"kind":row.kind,"until":mini(row.until,proof.get("until",row.until+1)-1),"basis":proof,"payload":item.duplicate(true),"plan":row.plan.duplicate(true)})
	return results

func condition(row: Dictionary, query: Dictionary, now: int, since := -1) -> Dictionary:
	if query.has("at"): return {"at":query.at} if now>=query.at and query.at>=since else {}
	for op in ["any","all","sequence"]:
		if not query.has(op): continue
		var group := []
		var last := since
		for item in query[op]:
			var part := condition(row,item,now,last if op=="sequence" else since)
			if op=="any" and not part.is_empty(): return part
			if op=="any": continue
			if part.is_empty() or (op=="sequence" and part.at<last): return {}
			group.append(part)
			last = maxi(last,part.at)
		if group.is_empty(): return {}
		var proof := {"at":last,"parts":group}
		for part in group:
			if part.has("until"): proof.until = mini(proof.get("until",part.until),part.until)
		return proof
	if query.get("kind") not in ["message","action_trace","signal_cue","judgement"]: return {}
	var leaf := {"kind":query.kind,"after":row.start,"since":since,"equals":query.equals}
	var found: Dictionary = _cue.call(row.actor,row.term,leaf)
	if not found.is_empty(): found.filter = leaf
	return found

func _still_valid(row: Dictionary, proof: Dictionary, now: int) -> bool:
	if proof.get("until",9223372036854775807)<=now: return false
	if proof.has("parts"): return proof.parts.all(func(child): return _still_valid(row,child,now))
	if not proof.has("ref"): return proof.at<=now
	var request: Dictionary = proof.filter.duplicate()
	request.ref = proof.ref
	return not _cue.call(row.actor,row.term,request).is_empty()

func capture() -> Dictionary:
	return {"votes":_votes.duplicate(true),"delegations":_delegations.duplicate(true),
		"joint":{"version":4,"records":_choices.duplicate(true),"versions":_versions.duplicate(true)},
		"history":_history.duplicate(true),"spent":_spent.duplicate(true),"pending":_pending.duplicate(true),"attempts":_attempts.duplicate(true)}

func _matches_version(kind: String, id: String, actor: String, row: Dictionary) -> bool:
	var entry: Dictionary = _versions.get(_version_key(kind,id,actor),{})
	return entry.get("term")==row.get("term") and entry.get("revision")==row.get("control_revision",row.get("revision")) and entry.get("until",-1)>=row.get("until",0)

func restore(state: Dictionary) -> bool:
	var saved: Dictionary = state.get("joint",{})
	if saved.get("version",1)>4 or (saved.get("version",1)<4 and not saved.get("records",{}).is_empty()): return false
	_versions = saved.get("versions",{}).duplicate(true)
	if saved.get("version",1)<4:
		for key in _versions.keys():
			var address = JSON.parse_string(key)
			if not address is Array or address.size()!=3: return false
			if address[0]!="joint": continue
			var target := _version_key("action",address[1],address[2])
			if _versions.has(target): return false
			var closed: Dictionary = _versions[key]
			closed.op = "withdrawn"
			closed.request = [{},{}]
			closed.reply = "withdrawn"
			_versions[target] = closed
			_versions.erase(key)
	_choices = saved.get("records",{}).duplicate(true)
	_votes = state.votes.duplicate(true)
	_delegations = state.delegations.duplicate(true)
	_history = state.get("history",{}).duplicate(true)
	_spent = state.get("spent",{}).duplicate(true)
	_pending = state.get("pending",{}).duplicate(true)
	_attempts = state.get("attempts",{}).duplicate(true)
	for id in _choices:
		for actor in _choices[id]:
			var row: Dictionary = _choices[id][actor]
			if actor!=row.actor or not _matches_version("action",id,actor,row): return false
			var root: Dictionary = row.get("root_plan",row.plan)
			if _versions[_version_key("action",id,actor)].request!=[root,row.permission]: return false
			if row.has("root_plan") and (root.get("then")!={"family":row.kind,"plan":row.plan} or not row.has("activation")): return false
			var key := JSON.stringify([_version_key("action",id,actor),row.term,row.revision])
			var signed: Dictionary = _history.get(key,{})
			if signed.get("qualification_choice",{}).get("first_step",0)!=row.get("first_step",0): return false
	for key in _votes:
		for actor in _votes[key]:
			if not _matches_version("transfer",key,actor,_votes[key][actor]) or _votes[key][actor].get("pair",[]).size()!=2: return false
	for key in _delegations:
		if not _matches_version("delegate",key,_delegations[key].actor,_delegations[key]): return false
	for item in _versions.values(): _note_expiry(item.until)
	return true

func reconcile() -> bool:
	for id in _choices:
		for row in _choices[id].values():
			if not _staff.call("original",row.actor,row.term,{"at":row.at,"index":row.index}): return false
	return true

func reconcile_qualification_work(point: Dictionary, verify: Callable, paid_work: Callable, old_resources: Callable, history_only: bool) -> String:
	for signed in _history.values():
		if signed.has("qualification_proofs") and not _qualification_signature(signed,point,verify):
			return "invalid_signed_qualification"
	for ref in _pending.values():
		var work: Dictionary = paid_work.call(point,ref.attempt,ref.action,ref.step)
		if work.is_empty():
			return "missing_original_work"
		if not ref.has("qualification_proofs") and not history_only and work.get("purpose")!="signal":
			var issue := _old_work_requirements(ref,work,point,old_resources)
			if issue!="": return issue
		if not _qualification_proofs(ref,point,verify):
			return "invalid_pending_qualification"
	for paid in _attempts.values():
		if paid is Dictionary and paid.has("scope") and not _qualification_proofs(paid.scope,point,verify):
			return "invalid_paid_qualification"
	return ""

func _old_work_requirements(ref: Dictionary, work: Dictionary, point: Dictionary, old_resources: Callable) -> String:
	# Require evidence only for people and alternatives actually used by
	# this expense. An unused allowance is not professional work.
	var signatures := {}
	for actor in ref.signers:
		var row: Dictionary = _choices.get(ref.action,{}).get(actor,{})
		if row.get("term")!=ref.signers[actor] or row.get("kind")!=work.family:
			return "missing_original_work_signer"
		for item in ref.items.values():
			if item.actor==actor and item.revision!=row.revision:
				return "changed_old_work_signer"
		signatures[actor] = row
	var plan: Dictionary = work.get("plan",{})
	if work.has("motion"):
		var motion: Dictionary = work.motion
		plan = signatures.get(motion.actor,{}).get("plan",{})
		if plan.get("actor")!=motion.actor or plan.get("method")!=motion.method:
			return "missing_original_work_method"
		if plan.get("team",[]).size()!=motion.team.size() or not motion.team.all(func(actor): return actor in plan.team):
			return "different_original_work_team"
	var terms: Dictionary = _terms.call(work.family,plan.get("model",""),plan.get("method",""))
	if terms.is_empty() or ref.step<0 or ref.step>=terms.steps.size():
		return "missing_original_work_method"
	if not _roles(plan,plan.get("team",[])):
		return "different_original_work_team"
	for actor in plan.team:
		if not signatures.has(actor):
			return "missing_original_work_signer"
		if not _method_skills(actor,plan,terms,ref.step).is_empty():
			return "missing_original_qualification"
		var signed: Dictionary = signatures[actor]
		var allowance: Dictionary = signed.permission.get("partners",{})
		for other in plan.team:
			if other in signed.plan.team or other in allowance.get("people",[]):
				continue
			return "missing_original_partner_qualification"
	var resources := resources_for(plan,terms.steps[ref.step])
	if not resources.is_empty() and not old_resources.call(point,{"legacy_resources":resources,"at":ref.began}):
		return "missing_original_resource_allocation"
	return ""

func _qualification_signature(signed: Dictionary, point: Dictionary, verify: Callable) -> bool:
	var choice: Dictionary = signed.get("qualification_choice",{})
	if choice.is_empty() or not signed.qualification_proofs is Array:
		return false
	var plan: Dictionary = choice.plan
	var terms := {}
	if choice.family=="tool":
		var key := JSON.stringify([_version_key("action",plan.work,signed.actor),signed.term,signed.get("tool_origin")])
		var root: Dictionary = _history.get(key,{})
		var source: Dictionary = root.get("qualification_choice",{})
		if source.is_empty() or root.revision!=plan.root_revision or root.at>signed.at or root.until<signed.at: return false
		if source.family!=signed.tool_stage:
			if not _activated(root,signed.at,signed.get("tool_cut",0)): return false
			source = source.plan.get("then",{})
		if source.get("family")!=signed.tool_stage: return false
		var task := FieldChoice.terms(_terms,source.family,source.plan,plan.index)
		if task.is_empty() or task.version!=plan.version or task.scope.method!=plan.method or plan.index>=task.steps.size(): return false
		var item: Dictionary = task.steps[plan.index]
		if not item.get("reservable",false) or source.plan.get("tools",{}).get(plan.model)!=plan.slot: return false
		if item.get("tool")!=plan.model and plan.model not in item.get("tools",[]): return false
		if item.get("function",plan.model)!=plan.function: return false
		terms = _tool_terms(task,item)
	else:
		terms = FieldChoice.terms(_terms,choice.family,plan,maxi(choice.get("first_step",0),0))
	if terms.get("version")!=plan.get("version"):
		return false
	var first_step = choice.get("first_step")
	if not first_step is int or first_step< -1 or first_step>=terms.steps.size():
		return false
	var needed := []
	if first_step>=0:
		var skills := _method_skills(signed.actor,plan,terms,first_step)
		if not skills.is_empty():
			needed.append(skills)
	var found := []
	for basis in signed.qualification_proofs:
		if not basis is Dictionary or basis.get("actor")!=signed.actor or basis.get("method")!=terms.scope:
			return false
		if basis.get("origin",{}).get("at")!=signed.at or not verify.call(basis,point):
			return false
		found.append(basis.skills)
	return needed.size()==found.size() and needed.all(func(skills): return skills in found)

func _qualification_proofs(scope: Dictionary, point: Dictionary, verify: Callable) -> bool:
	var proofs = scope.get("qualification_proofs",[])
	if not proofs is Array:
		return false
	if not scope.has("qualification_use"):
		return proofs.is_empty()
	var use_data: Dictionary = scope.qualification_use
	if not use_data.get("plan") is Dictionary or not use_data.get("method") is Dictionary:
		return false
	var method: Dictionary = use_data.method
	var plan: Dictionary = use_data.plan
	if method.get("model")!=plan.get("model","") or method.get("version")!=plan.get("version"):
		return false
	var terms := FieldChoice.terms(_terms,method.get("family",""),plan,scope.step)
	if terms.get("scope")!=method or scope.step<0 or scope.step>=terms.steps.size() or not plan.get("team") is Array:
		return false
	var expected := []
	var submitted := []
	for actor in plan.team:
		if not scope.signers.has(actor):
			return false
		var skills := _method_skills(actor,plan,terms,scope.step)
		var direct := [actor,skills]
		if not skills.is_empty() and direct not in expected:
			expected.append(direct)
		var revision = scope.get("signature_revisions",{}).get(actor)
		if not revision is int:
			return false
		for item in scope.items.values():
			if item.actor==actor and item.revision!=revision:
				return false
		var key: String = JSON.stringify([_version_key("action",scope.action,actor),scope.signers[actor],revision])
		var original: Dictionary = _history.get(key,{})
		var choice: Dictionary = original.get("qualification_choice",{})
		if choice.is_empty() or original.at>scope.began or original.until<scope.began:
			return false
		if choice.family!=method.family and choice.plan.get("then",{}).get("family")==method.family:
			if not _activated(original,scope.began,scope.began_seq): return false
		if choice.family!=method.family and not _signed_segment(original,method,plan):
			return false
		if choice.family==method.family and scope.step<choice.get("first_step",0):
			return false
		for other in plan.team:
			if other in choice.plan.team or other in choice.partners.get("people",[]):
				continue
			if not choice.partners.has("skill"):
				return false
			var required := [other,[choice.partners.skill]]
			if required not in expected:
				expected.append(required)
	for basis in proofs:
		if not basis is Dictionary or not basis.get("until") is int or not basis.get("origin") is Dictionary:
			return false
		if basis.get("actor") not in scope.signers or basis.get("method")!=method or basis.until<scope.until or basis.origin.get("at")!=scope.began:
			return false
		if not verify.call(basis,point):
			return false
		submitted.append([basis.actor,basis.skills])
	return expected.size()==submitted.size() and expected.all(func(requirement): return requirement in submitted)

func _activated(original: Dictionary, at: int, seq: int) -> bool:
	if not original.has("activation") or original.activation[0]>seq: return false
	for receipt in _attempts.values():
		if receipt is Dictionary and receipt.get("effect")==original.activation:
			return receipt.at<=at and receipt.get("participation",{}).get("result")=="completed"
	return false

static func _signed_segment(original: Dictionary, method: Dictionary, plan: Dictionary) -> bool:
	var interaction: Dictionary = original.get("interaction",{})
	var last: Dictionary = original.get("qualification_choice",{}).get("plan",{}).get("then",{})
	if last.get("family")==method.family and last.get("plan")==plan: return true
	if method.family=="interaction": return interaction.get("opening")==plan
	var leg: Dictionary = interaction.get("approach",{})
	return method.family=="walk" and not leg.is_empty() and leg.route==plan.get("route") and leg.method==plan.method and leg.formation==plan.get("formation") and plan.team==[original.actor]

static func _roles(plan: Dictionary, team: Array) -> bool:
	if team.is_empty() or not plan.get("roles",{}) is Dictionary or not plan.get("operators",{}) is Dictionary: return false
	for actor in plan.get("roles",{}):
		if actor not in team: return false
	for actor in plan.get("operators",{}).values():
		if actor not in team: return false
	for role in ["operator","examiner","receiver","recipient"]:
		if plan.has(role) and plan[role] not in team: return false
	return true

static func resources_for(plan: Dictionary, current: Dictionary) -> Array:
	var resources := []
	for name in ["slot","item","station","socket","tractor","obstacle","patient"]:
		if plan.has(name): resources.append(plan[name])
	for field in ["tool","material"]:
		for item in current.get(field+"s",[]): resources.append(plan.get(field+"s",{}).get(item,""))
		if current.has(field): resources.append(plan.get(field+"s",{}).get(current[field],""))
	return resources

static func _conditions(condition: Dictionary, deadlines: Array) -> bool:
	if condition.has("at"):
		if not condition.at is int: return false
		deadlines.append(condition.at)
		return true
	for op in ["any","all","sequence"]:
		if not condition.has(op): continue
		if not condition[op] is Array or condition[op].is_empty(): return false
		for item in condition[op]:
			if not item is Dictionary or not _conditions(item,deadlines): return false
		return true
	var allowed := {"message":["actor","text","part","version","channel"],"action_trace":["action","step","outcome"],
		"signal_cue":["actor","signal","step","action","slot","risk"],"judgement":["actor","action","step","risk"]}
	var fields: Array = allowed.get(condition.get("kind"),[])
	if fields.is_empty(): return false
	var matchers: Dictionary = condition.get("equals",{})
	if not matchers.keys().all(func(k): return k in fields): return false
	return matchers.has("action") if condition.kind=="action_trace" else matchers.has("actor") and matchers.size()>1

func status(id: String, plan: Dictionary, index: int, at: int) -> String:
	for actor in plan.team:
		var row: Dictionary = _choices.get(id,{}).get(actor,{})
		if row.is_empty():
			var last: Dictionary = _versions.get(_version_key("action",id,actor),{})
			if last.get("reply")=="withdrawn": return "withdrawn"
			return "waiting" if last.is_empty() else "expired"
		if row.until<at: return "expired"
		if not _continues(row): return "lost_authority"
	if step(id,plan,index,at).is_empty(): return "outside_permission"
	return "authorized"

# A revision can narrow a limit but cannot erase prior expenditure. One
# attempt is charged once, even if an interval closes in several slices.
func quote(id: String, plan: Dictionary, index: int, attempt: String, demands: Dictionary, prior := {}, replacing := "") -> Dictionary:
	var scope := step(id,plan,index,_facts.cursor().at) if prior.is_empty() or prior==plan else exchange(id,prior,plan,index,_facts.cursor().at)
	if scope.is_empty(): return {}
	if replacing!="":
		var original: Dictionary = _pending.get(replacing,{})
		if original.get("action")!=id or original.step!=index or original.get("qualification_use",{}).get("plan")!=prior: return {}
		scope.replacing = replacing
	return _quote_scope(id,index,attempt,demands,scope)

func signal_quote(item: Dictionary, duration: int) -> Dictionary:
	var row: Dictionary = _choices.get(item.id,{}).get(item.actor,{})
	if row.get("term")!=item.term or row.get("ended",false) or row.get("paused",false): return {}
	var demands := {}
	demands[item.actor] = {"us":duration}
	var appointments := {}
	appointments[item.actor] = item.term
	return _quote_scope(item.id,item.payload.step,item.key,demands,{"signers":[item.actor],"appointments":appointments,"until":item.until,"purpose":"signal"})

func _quote_scope(id: String,index: int,attempt: String,demands: Dictionary,scope: Dictionary) -> Dictionary:
	var items := {}
	for actor in scope.signers:
		var row: Dictionary = _choices[id][actor]
		var limits: Dictionary = row.permission.get("limits",{})
		for unit in demands.get(actor,{}):
			var amount = demands[actor][unit]
			if not _bounded(amount): return {}
			if row.has("interaction") and not limits.has(unit) and amount>0: return {}
			var tag := JSON.stringify([id,actor,row.term,unit])
			var cap = limits.get(unit,9223372036854775807)
			if row.has("interaction"): cap = min(cap,row.interaction.limits.get(unit,cap))
			items[tag] = {"key":tag,"amount":amount,"unit":unit,"limit":cap,"actor":actor,"revision":row.revision}
	var ref := {"action":id,"step":index,"began":_facts.cursor().at,"attempt":attempt,"items":items,"until":scope.until,"signers":scope.appointments}
	if scope.has("replacing"): ref.replacing = scope.replacing
	if scope.get("purpose") in ["opening","approach"]: ref.segment = scope.purpose
	if scope.get("purpose")=="signal":
		ref.purpose = "signal"
	if scope.has("qualification_proofs"):
		ref.qualification_proofs = scope.qualification_proofs.duplicate(true)
		ref.allocations = scope.allocations.duplicate(true)
		ref.assignment_origin = scope.assignment_origin.duplicate(true)
		ref.began_seq = _facts.cursor().seq
		ref.qualification_use = {"method":scope.qualification_method.duplicate(true),"plan":scope.intent.duplicate(true)}
		if scope.has("exchange_from"):
			ref.qualification_use.exchange_from = scope.exchange_from.duplicate(true)
		ref.signature_revisions = {}
		for actor in scope.signers:
			ref.signature_revisions[actor] = _choices[id][actor].revision
	if not scope.get("rear",{}).is_empty():
		ref.rear = scope.rear.signatures.duplicate(true)
		ref.rear_basis = scope.rear.bases.duplicate(true)
	if not disallowed({attempt:ref}).is_empty(): return {}
	_quotes[attempt] = ref
	return {"attempt":attempt}

func disallowed(refs: Dictionary) -> Dictionary:
	var totals := _spent.duplicate()
	var denied := {}
	for key in _pending:
		for item in _pending[key].items.values():
			totals[item.key] = totals.get(item.key,0)+item.amount
	# Only the remaining quantity reserved by the same action at this instant
	# can pass to the next lease. D2 excludes two successors of one lease.
	var used := {}
	for handle in refs:
		var next: Dictionary = refs[handle]
		if not next.has("replacing"): continue
		var prior: Dictionary = _pending.get(next.replacing,{})
		if prior.is_empty() or used.has(next.replacing) or prior.action!=next.action or prior.step!=next.step:
			denied[handle] = true
			continue
		used[next.replacing] = true
		for tag in next.items:
			if not prior.items.has(tag): continue
			var old: Dictionary = prior.items[tag]
			var left: int = maxi(0,old.amount-(_facts.cursor().at-prior.began)) if old.unit=="us" else old.amount
			totals[tag] -= mini(left,next.items[tag].amount)
	for handle in refs:
		var ref: Dictionary = refs[handle]
		if ref.until<_facts.cursor().at or _attempts.has(ref.attempt) or _pending.has(ref.attempt):
			denied[handle] = true
			continue
		for item in ref.items.values():
			if _choices.get(ref.action,{}).get(item.actor,{}).get("revision")!=item.revision or totals.get(item.key,0)+item.amount>item.limit:
				denied[handle] = true
				break
	var batch := totals.duplicate()
	for handle in refs:
		if denied.has(handle): continue
		for item in refs[handle].items.values(): batch[item.key] = batch.get(item.key,0)+item.amount
	for handle in refs:
		for item in refs[handle].items.values():
			if batch.get(item.key,0)>item.limit: denied[handle] = true
	return denied

func hold(ref: Dictionary) -> bool:
	if ref.is_empty() or not _quotes.has(ref.attempt): return false
	ref = _quotes[ref.attempt]
	if _pending.has(ref.attempt): return _pending[ref.attempt]==ref
	if not disallowed({ref.attempt:ref}).is_empty(): return false
	_pending[ref.attempt] = ref.duplicate(true)
	return true

func settle_cost(attempt: String, actual: Dictionary, effect := [], participation := {}) -> bool:
	if _attempts.has(attempt): return _attempts[attempt].get("actual")==actual and _attempts[attempt].get("effect")==effect and _attempts[attempt].get("participation",{})==participation
	if not _pending.has(attempt): return false
	var ref: Dictionary = _pending[attempt]
	for item in ref.items.values():
		var used = actual.get(item.actor,{}).get(item.unit,0)
		if not _bounded(used) or used>item.amount: return false
	for item in ref.items.values():
		_spent[item.key] = _spent.get(item.key,0)+actual.get(item.actor,{}).get(item.unit,0)
	_pending.erase(attempt)
	_attempts[attempt] = {"participation":participation.duplicate(true),"actual":actual.duplicate(true),"scope":ref,"effect":effect.duplicate(),"at":_facts.cursor().at}
	_dirty[ref.action] = true
	return true

func cost_port(caller: String):
	if caller=="D2": return assess_batch
	return {"segment":segment_cost,"quote":quote,"hold":hold,"settle":settle_cost,"current":expense_current,"signal":signal_quote}

# Only B1 can bind the single accepted attempt. Never return an arbitrary
# actor's channel grant or allow E3 to replace a sentence after recognition.
func can_finish(key: String, attempt: String) -> bool:
	return _attempts.get("send/"+key)==attempt and not send_permit(key,attempt).is_empty()

func send_permit(key: String, attempt: String) -> Dictionary:
	var tag := "send/"+key
	var prior: String = _attempts.get(tag,"")
	if prior!="" and prior!=attempt: return {}
	for event in events():
		if event.key!=key or event.op!="send": continue
		var data: Dictionary = event.payload.message.duplicate(true)
		data.id = key
		data.until = mini(event.until,data.get("until",event.until))
		if data.until<=_facts.cursor().at: return {}
		var evidence: Dictionary = _choices[event.id][event.actor].get("mark_evidence",{})
		if data.kind=="mark" and evidence.get("until",0)<=_facts.cursor().at: return {}
		if attempt!="": _attempts[tag] = attempt
		return {"valid":true,"evidence":evidence.duplicate(true),"actor":event.actor,"term":event.term,"until":data.until,"message":data}
	return {}

func field_cost(id: String, step_index: int, plan: Dictionary, charge: Dictionary, needs: Dictionary, stations: Dictionary) -> bool:
	var ref: Dictionary = _quotes.get(charge.get("attempt",""),{})
	if ref.get("action")!=id or ref.step!=step_index or ref.began!=_facts.cursor().at: return false
	if ref.get("qualification_use",{}).get("plan")!=plan: return false
	var physical := []
	for actor in plan.team:
		var station: Dictionary = stations[actor]
		var scope := allocation(id,plan,step_index,station,_facts.cursor())
		if scope.is_empty() or scope.assignment_origin!=ref.assignment_origin: return false
		for target in physical_resources(station):
			if target not in physical: physical.append(target)
		for decision in scope.allocations:
			if decision not in ref.allocations: ref.allocations.append(decision)
		ref.until = mini(ref.until,scope.until)
	ref.physical = physical
	for actor in needs:
		var row: Dictionary = _choices.get(id,{}).get(actor,{})
		if row.is_empty() or ref.signature_revisions.get(actor)!=row.revision: return false
		for unit in needs[actor]:
			var tag := JSON.stringify([id,actor,row.term,unit])
			if ref.items.get(tag,{}).get("amount",-1)<needs[actor][unit]: return false
	return true

func assess_batch(refs: Dictionary) -> Dictionary:
	var batch := {}
	var denied := {}
	for handle in refs:
		var key: String = refs[handle].attempt
		if _quotes.has(key): batch[handle] = _quotes[key]
		else: denied[handle] = true
	denied.merge(disallowed(batch))
	return denied

func backup(id: String, operator: String, plan: Dictionary) -> Dictionary:
	var row: Dictionary = _choices.get(id,{}).get(operator,{})
	if row.is_empty() or row.permission.get("backup")!=plan.get("backup"): return {}
	var permit: Dictionary = row.permission.backup.duplicate(true)
	permit.actor = operator
	permit.term = row.term
	permit.until = mini(permit.until,row.until)
	permit.authorization = _version_key("action",id,operator)
	permit.revision = row.revision
	return permit

func check_backup(permit: Dictionary, at: int) -> bool:
	var record: Dictionary = _versions.get(permit.get("authorization",""),{})
	if record.get("reply")!="recorded" or record.revision!=permit.get("revision") or record.term!=permit.term: return false
	if permit.term!=_term(permit.actor) or at>=permit.until or at>record.until: return false
	var choice: Dictionary = record.request[1].get("backup",{})
	for field in ["channel","target","modes","risk"]:
		if choice.get(field)!=permit.get(field): return false
	return choice.get("remaining",0)>=permit.remaining and choice.get("time",0)>=permit.time

func subscriptions() -> Array:
	var list := []
	for id in _choices:
		for row in _choices[id].values():
			list.append({"id":id,"actor":row.actor,"term":row.term,"role":row.role,"revision":row.revision,
				"versions":row.get("participated",[row.plan.get("revision",1)]).duplicate(),"start":row.start,"until":row.until})
	return list

func paused(id: String, team: Array) -> bool:
	for row in _choices.get(id,{}).values():
		if row.actor in team and not row.get("ended",false) and row.get("paused",false): return true
	return false

# Each departing carrier must have chosen to pass the load to these partners.
# No incoming signer can grant that choice on the departing person's behalf.
func exchange(id: String, old: Dictionary, replacement: Dictionary, index: int, at: int) -> Dictionary:
	if old.get("patient")!=replacement.get("patient") or old.method!=replacement.method or _purpose(old)!=_purpose(replacement): return {}
	if old.has("label") and (not replacement.has("label") or replacement.revision<=old.revision or old.model!=replacement.model or old.get("handover",[])!=replacement.team): return {}
	var result := step(id,replacement,index,at)
	if result.is_empty(): return {}
	result.start_before = mini(result.start_before,start_before(id,old))
	result.exchange_from = old
	var rows: Dictionary = _choices.get(id,{})
	for actor in old.team:
		if actor in replacement.team: continue
		var row: Dictionary = rows.get(actor,{})
		if row.is_empty() or not _continues(row) or row.until<at or row.plan!=old: return {}
		if row.permission.get("handover",[])!=replacement.team: return {}
		var scope := _task(actor,_term(actor),id,old,old.get("patient",old.get("subject","")),at)
		if not scope.ok or not _assignments(scope.allocations,result.allocations): return {}
		result.until = mini(result.until,mini(row.until,scope.until))
		result.signers.append(actor)
		result.appointments[actor] = row.term
	return result

func support(id: String, plan: Dictionary, index: int, now: int) -> bool:
	# Retaining an existing physical hold requires no new assessment or signal.
	for actor in plan.team:
		var row: Dictionary = _choices.get(id,{}).get(actor,{})
		if row.is_empty() or not owner(id,actor,row.term) or row.until<now or _purpose(row.plan)!=_purpose(plan): return false
		if not _task(actor,_term(actor),id,plan,plan.get("patient",plan.get("subject","")),now).get("ok",false): return false
	return true

func end_exchange(id: String, plan: Dictionary) -> void:
	adopt_scope(id,plan)
	for row in _choices.get(id,{}).values():
		row.erase("retaining")
		if row.actor not in plan.team: row.ended = true

func resume_control(id: String,actor: String,term: int,revision: int,request: Dictionary) -> bool:
	var row: Dictionary = _choices.get(id,{}).get(actor,{})
	if not owner(id,actor,term) or not row.get("manual_pause",false): return false
	var original: Dictionary = row.get("root_plan",row.plan)
	if request.get("plan",original)!=original or request.get("choice",row.permission)!=row.permission: return false
	if not suspend(id,actor,term,revision,row.plan,"resume"): return false
	row.erase("manual_pause")
	row.erase("paused")
	_versions[_version_key("action",id,actor)].resume_control = request.duplicate(true)
	return true

func specialist(id: String,actor: String,term: int,revision: int,op: String,request: Dictionary) -> String:
	var row: Dictionary = _choices.get(id,{}).get(actor,{})
	if not row.has("activation") or not owner(id,actor,term): return ""
	if op=="resume":
		if not resume_control(id,actor,term,revision,request): return ""
	elif not suspend(id,actor,term,revision,row.plan,op): return ""
	return row.kind

func suspend(id: String, actor: String, term: int, revision: int, plan: Dictionary, op: String) -> bool:
	var row: Dictionary = _choices.get(id,{}).get(actor,{})
	if not owner(id,actor,term) or _purpose(row.plan)!=_purpose(plan) or actor not in plan.team: return false
	if not _newer("action",id,{"actor":actor,"term":term},revision): return false
	var key := _version_key("action",id,actor)
	var previous: Dictionary = _versions[key]
	previous.revision = revision
	previous.op = op
	previous.reply = "recorded"
	row.paused = true
	row.manual_pause = true
	row.control_revision = revision
	_dirty[id] = true
	_clock.earlier("received",_facts.cursor().at,{})
	return true

func adopt_scope(id: String, plan: Dictionary) -> void:
	for actor in plan.team:
		var row: Dictionary = _choices.get(id,{}).get(actor,{})
		if row.is_empty(): continue
		var versions: Array = row.get_or_add("participated",[row.plan.get("revision",1)])
		var generation: int = plan.get("revision",1)
		if generation not in versions: versions.append(generation)

func expense_current(attempt: String) -> bool:
	var ref: Dictionary = _pending.get(attempt,{})
	if ref.is_empty() or ref.until<_facts.cursor().at: return false
	for actor in ref.get("signature_revisions",{}):
		# An outgoing operator attests to the handover, never to later work.
		var qualification: Dictionary = ref.get("qualification_use",{})
		if qualification.has("exchange_from") and actor not in qualification.plan.team: continue
		var current: Dictionary = _choices.get(ref.action,{}).get(actor,{})
		if current.get("retaining",{}).get("revision")==ref.signature_revisions[actor]: current = current.retaining
		if ref.has("segment") or ref.get("qualification_use",{}).get("method",{}).get("family")=="interaction":
			if current.get("revision")!=ref.signature_revisions[actor] or not owner(ref.action,actor,ref.signers[actor]): return false
	for item in ref.items.values():
		var row: Dictionary = _choices.get(ref.action,{}).get(item.actor,{})
		if row.get("retaining",{}).get("revision")==item.revision: row = row.retaining
		if row.get("term")!=ref.signers.get(item.actor) or row.get("ended",false): return false
		var limits: Dictionary = row.permission.get("limits",{})
		if not limits.has(item.unit): continue
		var total = _spent.get(item.key,0)
		for hold_ref in _pending.values():
			total += hold_ref.items.get(item.key,{}).get("amount",0)
		if total>min(limits[item.unit],row.get("interaction",{}).get("limits",{}).get(item.unit,limits[item.unit])): return false
	return true

func prior_decision(id: String, revision: int, op: String, request: Dictionary, grant: Dictionary) -> String:
	var prior: Dictionary = _versions.get(_version_key("action",id,grant.actor),{})
	if prior.get("term")!=grant.term or prior.revision<revision: return ""
	if prior.revision!=revision: return "obsolete"
	if prior.get("op")=="decline":
		return prior.reply if op=="decline" and prior.get("invitation")==request.get("invitation") else "conflict"
	if prior.get("op")=="resume" and prior.has("resume_control"):
		if op!="resume": return "conflict"
		return "recorded" if prior.resume_control==request else "conflict"
	if prior.get("op") in ["support","pause_hold","pause"]: return "recorded" if prior.op==op else "conflict"
	var plan: Dictionary = request.get("plan",{}) if op in ["agree","resume","handover","take_over"] else {}
	var choice: Dictionary = request.get("choice",{}) if not plan.is_empty() else {}
	return prior.reply if prior.get("op")==op and prior.request==[plan,choice] else "conflict"

func trace_scope(id: String, actor: String, term: int) -> Dictionary:
	var row: Dictionary = _choices.get(id,{}).get(actor,{})
	if row.get("term")!=term or term!=_term(actor): return {}
	return {"after":row.start,"filter":{"action":id,"versions":row.get("participated",[row.plan.get("revision",1)]).duplicate()}}

func seat_budget(id: String, action: String, plan: Dictionary, index: int, duration: int, step_rule: Dictionary) -> Dictionary:
	if duration<=0: return {}
	var operator: String = plan.get("operators",{}).get(index,plan.get("operator",plan.team.front()))
	var needs := {}
	for actor in plan.team:
		needs[actor] = {"us":duration}
		if actor==operator and step_rule.has("cost"):
			needs[actor].charge = step_rule.cost
			if step_rule.has("tool"): needs[actor]["tool/"+step_rule.tool] = step_rule.cost
	return quote(action,plan,index,id,needs)

func performed() -> Dictionary:
	var rows := {}
	for key in _attempts:
		var bill = _attempts[key]
		if not bill is Dictionary or not bill.has("actual"): continue
		var scope: Dictionary = bill.scope
		var efforts := {}
		for actor in bill.actual:
			var amount: Dictionary = bill.actual[actor]
			if amount.get("us",0)>0 or amount.get("charge",0)>0 or not bill.effect.is_empty():
				efforts[actor] = {"us":amount.get("us",0),"charge":amount.get("charge",0)}
		if efforts.is_empty(): continue
		rows[key] = {"action":scope.action,"step":scope.step,"start":scope.began,"at":bill.at,
			"people":efforts,"effect":bill.effect.duplicate(),"duty":scope.get("qualification_use",{}).get("plan",{}).get("duty","")}
		rows[key].merge(bill.get("participation",{}))
	return {"rows":rows}

static func _actual(plan: Dictionary, method: String, subject: String) -> Dictionary:
	var result := plan.duplicate()
	result.method = method
	result.subject = subject
	return result

# The root remains the single signature, budget and duty. Only the active
# segment is exposed to the specialist, after a confirmed final control.
func continue_work(id: String, plan: Dictionary, receipt: Dictionary) -> bool:
	if receipt.get("at")!=_facts.cursor().at or not plan.has("then"): return false
	for actor in plan.team:
		var row: Dictionary = _choices.get(id,{}).get(actor,{})
		if row.get("plan")!=plan or not owner(id,actor,row.term) or row.get("paused",false): return false
	for actor in plan.team:
		var row: Dictionary = _choices[id][actor]
		_signed(id,row).activation = receipt.effect.duplicate()
		row.root_plan = row.plan
		row.activation = receipt.effect.duplicate()
		row.kind = plan.then.family
		row.plan = plan.then.plan.duplicate(true)
		row.until = mini(row.until,row.plan.until-1)
		_dirty[id] = true
	_clock.earlier("received",receipt.at,{})
	return true

func proposal(id: String, recipient: String, grant: Dictionary) -> String:
	var row: Dictionary = _choices.get(id,{}).get(grant.actor,{})
	if row.get("kind")!="interaction" or row.plan.actor!=grant.actor or not owner(id,grant.actor,grant.term): return ""
	if row.until<_facts.cursor().at: return ""
	return FieldChoice.text(id,row.plan,recipient)

func _signed(id: String, row: Dictionary) -> Dictionary:
	return _history.get(JSON.stringify([_version_key("action",id,row.actor),row.term,row.revision]),{})

func locate(id: String, actor: String, revision: int, arrived := false) -> Dictionary:
	var row: Dictionary = _choices.get(id,{}).get(actor,{})
	if row.get("revision")!=revision or not row.has("interaction") or not owner(id,actor,row.term): return {}
	var now: int = _facts.cursor().at
	var selection: Dictionary = row.interaction
	if row.until<now or row.get("paused",false): return {}
	var local_plan: Dictionary = selection.get("opening",row.plan)
	var view: Dictionary = selection.view
	if selection.search!=null:
		var signed := _signed(id,row)
		if not signed.has("search_start"):
			if not arrived:
				return {"status":"approach","approach":selection.approach.duplicate(true),"until":row.until}
			signed.search_start = _facts.cursor().duplicate()
		if not signed.has("bound") or now>=signed.bound.view.until:
			var after: int = signed.get("bound",{}).get("view",{}).get("revision",row.start)
			var query := {"actor":actor,"term":row.term,"use":"later","after":after,"arrived":signed.search_start.at,"arrival_seq":signed.search_start.seq,"label":local_plan.label,"area":selection.search}
			query.through = _cue.call(actor,row.term,{}).get("position",0)
			view = personal_basis.call(query,now,{})
			if view.get("status")!="unique": return {"status":view.get("status","waiting"),"approach":selection.approach.duplicate(true),"until":row.until}
			if signed.has("bound"): signed.get_or_add("previous",[]).append(signed.bound)
			signed.bound = {"query":query,"at":now,"view":view}
		view = signed.bound.view
		if now>=view.until: return {}
	return {"status":"ok","at":view.at,"sample":view.get("sample",{}).duplicate(),"location":view.location.duplicate(),"sides":selection.sides.duplicate(),
		"parts":row.permission.get("parts",{}).duplicate(true),"approach":selection.approach.duplicate(true),
		"until":row.until,"switch":row.permission.get("switch",false)}

# The requester cannot name a package. D2 can only project the currently
# pending first use of this exact signature. A later stage reuses adoption.
func submission(id: String, actor: String, revision: int) -> Dictionary:
	var row: Dictionary = _choices.get(id,{}).get(actor,{})
	if row.get("revision")!=revision or not row.has("interaction") or not owner(id,actor,row.term): return {}
	var signed := _signed(id,row)
	if signed.has("adoption"): return {"adopted":signed.adoption.duplicate(),"term":row.term}
	var packets := []
	var until := mini(row.until+1,row.interaction.view.until)
	var route = row.plan.get("route") if row.kind=="walk" else row.interaction.approach.get("route")
	for src in [row.interaction.basis,row.interaction.get("invitation"),route]:
		if src==null: continue
		until = mini(until,src.until)
		var ref := {"observer":actor,"term":row.term,"run":_facts.cursor().run,"post":src.post,"work":src.work,
			"package":src.package,"generation":src.generation,"purpose":src.purpose,"uses":["basis"]}
		if ref not in packets: packets.append(ref)
	for ref in packets: ref.until = until
	return {"packets":packets,"until":until,"term":row.term}

func adopt_submission(id: String, actor: String, revision: int, cut: Dictionary, accepted: bool, inspected := []) -> bool:
	if _facts.cursor()!=cut: return false
	var ref := submission(id,actor,revision)
	if ref.is_empty(): return false
	if ref.has("adopted"): return true
	var row: Dictionary = _choices[id][actor]
	if not accepted:
		row.ended = true
		_dirty[id] = true
		_changed.call(id)
		return false
	if ref.until<=cut.at or inspected.size()!=ref.packets.size(): return false
	for i in inspected.size():
		if not inspected[i].has("through"): return false
		ref.packets[i].through = inspected[i].through
		if ref.packets[i]!=inspected[i]: return false
	var signed := _signed(id,row)
	signed.adoption = {"actor":actor,"term":row.term,"revision":revision,"action":id,"at":cut.at,"seq":cut.seq,"packets":ref.packets}
	return true

# Reapply the same duty to the physical resource, the control group and
# each real item. The declared subject may never relax a prohibition.
static func physical_resources(station: Dictionary) -> Array:
	return [station.resource,station.part,station.host,JSON.stringify(station.group)]

func allocation(id: String, plan: Dictionary, index: int, physical: Dictionary, cut: Dictionary, holding := false) -> Dictionary:
	if _facts.cursor()!=cut or not plan.has("label"): return {}
	var result := step(id,plan,index,cut.at,holding)
	if result.is_empty() and plan.team.size()==1:
		result = segment(id,plan.actor,"opening",index,cut.at)
		if result.get("intent")!=plan: return {}
	if result.is_empty(): return {}
	var method := FieldChoice.terms(_terms,"interaction",plan,index)
	var resources := resources_for(plan,method.steps[index])
	for key in ["resource","part","host"]:
		if physical.get(key,"")=="": return {}
		resources.append(physical[key])
	resources.append(JSON.stringify(physical.group))
	for actor in plan.team:
		var row: Dictionary = _choices[id][actor]
		for name in resources:
			var actual := _actual(plan,method.scope.method,plan.subject)
			var duty := _task(actor,row.term,id,actual,name,cut.at,method.risk,null,[physical.resource,physical.part,physical.host])
			if not duty.ok or not _assignments(duty.allocations,result.allocations): return {}
			result.until = mini(result.until,duty.until)
	return result

# An individual tool reservation is a choice about the real signed use,
# not an invented equipment job. It occupies no working hand.
func _tool_method(plan: Dictionary, term: int, now: int) -> Dictionary:
	var row: Dictionary = _choices.get(plan.work,{}).get(plan.actor,{})
	if row.get("revision")!=plan.root_revision or row.get("term")!=term or row.get("kind") not in ["rescue","interaction","equipment","vehicle"]: return {}
	if row.until<now or row.get("ended",false) or row.get("paused",false) or not _continues(row): return {}
	if row.plan.get("duty")!=plan.get("duty") or row.plan.get("duty_version")!=plan.get("duty_version"): return {}
	var work := FieldChoice.terms(_terms,row.kind,row.plan,plan.index)
	if work.is_empty() or work.scope.method!=plan.get("method") or plan.index>=work.steps.size(): return {}
	var phase: Dictionary = work.steps[plan.index]
	var operator: String = row.plan.get("operators",{}).get(plan.index,row.plan.get("operator",row.plan.team.front()))
	if row.kind=="vehicle": operator = preload("../resources/action_methods.gd").vehicle_operator(row.plan,plan.index)
	if operator!=plan.actor: return {}
	if not phase.get("reservable",false) or (phase.get("tool")!=plan.model and plan.model not in phase.get("tools",[])) or phase.get("function",plan.model)!=plan.function: return {}
	if row.plan.get("tools",{}).get(plan.model)!=plan.slot or plan.until>row.until+1: return {}
	return _tool_terms(work,phase)

static func _tool_terms(work: Dictionary,phase: Dictionary) -> Dictionary:
	return {"scope":work.scope,"version":work.version,"risk":work.risk,"steps":[{"skills":phase.get("skills",{}),"op":"reserve"}],"people":1,"roles":{},"signals":{}}

# Only an already signed step can be projected. Never use the requesting
# executor's own route, participant list, disposition or maximum risk.
func segment(id: String, actor: String, purpose: String, index: int, at: int) -> Dictionary:
	var row: Dictionary = _choices.get(id,{}).get(actor,{})
	if not row.has("interaction") or row.get("paused",false) or at!=_facts.cursor().at or not owner(id,actor,row.term) or row.until<at: return {}
	var selection: Dictionary = row.interaction
	var root := step(id,row.plan,selection.get("during",0),at)
	if root.is_empty(): return {}
	var plan := {}
	var kind := ""
	if purpose=="approach" and row.kind=="interaction" and not selection.approach.is_empty():
		kind = "walk"
		var leg: Dictionary = selection.approach
		var chosen: Dictionary = _terms.call(kind,"",leg.method)
		if chosen.is_empty(): return {}
		plan = {"team":[actor],"actor":actor,"method":leg.method,"version":chosen.version,"route":leg.route,"formation":leg.formation,
			"until":row.plan.until,"duty":row.plan.get("duty",""),"duty_version":row.plan.get("duty_version",0)}
	elif purpose=="opening" and selection.has("opening"):
		kind = "interaction"
		plan = selection.opening
	else: return {}
	var terms := FieldChoice.terms(_terms,kind,plan,index)
	if terms.is_empty() or index<0 or index>=terms.steps.size() or terms.people!=1 or terms.risk>row.permission.risk: return {}
	if terms.risk>minf(root.risk,selection.limits.get("risk",INF)) or at>=plan.until: return {}
	for role in terms.roles:
		if plan.get("roles",{}).values().count(role)<terms.roles[role]: return {}
	var bound := {"until":mini(row.until,plan.until-1),"proofs":[]}
	if not _include_qualification(bound,actor,row.term,_method_skills(actor,plan,terms,index),terms.scope,at): return {}
	var actual := _actual(row.plan,terms.scope.method,row.plan.subject) if kind=="walk" else _actual(plan,terms.scope.method,plan.subject)
	var duty := _task(actor,row.term,id,actual,"",at,terms.risk)
	if not duty.ok or _staff.call("current",actor,row.term,{})<0: return {}
	var basis: Dictionary = _staff.call("signature_basis",actor,row.term,{})
	if basis.is_empty(): return {}
	var signatures := {}
	var appointments := {}
	signatures[actor] = [row.term,row.revision]
	appointments[actor] = row.term
	return {"intent":plan.duplicate(true),"during":selection.get("during",0),"root_revision":row.plan.get("revision",1),"purpose":purpose,"signatures":signatures,"signers":[actor],"appointments":appointments,
		"risk":row.permission.risk,"until":mini(root.until,mini(bound.until,duty.until)),"start_before":mini(root.start_before,plan.until),
		"allocations":[],"assignment_origin":{"duty":duty.origin,"appointment":basis.through},"method_version":terms.version,
		"qualification_proofs":bound.proofs,"qualification_method":terms.scope}

func segment_cost(id: String, actor: String, purpose: String, index: int, attempt: String, demands: Dictionary, replacing := "") -> Dictionary:
	var scope := segment(id,actor,purpose,index,_facts.cursor().at)
	if scope.is_empty() or demands.keys()!=[actor]: return {}
	if replacing!="":
		var original: Dictionary = _pending.get(replacing,{})
		if original.get("action")!=id or original.step!=index or original.get("segment")!=purpose: return {}
		scope.replacing = replacing
	elif _facts.cursor().at>=scope.start_before: return {}
	return _quote_scope(id,index,attempt,demands,scope)
