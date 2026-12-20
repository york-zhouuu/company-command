extends RefCounted
## E5. Ownership alone confers no amplification. Multiple lenses on the
## same channel do not multiply one another's rated performance.
static func operating(row: Dictionary, models: Dictionary) -> Dictionary:
	var enabled := {}
	if not row.get("present", false) or row.get("placement", {}).get("relation") != "carried":
		return enabled
	var functions: Dictionary = models.get(row.get("model"), {}).get("functions", {})
	for key in functions:
		var spec: Dictionary = functions[key]
		if not row.functions.get(key, false) or row.stock < spec.get("minimum_stock", spec.get("cost", 0)):
			continue
		for sense in spec.get("sensory", {}):
			enabled[sense] = maxf(enabled.get(sense, 1.0), spec.sensory[sense])
	return enabled
