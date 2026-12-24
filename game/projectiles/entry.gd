extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
var traffic = preload("traffic.gd").new()

func manifest() -> Dictionary:
	var matches := [{"source":"E2","use":"flight_match","version":2,"fields":["direct","delegations","balance"],"request":_match_request}]
	matches.append({"source":"E5","use":"flight_match","version":2,"fields":["direct","releases"],"request":_match_request})
	for source in ["H2","H4"]:
		matches.append({"source":source,"use":"flight_match","version":1,"fields":["direct"],"request":_match_request})
	return {"id":"H5","after":["E2","G3","H3","E5"],"schema":schema,"check":matches,
		"upgrade":{"prior":0,"call":prior},"history":effect_history,"before_end":traffic.before_end,
		"give":{"provenance":[["D3"],provenance],"contours":[["G3"],traffic.contours]},
		"needs":["E2.emission","E2.flight_history","E5.support_window","E2.layer","G3.flight_span","G6.propagation","E2.flight",{"name":"E2.portions","version":2},"E5.release_proof"]}

func _match_request() -> Dictionary:
	return {"point":_evidence_cut}

func reconcile(records: Dictionary,point: Dictionary) -> String:
	if not at_evidence(point): return "expired_flight_proof"
	var balance: Dictionary = records.E2.balance
	if balance.has("error"): return balance.error
	if balance.releases!=records.E5.releases: return "different_release_history"
	if not traffic.matches(balance,point): return "different_flight_slots"
	if not traffic.delegations_match(records.E2.delegations): return "different_cabin_delegations"
	for target in ["H2","H4","E5"]:
		if records.E2.direct.get(target)!=records[target].direct:
			return "unmatched_exposure/"+target
	return ""

func schema() -> Dictionary:
	return S.grant({"version":1},{"read":["kind"],"bounded":true,"propose":true,
		"partition":true,"issue":true,"process_origin":true,"contact_source":true,
		"emit":["sound","light","vibration"],"deliver":["H4","E5"]})

func ready() -> String:
	queue.before_reception(traffic.fields)
	queue.before_observation(traffic.fields)
	queue.before_observation(traffic.instrument_phase())
	return ""

func mount(_content: Dictionary) -> String:
	parts.H5 = traffic
	traffic.support = ports["E5.support_window"]
	return traffic.install(queue,take("G6.propagation"),take("E2.flight"),take("E2.portions"),ports["E5.release_proof"],ports["G3.flight_span"],ports["E2.layer"])


static func prior(point: Dictionary,_battle: String,_branch: String) -> Dictionary:
	return {"fragments":{"H5":{"absent":true,"through":point.seq}},"proof":{}}

func opening_empty(_key: String,data: Dictionary) -> bool:
	return _import_origin=="absent" and data.get("absent",false)

func restore_parts() -> String:
	if not previous.get("H5") is Dictionary or previous.H5.has("absent")!=(_import_origin=="absent"): return "unproved_flight_origin"
	return super.restore_parts()

func proof(_saved: Dictionary) -> Dictionary:
	var issue: String = traffic.before_end()
	return {} if issue=="" else {"error":issue}

func effect_history() -> Dictionary:
	if stage not in ["finished","history"]: return {"status":"forbidden"}
	var history: Dictionary = take("E2.flight_history")
	if history.has("error"): return history
	return traffic.history(history)

func provenance(root: Array, cut: Dictionary) -> Dictionary:
	var emission: Dictionary = take("E2.emission",[root,cut])
	if emission.is_empty(): return {}
	emission.work = "E3.equipment/"+emission.action[0]
	emission.erase("action")
	return emission
