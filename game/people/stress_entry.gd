extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"C5","after":["E2"],
		"needs":["E2.read"],
		"schema":schema,
		"give":{"feeling":[["B3"],feeling]}}

func mount(_content: Dictionary) -> String:
	var effects = preload("limitations.gd").new(ports["E2.read"])
	effects.channel = queue.bind("C5",effects)
	parts.C5 = effects
	return ""

func feeling():
	return preload("felt_response.gd").new(_viewer)

func _viewer(actor: String):
	return take("E2.read",[{"observer":actor}])

static func _blocked(rows: Dictionary) -> Dictionary:
	var result := {}
	for id in rows: result[id] = {"blocks":rows[id].get("blocks",[])}
	return result

func schema() -> Dictionary:
	return S.grant({"version":2,"fields":{"stress_limits":{"type":TYPE_DICTIONARY,"indexed":true,"project":{"E4":_blocked}}}},
		{"read":["pose","stress_limits","body_limits"],"write":["stress_limits"],"personal":true,"propose":true})
