extends RefCounted
## Local evidence for a consumer's continuing geometric conditions. Empty
## space contributes a range too. A later grant of a seat is never evidence.
const Span = preload("span.gd")
const Track = preload("../world/trajectory.gd")

static func _digest(value) -> String:
	var writer := HashingContext.new()
	writer.start(HashingContext.HASH_SHA256)
	writer.update(var_to_bytes(value))
	return writer.finish().hex_encode()

static func local_scene(view, ranges: Array) -> String:
	var records := {}
	for region in ranges:
		for id in view.nearby(region.bounds):
			if records.has(id):
				continue
			var row: Dictionary = view.rows[id]
			records[id] = [row.geometry, row.get("pose", ""), view.chain(id, {}, view.point.at, view.point.at)]
	var ids := records.keys()
	ids.sort()
	var ordered := []
	for id in ids:
		ordered.append([id, records[id]])
	return _digest(ordered)

static func retain(view, request: Dictionary, result: Dictionary, purpose: String, version: int) -> Dictionary:
	var paths: Dictionary = request.get("together", {}).duplicate(true)
	paths.merge(request.get("others", {}))
	if request.has("samples"):
		paths[request.actor] = request.samples
	var ranges: Array = result.ranges
	var moving := {}
	for id in result.get("moving_hosts",{}):
		moving[id] = _digest(result.moving_hosts[id])
	var nearby := {}
	var ground: Dictionary = result.get("ground",{})
	if not ground.is_empty():
		var curves: Dictionary = result.moving_hosts.duplicate()
		curves.merge(ground)
		for region in ranges:
			var span := Span.new(view,curves,region.from,region.to)
			for id in ground:
				if nearby.has(id): continue
				for member in view.subtree([id]):
					if _inside(span,member,[region]):
						nearby[id] = {"path":ground[id].duplicate(true)} if result.get("structure_paths",{}).has(id) else _digest(ground[id])
						break
	return {"id": request.id, "actor": request.actor, "purpose": purpose, "point": view.point.duplicate(),
		"version": version, "resources": view.revision(), "ranges": ranges.duplicate(true),
		"scene": local_scene(view, ranges),"moving_hosts":moving,"ground":nearby,"paths": paths.duplicate(true), "request": _digest(request)}

static func _inside(span, id: String, ranges: Array) -> bool:
	for piece in span.pieces(id):
		for region in ranges:
			if region.from <= span.end and span.begin <= region.to and region.bounds.grow(0.000001).intersects(piece.box):
				return true
	return false

# Geometry changed in the original area: only the consumer can re-evaluate
# a requirement such as support or clearance. Never treat a hit-free sweep
# as proof that the consumer's previous interpretation is still valid.
static func recheck(view, held: Dictionary, actor: String, version: int, paths: Dictionary, final_span, changes: Dictionary, transitions: Dictionary) -> String:
	if held.get("actor") != actor or not held.get("id") is String or not held.get("purpose") in ["clearance", "sweep", "overlap"]:
		return "missing_geometry"
	if held.get("version") != version or held.get("resources") != view.revision():
		return "obsolete_geometry"
	var point = held.get("point")
	if not point is Dictionary or point.get("run") != view.point.run or not point.get("at") is int or not point.get("seq") is int:
		return "obsolete_geometry"
	if point.at > view.point.at or point.seq > view.point.seq or not held.get("paths") is Dictionary:
		return "obsolete_geometry"
	if not held.get("ranges") is Array or held.ranges.is_empty():
		return "missing_geometry"
	for region in held.ranges:
		if not region is Dictionary or not region.get("bounds") is AABB or not region.get("from") is int or not region.get("to") is int:
			return "missing_geometry"
	if held.get("scene") != local_scene(view, held.ranges):
		return "obsolete_geometry"
	for id in held.paths:
		if paths.get(id) != held.paths[id]:
			return "obsolete_geometry"
	if paths.has(actor) and held.purpose != "overlap" and not held.paths.has(actor):
		return "obsolete_geometry"
	var expected := {}
	for id in held.paths:
		var last: Dictionary = held.paths[id].back()
		var actual: Dictionary = changes.get(id, {})
		if id == actor or transitions.has(id) or (actual.get("placement") == Track.placement(last) and actual.get("pose", "") == last.get("pose", actual.get("pose", ""))):
			expected[id] = true
	for id in held.get("moving_hosts",{}):
		if not paths.has(id) or _digest(paths[id])!=held.moving_hosts[id]: return "obsolete_geometry"
		if changes.get(id,{}).get("placement")!=Track.placement(paths[id].back()): return "obsolete_geometry"
		expected[id] = true
	# Peers may complete an attachment at the endpoint. Their own group
	# must prove the discrete target separately from this shared sweep.
	for id in held.get("ground",{}):
		if not paths.has(id): return "obsolete_geometry"
		var prior = held.ground[id]
		if prior is Dictionary:
			var path: Array = paths[id]
			if path!=prior.path:
				# A mechanical stop is the original prefix followed by rest.
				# The normal movement review still sweeps every reached pose.
				var end: int = path.back().at
				if end!=prior.path.back().at or path.front()!=prior.path.front() or path.size()<2: return "obsolete_geometry"
				if Track.placement(path.back())!=Track.placement(path[-2]) or path[-2].at!=end-1: return "obsolete_geometry"
				var before: Dictionary = Track.interpolate(prior.path,end-1)
				if not before.point.is_equal_approx(path[-2].point) or not before.get("basis",Basis.IDENTITY).is_equal_approx(path[-2].get("basis",Basis.IDENTITY)): return "obsolete_geometry"
		elif _digest(paths[id])!=prior: return "obsolete_geometry"
		expected[id] = true
	var unexpected := []
	for id in changes:
		var row: Dictionary = changes[id]
		var old: Dictionary = view.rows.get(id, {})
		if row.get("geometry") != old.get("geometry") or row.get("present") != old.get("present"):
			unexpected.append(id)
		elif not expected.has(id) and (row.get("placement") != old.get("placement") or row.get("pose") != old.get("pose")):
			unexpected.append(id)
	for id in view.subtree(unexpected):
		if _inside(final_span, id, held.ranges):
			return "obsolete_geometry"
		for region in held.ranges:
			if id in view.nearby(region.bounds):
				return "obsolete_geometry"
	var unplanned := []
	for id in paths:
		if not expected.has(id) and not held.paths.has(id):
			unplanned.append(id)
	if not unplanned.is_empty():
		for interval in Span.intervals(point.at, view.point.at, paths):
			var span = Span.new(view, paths, interval[0], interval[1])
			for id in view.subtree(unplanned):
				if _inside(span, id, held.ranges):
					return "obsolete_geometry"
	return ""
