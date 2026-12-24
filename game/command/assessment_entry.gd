extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D3","empty_from":{"D3":"B4"},"after":["E2"],
		"needs":["E2.fact","D5.assessment_proof"],
		"schema":schema,
		"give":{"assess":[["D4"],assess],"outcome_proof":[["D4"],outcome_proof]}}

func mount(_content: Dictionary) -> String:
	parts.D3 = preload("assessment.gd").new(take("E2.fact"))
	return ""

func assess(duties: Dictionary,cut: Dictionary) -> Dictionary:
	return parts.D3.assess(duties,cut)

func outcome_proof(point: Dictionary, id: String, version: int) -> Dictionary:
	if not at_evidence(point): return {}
	var key := JSON.stringify([id,version])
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
