extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")
const Edition = preload("../runtime/edition.gd")

func manifest() -> Dictionary:
	return {"id":"D4","after":["D3","D5","B3"],
		"needs":["G6.visibility","E2.fact","E2.exit","E2.point","C2.campaign","C2.actors","E1.address","E1.opening","H3.evacuation","D3.assess","D5.progress"],
		"schema":schema,"roles":["conclusion"],
		"give":{"goals":[["B4"],goals.public_goals]}}

var goals = preload("objectives.gd").new()
var _rules := {}

func mount(_content: Dictionary) -> String:
	_rules = take("E1.opening")
	parts.D4 = goals
	var error: String = goals.install(take("G6.visibility"),take("E2.fact"))
	if error != "": return error
	goals.schedule(queue.bind("D4",goals),take("D5.progress"),ports["D3.assess"],ports["E2.point"])
	return ""

func ready() -> String:
	queue.after_settlement(goals.settle,"goals","D2.assign")
	return ""

func conclude(mode: String, versions: Dictionary) -> Dictionary:
	if stage != "paused" or not queue.public_boundary(): return {"error":"unsettled_battle"}
	var cut: Dictionary = take("E2.point")
	var conclusion: Dictionary = goals.completion(cut.at,mode)
	if conclusion.has("error"): return conclusion
	var location: Dictionary = take("E1.address")
	var sources: Dictionary = take("E2.exit")
	var result: Dictionary = preload("settlement.gd").conclude(cut,take("H3.evacuation"),sources.row,sources.location,
		battle,branch,location,take("C2.actors"),_rules,versions)
	if not result.has("error"):
		result.result = conclusion
		result.campaign = location.get("id",take("C2.campaign"))
	return result

func proof(saved: Dictionary) -> Dictionary:
	return {"goals":Edition.receipt(saved.D4.edition)}

func schema() -> Dictionary:
	return S.grant({"version":2},{"read":["identity","present","structure","hull"],"receive":true,"propose":true,"bounded":true,"evidence":true})
