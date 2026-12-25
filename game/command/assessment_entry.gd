extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D3","version":2,"upgrade":{"prior":1,"call":retained_fragments},"empty_from":{"D3":"B4"},"after":["E2"],
		"needs":["H4.consequences","E3.participation","H5.provenance","D5.responsibility","D5.qualification","E2.fact",{"name":"D5.assessment_proof","version":2},"B1.send","E1.opening","G6.task_conditions"],
		"schema":schema,
		"give":{"contributions":[["D4"],contributions],"assess":[["D4"],assess,2],"outcome_proof":[["D4"],outcome_proof,2],
			"criteria":[["D1","D4"],criteria_for,1,true]}}

const Assessment = preload("assessment.gd")
var _opening := {}
var _condition_version := 0

func mount(_content: Dictionary) -> String:
	parts.D3 = Assessment.new(take("E2.fact"))
	parts.D3.qualification = ports["D5.qualification"]
	_opening = take("E1.opening")
	_condition_version = take("G6.task_conditions").version
	return ""

func criteria_for(caller: String) -> Callable:
	return _criteria.bind(caller)

func _criteria(rule: Dictionary, duration_us: int, side: String, caller: String) -> Dictionary:
	var actor_side: String = _opening.side if caller=="D4" and side=="" else side
	if not _opening.zones_by_side.has(actor_side):
		return {"status":"invalid_side"}
	return Assessment.criteria(rule,_opening.zones_by_side[actor_side],duration_us,_condition_version)

func assess(duties: Dictionary,cut: Dictionary) -> Dictionary:
	var result: Dictionary = parts.D3.assess(duties,cut)
	if result.has("error") or not running(): return result
	for id in result.results:
		var duty: Dictionary = duties[id]
		if not duty.has("attempt") or not duty.active or duty.get("waiting",false) or duty.secret or cut.at>=duty.until: continue
		var current: Dictionary = result.results[id]
		if current.get("segment")!=duty.segment or duty.receiver.is_empty(): continue
		parts.D3.report(id,duty,current,take("B1.send"))
	return result

func outcome_proof(point: Dictionary, id: String, version: int, expected := {}) -> Dictionary:
	if not at_evidence(point): return {}
	var key := JSON.stringify([id,version])
	if not expected.is_empty():
		if expected.get("version")!=version or expected.at>point.at or expected.seq>point.seq: return {}
		for row in _evidence_own.D3.records:
			if row.id==id and row.result==expected: return expected.duplicate(true)
		return {}
	return _evidence_own.D3.intervals.get(key,{}).get("result",{}).duplicate()

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	var snapshot: Dictionary = take("D5.assessment_proof",[point])
	if snapshot.is_empty(): return "missing_mission_basis"
	var latest := {}
	for row in _evidence_own.D3.records:
		if not row is Dictionary or not row.get("result") is Dictionary or not row.has("id"): return "invalid_assessment"
		latest[row.id] = row.result
	if latest!=snapshot.results: return "unmatched_assessment"
	for id in snapshot.duties:
		var duty: Dictionary = snapshot.duties[id]
		var key := JSON.stringify([id,duty.version])
		var state: Dictionary = _evidence_own.D3.intervals.get(key,{})
		if state.get("result")!=latest.get(id): return "unmatched_interval"
		if duty.since>point.at:
			if not state.is_empty(): return "early_assessment"
			continue
		var issue: String = parts.D3.departure_basis(duty,state,point)
		if issue!="": return issue
	return ""

func schema() -> Dictionary:
	return S.grant({"version":2},{"read":S.LOCAL+["structure","hull","functions"],"receive":true,"propose":true,"bounded":true,"evidence":true})

# A role does not prove participation. A paid action does not prove an
# effect. Link them only at the frozen end point, and keep ambiguity.
func contributions(cut: Dictionary, own: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary(): return {"error":"unsettled_contributions"}
	var bodies: Dictionary = take("H4.consequences",[cut])
	var work: Dictionary = take("E3.participation",[cut])
	var duties: Dictionary = take("D5.responsibility",[cut])
	for source in [bodies,work,duties]:
		if source.has("error"): return source
	var ledger := {"people":{},"unknown":[],"amendments":[],"seen":{}}
	for row in duties.rows:
		if not own.has(row.person): continue
		var role := {"category":row.role,"at":row.until,"since":row.since,"version":row.version}
		_credit(ledger,row.person,["responsibility",row.segment],role)
	var effects := {}
	for key in work.rows:
		var bill: Dictionary = work.rows[key]
		for actor in bill.people:
			if not own.has(actor): continue
			var fact := {"category":"work","since":bill.start,"at":bill.at,"us":bill.people[actor].us,
				"role":"operator" if bill.get("operator")==actor else "participant","step":bill.step}
			if bill.has("method"): fact.method = bill.method
			fact.revision = bill.get("revision",1)
			if bill.has("result"):
				fact.result = bill.result
				if bill.result=="completed" and not bill.effect.is_empty():
					fact.operation = bill.operation
					fact.confirmed = bill.get("confirmed",bill.effect).duplicate()
			if bill.has("interruption"): fact.interruption = bill.interruption
			var portions := []
			for duty in duties.rows:
				if duty.id!=bill.get("duty","") or duty.person!=actor: continue
				var first := maxi(duty.since,bill.start)
				var last := mini(duty.until,bill.at)
				if last>first: portions.append({"since":first,"at":last,"version":duty.version,"role":duty.role})
			if not portions.is_empty(): fact.assignments = portions
			var paid = bill.effect if not bill.effect.is_empty() else key
			_credit(ledger,actor,["work",bill.action,paid,bill.step,bill.start,bill.at],fact)
		if not bill.effect.is_empty(): effects.get_or_add(JSON.stringify(bill.effect),[]).append(bill)
	var exposures := {}
	var revisions := {}
	for consequence in bodies.rows:
		var actor: String = consequence.actor
		if consequence.has("removed"):
			var removed: Dictionary = revisions.get([actor,consequence.removed],{})
			if not removed.is_empty():
				ledger.amendments.append({"origin":{"source":_source(["amendment",consequence.effect,actor])},
					"previous":[removed],"at":consequence.at})
			continue
		for aid in consequence.aid:
			for participant in aid.team:
				if not own.has(participant): continue
				_credit(ledger,participant,["care",consequence.effect,aid.action,aid.op],
					{"category":"care","operation":aid.op,"at":consequence.at,"revision":consequence.revision})
		var sources: Dictionary = exposures.get_or_add(actor,{})
		for root in consequence.roots:
			sources[JSON.stringify(root)] = root
		var changes := []
		for prior in consequence.corrects:
			var previous: Dictionary = revisions.get([actor,prior],{})
			changes.append(previous.duplicate() if not previous.is_empty() else {"unresolved":_source(["share",prior])})
		var reference := ["consequence",consequence.effect,actor]
		var version := {"source":_source(reference),"revision":consequence.revision}
		for share in consequence.sources: revisions[[actor,share]] = version
		if not changes.is_empty():
			ledger.amendments.append({"origin":version,"previous":changes,"at":consequence.at})
		if not consequence.fatal and not consequence.down: continue
		var category := "fatal" if consequence.fatal else "incapacitated"
		var outcome := {"category":category,"at":consequence.at,"revision":consequence.revision}
		if not changes.is_empty(): outcome.corrects = changes
		var direct := ""
		if changes.is_empty() and sources.size()==1 and consequence.roots.size()==1 and not own.has(actor):
			var root: Array = consequence.roots[0]
			var shot: Dictionary = take("H5.provenance",[root,cut])
			for bill in effects.get(JSON.stringify(root),[]):
				if shot.is_empty() or bill.action!=shot.work or bill.step!=shot.step or bill.get("method")!=shot.method: continue
				if bill.at!=shot.at or bill.get("automatic",true) or not bill.people.has(bill.operator): continue
				if not direct.is_empty():
					direct = ""
					break
				direct = bill.operator
		if own.has(direct):
			_credit(ledger,direct,reference,outcome)
		else:
			outcome.source = _source(reference)
			ledger.unknown.append(outcome)
	ledger.erase("seen")
	return ledger

func _source(reference: Array) -> String:
	return JSON.stringify([battle,branch,reference]).sha256_text()

func _credit(ledger: Dictionary, actor: String, reference: Array, fact: Dictionary) -> void:
	var id := _source(reference)
	var key := JSON.stringify([actor,id,fact.category])
	if ledger.seen.has(key):
		if ledger.seen[key]!=fact: ledger.error = "inconsistent_contribution"
		return
	ledger.seen[key] = fact
	var row := fact.duplicate(true)
	row.source = id
	ledger.people.get_or_add(actor,[]).append(row)
