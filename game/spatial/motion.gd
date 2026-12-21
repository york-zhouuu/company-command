extends RefCounted
## Evaluate a compound envelope against both published objects and other
## attempts. The caller owns the action, the route and the tie decision.
const Contacts = preload("contacts.gd")
const Space = preload("index.gd")
const Geometry = preload("geometry.gd")
var precision: Dictionary
var hits := []
var gaps := []
var widths := []
var support := []
var smallest := {}
var _probe := {}
var ranges := []

func _init(tolerance: Dictionary, probe: Dictionary = {}) -> void:
	precision = tolerance
	_probe = probe

static func _hit(piece: Dictionary, other: Dictionary, hit: Dictionary, proposed: bool) -> Dictionary:
	return {"subject": piece.entity, "part": piece.part, "object": other.entity, "surface": other.part,
		"proposed": proposed, "initial": hit.initial, "enter": hit.enter, "exit": hit.exit,
		"entry_state": hit.entry_state, "entry_gap": hit.entry_gap,
		"normal": hit.normal, "state": hit.state, "gap": hit.gap, "at": hit.at}

func pair(span, piece: Dictionary, other: Dictionary, proposed: bool, measure_gap := false) -> Dictionary:
	var route := not _probe.is_empty()
	var result := Contacts.new(piece, other, span.begin, span.end, precision).trace(route or measure_gap)
	for interval in result.missing:
		gaps.append({"from": interval[0], "to": interval[1], "reason": "precision"})
	for hit in result.contacts:
		hits.append(_hit(piece, other, hit, proposed))
	if not result.missing.is_empty():
		return {}
	if not route:
		return result
	var slope: float = result.normal.dot(Vector3.UP)
	var side := "below" if slope > 0.70710678 else ("above" if slope < -0.70710678 else "beside")
	var item := {"subject": piece.entity, "part": piece.part, "object": other.entity, "surface": other.part,
		"from": span.begin, "to": span.end, "at": result.at, "side": side,
		"gap": result.minimum, "lower": result.lower, "normal": result.normal}
	widths.append(item)
	if side != "below" and (smallest.is_empty() or item.gap < smallest.gap):
		smallest = item
	return result

func probe_allowed(span, actor: String, center: Vector3, radius: float) -> bool:
	if _probe.is_empty():
		return true
	var links: Array = span.path_of(actor)
	if links.is_empty():
		return false
	for offset in _probe.sections:
		var reach: float = Space.motion(links, offset.length()).turn
		for u in [0.0, 1.0]:
			var position: Vector3 = Space.transform(links, u) * offset
			if position.distance_to(center) + reach + _probe.distance > radius:
				return false
	return true

func scan(span, roots: Array, omit: Dictionary, competing: Dictionary, extra: Array = []) -> void:
	gaps.append_array(span.missing)
	var own: Dictionary = span.subtree(roots)
	var excluded := omit.duplicate()
	excluded.merge(own)
	var pieces := extra.duplicate()
	for id in own:
		pieces.append_array(span.pieces(id))
	var any_physical := false
	for piece in pieces:
		if not "physical" in piece.shape.uses:
			continue
		any_physical = true
		var box: AABB = piece.box.grow(_probe.get("distance", precision.meters))
		ranges.append({"from": span.begin, "to": span.end, "bounds": box, "subject": piece.entity, "part": piece.part})
		for other in span.near(box, "physical", excluded):
			pair(span, piece, other, competing.has(other.entity))
	if not any_physical:
		gaps.append({"from": span.begin, "to": span.end, "reason": "missing_envelope"})
	if not _probe.is_empty() and not roots.is_empty():
		_profiles(span, roots.front(), excluded, pieces)

# Probe section lines in the moving frame, at both knots and through turns.
# Each sample reports its actual position and range; no extrapolation of
# bearing surfaces across gaps between samples.
func _profiles(span, actor: String, excluded: Dictionary, pieces: Array) -> void:
	var links: Array = span.path_of(actor)
	if links.is_empty():
		gaps.append({"from": span.begin, "to": span.end, "reason": "missing_frame"})
		return
	var travel := 0.0
	for piece in pieces:
		travel = maxf(travel, piece.speed)
	for offset in _probe.sections:
		var trace := Space.motion(links, offset.length())
		travel = maxf(travel, trace.speed)
		var start: Vector3 = Space.transform(links, 0.0) * offset
		var finish: Vector3 = Space.transform(links, 1.0) * offset
		var box := AABB(start, Vector3.ZERO).expand(finish).grow(trace.turn + _probe.distance)
		ranges.append({"from": span.begin, "to": span.end, "bounds": box, "subject": actor, "section": offset})
	var count := maxi(1, ceili(travel / _probe.step)) if span.end > span.begin else 0
	if count > 4096:
		gaps.append({"from": span.begin, "to": span.end, "reason": "profile_resolution"})
		return
	for i in range(count + 1):
		var u := float(i) / maxi(count, 1)
		var frame := Space.transform(links, u)
		for offset in _probe.sections:
			var origin: Vector3 = frame * offset
			var lateral := frame.basis.x
			var floor_hit := _cast(span, u, origin, Vector3.DOWN, excluded)
			var ceiling := _cast(span, u, origin, Vector3.UP, excluded)
			var left := _cast(span, u, origin, -lateral, excluded)
			var right := _cast(span, u, origin, lateral, excluded)
			var section := {"at": span.begin + roundi(u * (span.end - span.begin)), "origin": origin,
				"floor": floor_hit, "ceiling": ceiling, "left": left, "right": right}
			if floor_hit.has("distance"):
				section.slope = acos(clampf(floor_hit.normal.dot(Vector3.UP), -1.0, 1.0))
				if ceiling.has("distance"):
					section.height = ceiling.distance + floor_hit.distance
			if left.has("distance") and right.has("distance"):
				section.width = left.distance + right.distance
			support.append(section)

func _cast(span, u: float, origin: Vector3, direction: Vector3, excluded: Dictionary) -> Dictionary:
	var target: Vector3 = origin + direction * _probe.distance
	var box := AABB(origin, Vector3.ZERO).expand(target).grow(precision.meters)
	var nearest := {"searched": _probe.distance}
	for part in span.near(box, "physical", excluded):
		var hit := Geometry.clip(Geometry.sample(part, u), origin, target)
		if hit.is_empty():
			continue
		var distance: float = hit.enter * _probe.distance
		if distance < nearest.get("distance", INF):
			nearest = {"distance": distance, "normal": hit.normal, "object": part.entity, "surface": part.part}
	return nearest

func result(first: int) -> Dictionary:
	hits.sort_custom(func(a, b):
		if a.enter != b.enter:
			return a.enter < b.enter
		for key in ["object", "surface", "subject", "part"]:
			if a[key] != b[key]:
				return a[key] < b[key]
		return a.exit < b.exit)
	var earliest := []
	for hit in hits:
		hit.initial = hit.initial and hit.enter == first
		if hit.enter <= hits.front().enter + precision.micros:
			earliest.append(hit)
	var out := {"items": hits, "earliest": earliest, "uncovered": gaps, "ranges": ranges}
	if not _probe.is_empty():
		out.sections = support
		out.clearances = widths
		out.narrowest = smallest
		out.probe = _probe.duplicate(true)
	return out
