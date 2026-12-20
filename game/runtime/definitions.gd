extends RefCounted
## Declarations supplied at the content boundary. They identify input facts,
## never fabricate a roster, a building, a casualty or a resource.
static func _geometry(shape: Dictionary) -> bool:
	return shape.has("version") and shape.get("uses") is Array and shape.get("physical") is bool

static func _structural(child: Dictionary, parent: Dictionary) -> bool:
	return child.has("placement") and parent.has("placement")

static func declarations() -> Dictionary:
	return {
		"E1": {"version": 2, "fields": {
			"geometry": {"type": TYPE_DICTIONARY, "accept": _geometry, "writers": ["H2", "H3", "E5"]},
			"environment": {"type": TYPE_DICTIONARY},
			"socket": {"type": TYPE_ARRAY, "writers": []}}},
		"C2": {"version": 2, "fields": {"identity": {"type": TYPE_STRING, "writers": []},
			"skills": {"type": TYPE_ARRAY}}},
		"D1": {"version": 2, "fields": {"duties": {"type": TYPE_ARRAY}}},
		"H1": {"version": 2, "relations": {"structure": {"writer": "H2", "fits": _structural}}},
		"H2": {"version": 2, "fields": {"structure": {"type": TYPE_DICTIONARY}}},
		"H3": {"version": 2, "fields": {"hull": {"type": TYPE_DICTIONARY}},
			"relations": {"component": {"writer": "H3", "fits": _structural}}},
		"H4": {"version": 2, "fields": {"injuries": {"type": TYPE_DICTIONARY},
			"body_limits": {"type": TYPE_DICTIONARY, "indexed": true}}},
		"C5": {"version": 2, "fields": {"stress_limits": {"type": TYPE_DICTIONARY, "indexed": true}}}}

static func origins() -> Dictionary:
	var place := ["placement", "geometry"]
	var resource := place + ["capacity", "socket"]
	return {"E1": {"terrain": {"fields": place + ["environment"], "required": place},
			"resource": {"fields": resource, "required": place + ["capacity"], "dynamic": true}},
		"C2": {"person": {"fields": place + ["identity", "skills", "duties", "pose", "body_limits", "stress_limits", "injuries"],
			"required": place + ["identity", "duties", "pose"], "dynamic": true}},
		"H1": {"building": {"fields": resource + ["structure"], "required": place},
			"fixture": {"fields": resource + ["structure"], "required": place, "dynamic": true}},
		"H3": {"vehicle": {"fields": resource + ["hull", "pose"], "required": place + ["pose"], "dynamic": true},
			"component": {"fields": resource + ["hull"], "required": place, "dynamic": true}},
		"E5": {"device": {"fields": place + ["model", "owner", "functions", "stock", "socket"],
			"required": place + ["model", "functions", "stock"], "dynamic": true}}}
