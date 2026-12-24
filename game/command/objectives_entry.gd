extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"D4","version":2,"upgrade":{"prior":1,"call":retained_fragments},"empty_from":{"D4":"B4"},"after":["D3","D5","B3"],
		"needs":["D3.contributions","G6.visibility","E2.fact","E2.exit","E2.point","C2.participants","C2.battle_files","E3.extraction","E1.opening",{"name":"H4.attendance","version":2},"H3.evacuation","E5.carriers",{"name":"D3.assess","version":2},"D3.criteria",{"name":"D3.outcome_proof","version":2},{"name":"D5.progress","version":2}],
		"schema":schema,"roles":["conclusion"],
		"give":{"goals":[["B4"],goals.public_goals]}}

var goals = preload("objectives.gd").new()
var _rules := {}

func mount(_content: Dictionary) -> String:
	_rules = take("E1.opening")
	parts.D4 = goals
	var error: String = goals.install(take("G6.visibility"),take("E2.fact"),_rules,take("D3.criteria"))
	if error != "": return error
	goals.schedule(queue.bind("D4",goals),take("D5.progress"),ports["D3.assess"],ports["E2.point"])
	return ""

func ready() -> String:
	if not restoring:
		var error: String = goals.opening_evidence(take("G6.visibility"),take("E2.point"))
		if error!="": return error
	queue.after_settlement(goals.settle,"goals","E3.extraction")
	return ""

func end_options() -> Array:
	return goals.options()

func conclude(mode: String, versions: Dictionary, parent: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary(): return {"error":"unsettled_battle"}
	var cut: Dictionary = take("E2.point")
	var result: Dictionary = goals.completion(cut.at,mode)
	if result.has("error"): return result
	var attendance: Dictionary = take("H4.attendance",[cut])
	if attendance.has("error"): return attendance
	var vehicles: Dictionary = take("H3.evacuation",[cut])
	var sources: Dictionary = take("E2.exit",[cut])
	var team: Dictionary = take("C2.participants",[cut])
	for delivery in [vehicles,sources,team]:
		if delivery.has("error"): return delivery
	var resolved := preload("settlement.gd").conclude(cut,vehicles.rows,sources,
		team,attendance.people,_rules,result,parent,ports["E3.extraction"])
	if resolved.has("error"): return resolved
	result.final = _rules.final
	result.persons = resolved.public_list
	result.revealed = resolved.revealed
	var stamp := {"version":2,"battle":battle,"branch":branch,"at":cut.at,"seq":cut.seq}
	var proof_data := stamp.duplicate()
	proof_data.merge({"versions":versions.duplicate(),"campaign":_rules.campaign,"result":result,
		"decisions":resolved.evidence,"pending":resolved.pending})
	var roster := _unit_grant(stamp,resolved)
	var ledger: Dictionary = take("D3.contributions",[cut,team.own])
	if ledger.has("error"): return ledger
	for actor in team.own:
		var record: Dictionary = roster.persons.get(team.own[actor],{})
		if not record.get("present",false): continue
		var cutoff: int = mini(record.get("death_at",cut.at),record.get("left_at",cut.at))
		record.contributions = ledger.people.get(actor,[]).filter(func(event):return event.at<=cutoff)
	roster.unattributed = ledger.unknown
	roster.amendments = ledger.amendments
	if campaign_use=="campaign":
		var eligible := {}
		for id in resolved.persons:
			var person: Dictionary = resolved.persons[id]
			if person.present: eligible[id] = "ended" if person.outcome=="dead" else "party"
		proof_data.eligible = eligible
		var carriers: Dictionary = take("E5.carriers",[cut])
		if carriers.has("error"): return carriers
		proof_data.grants = _grants(stamp,resolved,eligible,carriers.ids)
		proof_data.grants.unit = roster
	else:
		var files: Dictionary = take("C2.battle_files",[roster])
		if files.has("error"): return files
		proof_data.roster = files
	return proof_data

func _unit_grant(stamp: Dictionary, resolved: Dictionary) -> Dictionary:
	var roster := {"persons":{},"revealed":resolved.revealed}
	roster.merge(stamp)
	for id in resolved.persons:
		var row: Dictionary = resolved.persons[id]
		roster.persons[id] = {"outcome":row.outcome,"present":row.present,"unfit":row.get("unfit",false)}
		if row.has("departure"): roster.persons[id].left_at = row.departure.at
		if row.has("death_at"): roster.persons[id].death_at = row.death_at
	return roster

func _grants(stamp: Dictionary, resolved: Dictionary, eligible: Dictionary, carriers: Array) -> Dictionary:
	var departures := {}
	for id in eligible:
		var row: Dictionary = resolved.persons[id]
		if eligible[id]=="party" and row.has("departure"): departures[id] = row.departure
	var grants := {"people":{"persons":resolved.persons},
		"continuity":{"pending":resolved.pending,"eligible":eligible,"departures":departures},"vehicles":{"vehicles":resolved.vehicles},
		"equipment":{"hosts":{},"goods":{}}}
	for host in carriers:
		if resolved.goods.has(host): grants.equipment.goods[host] = resolved.goods[host]
		if not resolved.hosts.has(host): continue
		var root: String = resolved.hosts[host]
		if resolved.vehicles.has(root):
			grants.equipment.hosts[host] = {"id":root,"retained":resolved.vehicles[root].destination=="party"}
	for grant in grants.values(): grant.merge(stamp)
	return grants

func reconcile(_records: Dictionary, point: Dictionary) -> String:
	return goals.confirm_extractions(point,ports["D3.outcome_proof"])

func proof(saved: Dictionary) -> Dictionary:
	return {"goals":Edition.receipt(saved.D4.edition)}

func schema() -> Dictionary:
	return S.grant({"version":2},{"read":["identity","present","structure","hull"],"receive":true,"propose":true,"bounded":true,"evidence":true})
