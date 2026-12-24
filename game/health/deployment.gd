extends RefCounted
## H4 joins an exact personnel selection to the medical originals of its parent.
const Body = preload("body.gd")
var medical
var actors := {}
var bindings := {}
var previous := {}
var _arrivals := {}
var _anchors := {}
var withheld := {}
var _rear_applied := {}
var _own := []
var _start := 0
var _gap := 0
var _unresolved: Callable

func scope() -> Dictionary:
	return {"deployed":_own.duplicate(),"hosts":{}}

func open(content: Dictionary, selection: Dictionary, catalog, source: Callable, saved: Dictionary, restoring: bool) -> String:
	actors = selection.actors
	bindings = selection.profiles
	_arrivals = selection.reserves
	_own = selection.own
	medical = catalog
	var records := {}
	if source.is_valid():
		var selected: Dictionary = source.call()
		if selected.has("error"): return selected.error
		_start = selected.start
		_gap = content.modules.get("E1",{}).get("interval_us",0)
		if restoring: previous = selected.references
		else: records = selected.records
	if restoring:
		_anchors = saved.get("reserves",{}).duplicate(true)
		withheld = saved.get("withheld",{}).duplicate(true)
		for actor in withheld:
			var row: Dictionary = withheld[actor]
			if actors.get(actor)!=row.get("person") or row.person not in _own or row.body.profile!=bindings[actor] or row.get("prior")!=previous.get(row.person): return "invalid_medical_absence"
			if row.body.dead!=row.has("death_us") or (not row.body.dead and not row.pending and fit(Body.limits(row.body,medical.bodies[row.body.profile]))): return "invalid_medical_absence"
		_exclude()
		if _anchors.size()!=_arrivals.size() or not _anchors.has_all(_arrivals.keys()): return "missing_reserve_medical_basis"
		if saved.get("prior",{})!=previous: return "different_person_revision"
	var reserves: Dictionary = content.modules.get("C2",{}).get("reinforcements",{})
	var care = content.modules.get("H4",{}).get("rear_care",{})
	if not care is Dictionary or not care.keys().all(func(id): return id in selection.own): return "unknown_care_recipient"
	for id in care:
		if not care[id] is Array: return "invalid_aftercare"
		if not care[id].is_empty(): _rear_applied[id] = true
	for actor in actors:
		var id: String = actors[actor]
		var profile: String = bindings[actor]
		var row: Dictionary = reserves[actor].body if _arrivals.has(actor) else content.entities.C2[actor]
		if not medical.bodies.has(profile) or not medical.bodies[profile].poses.has(row.get("pose")) or row.get("mass",0)<=0:
			return "unbound_body/"+id
		if restoring:
			if _arrivals.has(actor) and not valid(actor,null,0): return "missing_reserve_medical_basis"
			continue
		var rule: Dictionary = medical.bodies[profile]
		var state := Body.initial(profile,medical.version)
		var pending := false
		if care.has(id) and records.get(id,{}).get("status")!="found": return "missing_care_basis/"+id
		if records.has(id):
			var record: Dictionary = records[id]
			previous[id] = record.get("revision","")
			if record.status=="found":
				if record.version!=1 or record.data.get("status") not in ["returned","awaiting_care"] or record.data.get("catalog")!=rule:
					return "unavailable_body/"+id
				state = record.data.body.duplicate(true)
				if state.profile!=profile or state.version!=medical.version or state.dead or not state.pressure.is_empty():
					return "incompatible_body/"+id
				var interval: int = _start-record.at
				if interval<0: return "foreign_medical_time"
				pending = record.data.status=="awaiting_care"
				Body.leave_field(state)
				_rebase(state)
				var treatment := _rear(state,rule,record,care.get(id,[]),pending)
				if treatment.has("error"): return treatment.error+"/"+id
				pending = treatment.pending
				Body.advance(state,rule,interval)
				Body.finish(state,rule)
				if state.dead:
					withheld[actor] = {"person":id,"prior":previous[id],"body":state,"pending":false,"death_us":record.at+state.death_at}
					continue
				_rebase(state)
			elif record.status!="unseen" or id in selection.returning: return "missing_person_revision/"+id
		var limits := Body.limits(state,rule)
		if pending or not fit(limits):
			if id not in _own: return "unfit_for_duty/"+id
			withheld[actor] = {"person":id,"prior":previous[id],"body":state,"pending":pending}
			continue
		if _arrivals.has(actor): _anchors[actor] = state
		else:
			row.injuries = state
			row.body_limits = {"physical":limits}
	_exclude()
	return ""

func _exclude() -> void:
	for actor in withheld:
		actors.erase(actor)
		bindings.erase(actor)
		_arrivals.erase(actor)

func _rear(state: Dictionary, rule: Dictionary, record: Dictionary, events, pending: bool) -> Dictionary:
	if not events is Array: return {"error":"invalid_aftercare"}
	var seen := {}
	for event in events:
		if not event is Dictionary or not event.get("before_us") is int or not event.get("source") is String or event.source=="": return {"error":"invalid_aftercare_source"}
		if seen.has(event.source): return {"error":"duplicate_aftercare"}
		seen[event.source] = true
		if event.before_us<0 or event.before_us>mini(_gap,_start-record.at): return {"error":"invalid_aftercare_time"}
		var at: int = _start-record.at-event.before_us
		if at<state.at: return {"error":"invalid_aftercare_time"}
		Body.advance(state,rule,at)
		Body.finish(state,rule)
		if state.dead: break
		if event.get("released",false)==true: pending = false
		elif not event.has("method"): return {"error":"missing_aftercare_effect"}
		if event.has("method"):
			var steps: Array = medical.methods.get(event.method,{}).get("steps",[])
			if not event.get("step") is int or event.step<0 or event.step>=steps.size() or not rule.zones.has(event.get("zone")): return {"error":"unknown_aftercare"}
			var step: Dictionary = steps[event.step]
			if step.op not in ["dress","recover"]: return {"error":"invalid_aftercare_step"}
			Body.care(state,event,step,at)
	return {"pending":pending}

func absence() -> Dictionary:
	var result := {}
	for actor in withheld:
		var row: Dictionary = withheld[actor]
		result[actor] = {"person":row.person,"pending":row.pending}
		if row.has("death_us"): result[actor].death_us = row.death_us
	return result

func _rebase(state: Dictionary) -> void:
	for key in state.support.keys():
		var aid: Dictionary = state.support[key]
		if not aid.has("custody") or aid.until<=state.at: state.support.erase(key)
		else: aid.until -= state.at
	state.at = 0
	state.last = []

func book(unresolved: Callable) -> Dictionary:
	_unresolved = unresolved
	return {"medical":medical,"bindings":bindings,"actors":actors,"previous":previous,"reserves":_anchors,"withheld":withheld,
		"attendance":attendance,"expected":expected,"seal":seal}

func expected(actor: String) -> bool:
	return _arrivals.has(actor)

static func fit(limits: Dictionary) -> bool:
	return limits.sensory.conscious and "move" not in limits.blocks

func issue(actor: String, at: int) -> Dictionary:
	var state: Dictionary = _anchors[actor].duplicate(true)
	var rule: Dictionary = medical.bodies[state.profile]
	Body.advance(state,rule,at)
	Body.finish(state,rule)
	var limits := Body.limits(state,rule)
	return {"eligible":fit(limits),"injuries":state,"body_limits":{"physical":limits}}

func _impaired(state: Dictionary, profile: Dictionary) -> bool:
	for chain in profile.functions.get("move",[]):
		for zone in chain:
			if state.regions.get(zone,{}).get("damage",0.0)>=profile.zones[zone].disable: return true
	return false

var _evaluated := {}
var _attendance := {}
var _bodies := {}

func attendance(reader, cut: Dictionary) -> Dictionary:
	if reader.cursor()!=cut: return {"error":"attendance_boundary"}
	if cut==_evaluated: return {"people":_attendance.duplicate(true)}
	var facts := {}
	var bodies := {}
	for actor in actors:
		var id: String = actors[actor]
		var current: Dictionary = reader.read(actor,["injuries"],cut)
		if current.status=="absent" and _arrivals.has(actor):
			if not _unresolved.call(actor,cut.at): return {"error":"missing_attendance"}
			var casualty: Dictionary = issue(actor,mini(_arrivals[actor],cut.at)).injuries
			if not casualty.dead: casualty = issue(actor,cut.at).injuries
			if casualty.get("dead",false):
				bodies[id] = casualty
				facts[id] = {"actor":actor,"status":"died_before_arrival","alive":false,"at":casualty.death_at,"death_at":casualty.death_at}
			else:
				facts[id] = {"actor":actor,"status":"not_arrived","unfit":not fit(Body.limits(casualty,medical.bodies[casualty.profile]))}
			continue
		var last := current
		if current.status=="retired": last = reader.last_present(actor,["injuries"])
		if last.status!="present" or not last.facts.has("injuries"): return {"error":"missing_attendance"}
		var state: Dictionary = last.facts.injuries.duplicate(true)
		var profile: Dictionary = medical.bodies[state.profile]
		if current.status=="retired":
			if not last.has("departure"): return {"error":"missing_departure/"+id}
			state = Body.after_handoff(last,profile,cut.at)
		else:
			Body.advance(state,profile,cut.at)
			Body.finish(state,profile)
		bodies[id] = state
		facts[id] = {"actor":actor,"status":current.status,"alive":not state.dead,"at":last.point.at}
		if last.has("departure"): facts[id].departure = last.departure
		if state.dead: facts[id].death_at = state.death_at
		var limits := Body.limits(state,profile)
		facts[id].mobile = "move" not in limits.blocks
		facts[id].limited = state.loss>=profile.effort_limit or _impaired(state,profile)
	_evaluated = cut.duplicate()
	_attendance = facts
	_bodies = bodies
	return {"people":facts.duplicate(true)}


func seal(reader, proof: Dictionary) -> Dictionary:
	var cut: Dictionary = reader.cursor()
	if proof.at!=cut.at or proof.seq!=cut.seq: return {"error":"attendance_boundary"}
	var observed := attendance(reader,cut)
	if observed.has("error"): return observed
	var records := {}
	for actor in withheld:
		var row: Dictionary = withheld[actor]
		var state: Dictionary = row.body
		var status := "awaiting_care" if row.pending else "returned"
		var data := {"body":state.duplicate(true),"catalog":medical.bodies[state.profile],"status":status,
			"battle":proof.battle,"branch":proof.branch,"seq":proof.seq}
		if state.dead:
			data.status = "dead"
			data.phase = "interval"
			data.death_us = row.death_us
		records[row.person] = {"op":"write","version":1,"prior":row.prior,"at":row.get("death_us",_start),
			"destination":"ended" if state.dead else "party","links":{},"data":data}
	for id in _own:
		if records.has(id): continue
		var verdict: Dictionary = proof.persons.get(id,{})
		var person: Dictionary = observed.people[id]
		var outcome = verdict.get("outcome")
		if person.status=="not_arrived":
			if outcome!="absent": return {"error":"unproven_attendance"}
			if previous[id]!="" and not _rear_applied.has(id):
				records[id] = {"op":"retain","prior":previous[id]}
				continue
		elif not person.alive and outcome!="dead": return {"error":"confirmed_casualty"}
		elif outcome not in ["returned","missing","dead"]: return {"error":"invalid_disposition"}
		var state: Dictionary = _anchors[person.actor].duplicate(true) if outcome=="absent" else _bodies[id].duplicate(true)
		Body.leave_field(state)
		var status: String = "returned" if outcome=="absent" else outcome
		if status=="returned" and verdict.get("care_required",false): status = "awaiting_care"
		var data := {"status":status,"body":state,"catalog":medical.bodies[state.profile],"battle":proof.battle,"branch":proof.branch,"seq":proof.seq}
		if outcome=="missing": data.care_required = verdict.care_required
		if outcome=="dead": data.phase = "battle" if state.dead else "extraction"
		records[id] = {"op":"write","version":1,"prior":previous[id],"at":_start if outcome=="absent" else _start+cut.at,
			"destination":"ended" if outcome=="dead" else "party","links":{},"data":data}
		if outcome=="missing": records[id].held = id
	for id in proof.suspended:
		var original: Dictionary = proof.suspended[id]
		var data: Dictionary = original.data.duplicate(true)
		if data.get("status")!="missing" or data.body.dead: return {"error":"invalid_suspended_body"}
		var returned: bool = proof.revealed[id]=="returned"
		data.status = ("awaiting_care" if data.care_required else "returned") if returned else "dead"
		data.erase("care_required")
		data.confirmed = {"battle":proof.battle,"branch":proof.branch,"seq":proof.seq}
		if not returned: data.phase = "extraction"
		# No intervening time is spent on this original. On return the
		# next deployment measures its gap from the announcement point.
		records[id] = {"op":"write","version":1,"prior":original.revision,"at":proof.end_us,
			"destination":"party" if returned else "ended","links":{},"data":data}
	return {"version":1,"battle":proof.battle,"branch":proof.branch,"at":proof.at,"seq":proof.seq,"records":records,"added":[]}

func valid(actor: String, state, at: int) -> bool:
	if at==0: state = _anchors.get(actor)
	elif state!=issue(actor,at).injuries: return false
	if not state is Dictionary or state.get("profile")!=bindings[actor] or state.get("version")!=medical.version or state.get("at")!=at: return false
	if not state.get("pressure") is Dictionary or not state.pressure.is_empty() or not state.get("regions") is Dictionary or not state.get("support") is Dictionary: return false
	if typeof(state.get("loss")) not in [TYPE_FLOAT,TYPE_INT] or not state.get("last") is Array or not state.get("revision") is int: return false
	var zones: Dictionary = medical.bodies[state.profile].zones
	for zone in state.regions:
		var wound = state.regions[zone]
		if not zones.has(zone) or not wound is Dictionary or not wound.get("sources") is Array: return false
		for field in ["damage","bleed","treated"]:
			if typeof(wound.get(field)) not in [TYPE_FLOAT,TYPE_INT]: return false
	for support in state.support.values():
		if not support is Dictionary or not zones.has(support.get("zone")) or not support.get("until") is int or typeof(support.get("amount")) not in [TYPE_FLOAT,TYPE_INT]: return false
	if at==0: return state.get("dead")==false
	return not fit(Body.limits(state,medical.bodies[state.profile]))
