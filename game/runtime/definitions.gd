extends RefCounted
## Declarations supplied at the content boundary. They identify input facts,
## never fabricate a roster, a building, a casualty or a resource.
static func _geometry(shape: Dictionary) -> bool:
	return shape.has("version") and shape.get("uses") is Array and shape.get("physical") is bool

static func _structural(child: Dictionary, parent: Dictionary) -> bool:
	return child.has("placement") and parent.has("placement")

static func _surface(value: Dictionary) -> bool:
	return value.get("active") is bool and value.get("span") is String and (value.get("bearing") is float or value.get("bearing") is int) and value.bearing >= 0.0 and value.get("sample_limit", 0.0) > 0

static func _owner(role: String, row: Dictionary, _value, _contributors: Array) -> bool:
	return role == ("H3" if row.kind in ["vehicle", "component"] else "H2")

static func _sustains(surface: Dictionary, conditions: Dictionary) -> bool:
	return surface.get("active", false) and surface.get("span") == conditions.get("span") and conditions.get("mass") != null and (surface.get("structural",false) or surface.bearing >= conditions.mass)

static func _passage(value: Dictionary) -> bool:
	return value.get("open") is bool and value.get("directions") is Array and value.get("methods") is Array

static func _mobility(value: Dictionary) -> bool:
	return value.get("methods") is Array and value.get("requirements", {}) is Dictionary

static func _blocks(entries: Dictionary) -> Dictionary:
	var result := {}
	for key in entries:
		result[key] = {"blocks": entries[key].get("blocks", [])}
	return result

static func declarations() -> Dictionary:
	return {
		"E1": {"version": 2, "fields": {
			"geometry": {"type": TYPE_DICTIONARY, "accept": _geometry, "writers": ["H2", "H3", "E5"]},
			"environment": {"type": TYPE_DICTIONARY},
			"mass": {"type": TYPE_FLOAT, "minimum": 0, "writers": []},
			"mobility": {"type": TYPE_DICTIONARY, "writers": [], "accept": _mobility},
			"socket": {"type": TYPE_ARRAY, "writers": []}}},
		"C2": {"version": 2, "fields": {"identity": {"type": TYPE_STRING, "writers": []},
			"skills": {"type": TYPE_ARRAY}}},
		"D1": {"version": 2, "fields": {"duties": {"type": TYPE_ARRAY}}},
		"H1": {"version": 4, "fields": {
			"passage": {"type": TYPE_DICTIONARY, "writers": ["H2", "H3"], "authorize": _owner, "accept": _passage},
			"support": {"type": TYPE_DICTIONARY, "writers": ["H2", "H3"], "authorize": _owner, "accept": _surface, "acquire": {"E3": _sustains}}},
			"relations": {"structure": {"writer": "H2", "fits": _structural}}},
		"H2": {"version": 3, "fields": {"structure": {"type": TYPE_DICTIONARY},
			"parent_source": {"type": TYPE_STRING, "writers":[]}}},
		"H3": {"version": 2, "fields": {"hull": {"type": TYPE_DICTIONARY}},
			"relations": {"component": {"writer": "H3", "fits": _structural}}},
		"H4": {"version": 2, "fields": {"injuries": {"type": TYPE_DICTIONARY},
			"body_limits": {"type": TYPE_DICTIONARY, "indexed": true, "project": {"E4": _blocks}}}},
		"C5": {"version": 2, "fields": {"stress_limits": {"type": TYPE_DICTIONARY, "indexed": true, "project": {"E4": _blocks}}}}}

static func origins() -> Dictionary:
	var place := ["placement", "geometry"]
	var physical := place + ["mass", "mobility"]
	var resource := physical + ["capacity", "socket", "support", "passage"]
	return {"E1": {"terrain": {"fields": physical + ["environment", "support", "passage"], "required": place},
			"resource": {"fields": resource, "required": place + ["capacity"], "dynamic": true}},
		"C2": {"person": {"fields": physical + ["identity", "skills", "duties", "pose", "body_limits", "stress_limits", "injuries"],
			"required": place + ["identity", "duties", "pose"], "dynamic": true}},
		"H1": {"building": {"fields": resource + ["structure"], "required": place},
			"fixture": {"fields": resource + ["structure"], "required": place + ["structure"]}},
		"H2": {"fixture": {"fields": resource + ["structure","parent_source"],
			"required": place + ["structure","parent_source"], "dynamic":true}},
		"H3": {"vehicle": {"fields": resource + ["hull", "pose"], "required": place + ["pose"], "dynamic": true},
			"component": {"fields": resource + ["hull"], "required": place, "dynamic": true}},
		"E5": {"device": {"fields": physical + ["model", "owner", "functions", "stock", "socket", "inscriptions"],
			"required": place + ["model", "functions", "stock"], "dynamic": true}}}
