extends RefCounted
## The original key goes back unchanged. A vehicle interior is an H3
## source even if its intake was fed by an exterior field.
static func direct(key: String) -> String:
	if key.begins_with("[\"H3\","): return "H3"
	if key.begins_with("[\"H5\","): return "H5"
	return "H2"

static func split(segments: Dictionary, point: Dictionary) -> Dictionary:
	var groups := {"H2":{},"H3":{},"H5":{}}
	for key in segments:
		var source := direct(key)
		var recipients := {}
		for id in segments[key]:
			var actual: Dictionary = segments[key][id]
			if not actual.get("since") is int or actual.since<0 or actual.since>point.at:
				return {"error":"invalid_pressure_interval"}
			recipients[id] = actual if source=="H5" else actual.since
		groups[source][key] = recipients
	return groups

# Same component measure for a new delivery and a resumed interval.
static func fractions(zones: Dictionary) -> Dictionary:
	var total := 0.0
	for amount in zones.values():
		if not is_finite(amount) or amount<0: return {}
		total += amount
	if total<=0 or not is_finite(total): return {}
	var result := {}
	for zone in zones: result[zone] = zones[zone]/total
	return result

# Only the three proof producers see the recipient. The counterpart
# can compare intervals without inspecting a body or an equipment record.
static func intervals(segments: Dictionary) -> Dictionary:
	var result := {}
	for label in segments:
		for id in segments[label]:
			var item: Dictionary = segments[label][id]
			var handle := JSON.stringify([label,id]).sha256_text()
			result[handle] = [item.since,item.medium]
	return result

static func heat_intervals(segments: Dictionary) -> Dictionary:
	var intervals_by_source := {}
	for id in segments:
		var item: Dictionary = segments[id]
		for key in item.lines:
			intervals_by_source[JSON.stringify([id,key]).sha256_text()] = [item.since,item.lines[key].effect]
	return intervals_by_source

# Called only on a settled departure copy. Interior and structural
# exposures await their own authorities, even at a zero-length interval.
static func end_exterior(pressure: Dictionary) -> void:
	for key in pressure.keys():
		if direct(key)=="H5": pressure.erase(key)
