extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D3","after":["E2"],
		"needs":["E2.fact"],
		"schema":schema,
		"give":{"assess":[["D4"],assess]}}

func mount(_content: Dictionary) -> String:
	parts.D3 = preload("assessment.gd").new(take("E2.fact"))
	return ""

func assess(duties: Dictionary,cut: Dictionary) -> Dictionary:
	return parts.D3.assess(duties,cut)

func schema() -> Dictionary:
	return S.grant({"version":2},{"read":S.LOCAL+["structure","hull","functions"],"receive":true,"propose":true,"bounded":true,"evidence":true})
