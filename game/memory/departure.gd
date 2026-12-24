extends RefCounted
## An issue supplies locations only. It has no message, issuer token or duty.
const Experience = preload("experience.gd")
const Catalog = preload("../resources/extraction_catalog.gd")

static func _origin(zone: String, anchor: Dictionary, at: int) -> Dictionary:
	var place := {"id":anchor.id,"point":anchor.point,"frame":"world","floor":"","error":0.0,
		"aliases":[zone],"exit_zone":zone}
	return {"source":"出发简报","at":at,"text":"己方撤离点「"+zone+"」 "+str(anchor.point),
		"features":[{"kind":"anchor","value":place}]}

static func issue(book: Dictionary, deployment: Dictionary, now: int, catalog) -> bool:
	if deployment.get("at")!=now or deployment.points.is_empty(): return false
	for name in deployment.points:
		Experience.add(book,"departure",_origin(name,deployment.points[name],now),now,catalog)
	return true

# The space facet may be forgotten. A retained projection comes from
# the original row, never from an independently edited packet.
static func _linked(value: Dictionary, original: Array) -> bool:
	return not value.has("features") or value.features==original

static func consistent(book: Dictionary, deployment: Dictionary) -> bool:
	if deployment.is_empty(): return false
	var remaining: Dictionary = deployment.points.duplicate()
	var originals := {}
	for row in book.rows.values():
		var raw: Dictionary = row.raw
		var features: Array = Experience._space(raw).features
		if row.kind=="departure":
			if features.size()!=1 or not features[0].get("value") is Dictionary: return false
			var name = features[0].value.get("exit_zone")
			if not remaining.has(name) or row.at!=deployment.at: return false
			if raw!=_origin(name,remaining[name],deployment.at) or row.text!=raw.text: return false
			if row.source!=raw.source or row.observed!=row.at or row.available!=row.at: return false
			remaining.erase(name)
		elif row.kind=="recall":
			var memory: Dictionary = raw.get("recollection",{})
			if row.causes.is_empty() or memory.get("id")!=row.causes.front(): return false
			if not _linked(memory,originals.get(row.causes.front(),[])): return false
		else:
			for feature in features:
				if feature.kind!="anchor": continue
				var value = feature.get("value")
				if value is Dictionary and (value.has("exit_zone") or Catalog.reserved(value.get("id"))): return false
		if not features.is_empty(): originals[row.id] = features
	if not remaining.is_empty(): return false
	for packet in book.packets.values():
		for item in packet.view.items:
			if packet.versions.get(item.id)!=item.get("revision") or not book.rows.has(item.id): return false
			if not _linked(item,originals.get(item.id,[])): return false
	return true
