extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D1","after":["C2"],
		"needs":["E2.read","E2.point","C2.term","C2.roster","C2.directory","B2.conscious","B2.profile","G6.visibility","E3.changed","D2.wait"],
		"schema":schema,
		"give":{"decision":[["E4","D5","E3"],decision],
			"choices":[["B4"],choices],
			"command":[["D5"],command],
			"reserve":[["D2"],reserve],
			"vehicle_material":[["H3"],vehicle_material],"work":[["E3"],work],
			"personal":[["B3","E3"],personal,1,true],
			"agreement":[["E3"],agreement],
			"consent":[["C1","C3"],consent,1,true],
			"eligibility":[["C4"],decision,1,true]}}

var _authority

func mount(_content: Dictionary) -> String:
	var roles = take("C2.roster")
	_authority = preload("personal_authority.gd").new(roles)
	parts["D1.feedback"] = _authority
	var rules = take("G6.visibility")
	parts["D1.command"] = preload("command_authority.gd").new(take("C2.directory"),roles,_authority,rules.rules.inherit_orders)
	parts.D1 = preload("consent.gd").new(take("E2.read",[{}]),running,decision,ports["C2.term"])
	queue.on_boundary(parts.D1.expire)
	return ""

func decision(proof: Dictionary,caller: String) -> Dictionary:
	if not running() or not approvals.has(caller): return {}
	var permit = approvals[caller].call(proof.duplicate(true))
	if not permit is Dictionary or permit.get("run") != run: return {}
	var actor: String = permit.get("observer","")
	var term: Dictionary = take("C2.term",[actor])
	if term.is_empty() or term.term != permit.get("term") or not take("B2.conscious",[actor]) or take("B2.profile",[actor]).is_empty(): return {}
	if not permit.get("until") is int or not permit.get("known",[]) is Array: return {}
	var limit := mini(term.get("until",9223372036854775807),permit.until)
	if not preload("../core/deadlines.gd").before(take("E2.point").at,limit): return {}
	return {"actor":actor,"term":term.term,"until":limit,"run":run,"known":permit.get("known",[]).duplicate()}

func vehicle_material(proof: Dictionary) -> Dictionary:
	var current := decision(proof,"C4")
	if current.is_empty(): return {}
	for material in current.known:
		if not material is Dictionary or material.get("kind")!="vehicle" or material.get("version")!=1: continue
		if material.get("ref")!=proof.get("ref") or not material.has("ref"): continue
		if material.get("actor")!=current.actor or material.get("term")!=current.term: return {}
		if not material.get("until") is int or material.until<=take("E2.point").at: return {}
		var result: Dictionary = material.duplicate(true)
		result.until = mini(result.until,current.until)
		return result
	return {}

func consent(proof: Dictionary, caller: String) -> Dictionary:
	return parts.D1.bind_decisions(proof,caller,ports["E3.changed"],ports["D2.wait"])

func choices() -> Callable:
	return parts["D1.command"].choices

func command():
	var policy = parts["D1.command"]
	return {"approves":policy.approves,"audit":policy.audit,"reject":policy.reject,"applicable":policy.applicable}

func reserve() -> Dictionary:
	return parts.D1.reservation_authority()

func work() -> Dictionary:
	return parts.D1.work_authority()

func personal(caller: String) -> Dictionary:
	if caller=="E3": return {"permits":_authority.permits}
	return {"collect":_authority.collect,"disclose":_authority.disclose}

func agreement() -> Callable:
	return parts.D1.agreement

func schema() -> Dictionary:
	return S.grant({"version":2,"fields":{"duties":{"type":TYPE_ARRAY}}},
		{"read":["identity","duties","reservation","body_limits"],"write":["duties"],"propose":true,"receive":true})
