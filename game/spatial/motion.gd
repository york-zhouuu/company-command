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
var openings := []
var lost_contact := -1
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

# Measure the occupied envelope about the actual aperture centre, in
# its moving frame. A long narrow load can pass lengthwise. Two offsets
# on opposite sides of the same opening cannot share the same clearance.
func _envelope(span,piece: Dictionary,gate: Dictionary,hit: Dictionary) -> Vector3:
	var duration := maxi(1,span.end-span.begin)
	var first := clampf(float(hit.enter-span.begin)/duration,0,1)
	var last := clampf(float(hit.exit-span.begin)/duration,first,1)
	var radius: float = gate.shape.extent+piece.shape.extent*2
	var turn: float = piece.turn+Space.motion(gate.path,radius).turn
	var count := maxi(1,ceili((last-first)*turn/precision.meters))
	if count>4096:
		gaps.append({"from":hit.enter,"to":hit.exit,"reason":"turn_resolution"})
		return Vector3.ZERO
	var extent := Vector3.ZERO
	for i in range(count+1):
		var u := lerpf(first,last,float(i)/count)
		var frame := Space.transform(gate.path,u).affine_inverse()
		var body := Geometry.sample(piece,u)
		for vertex in body.points:
			var local: Vector3 = frame*vertex
			extent = extent.max(local.abs()+Vector3.ONE*body.radius)
	return extent*2

func _openings(span, piece: Dictionary, own: Dictionary, owners: Dictionary) -> void:
	for gate in span.near(piece.box.grow(precision.meters),"aperture",own):
		var measured := Contacts.new(piece,gate,span.begin,span.end,precision).trace()
		for interval in measured.missing:
			gaps.append({"from":interval[0],"to":interval[1],"reason":"aperture"})
		for hit in measured.contacts:
			if hit.state=="uncertain":
				gaps.append({"from":hit.enter,"to":hit.exit,"reason":"aperture"})
				continue
			var start: Vector3 = gate.start.affine_inverse()*piece.start.origin
			var finish: Vector3 = gate.finish.affine_inverse()*piece.finish.origin
			if start==finish and gate.turn==0.0 and piece.turn==0.0: continue
			openings.append({"id":gate.entity,"source":gate.get("source",gate.entity),"actor":owners.get(piece.entity,piece.entity),"from":hit.enter,"to":hit.exit,
				"capacity":gate.get("capacity",2147483647),"extent":_envelope(span,piece,gate,hit),"delta":finish-start})

func scan(span, roots: Array, omit: Dictionary, competing: Dictionary, extra: Array = []) -> void:
	gaps.append_array(span.missing)
	var own: Dictionary = span.subtree(roots)
	var excluded := omit.duplicate()
	excluded.merge(own)
	var pieces := extra.duplicate()
	for id in own:
		pieces.append_array(span.pieces(id))
	var owners := {}
	if not _probe.is_empty():
		for root in roots:
			for id in span.subtree([root]): owners[id] = root
		if _probe.has("assistance"): _contact(span,_probe.assistance)
	var any_physical := false
	for piece in pieces:
		if not "physical" in piece.shape.uses:
			continue
		any_physical = true
		if not _probe.is_empty(): _openings(span,piece,own,owners)
		var box: AABB = piece.box.grow(_probe.get("distance", precision.meters))
		ranges.append({"from": span.begin, "to": span.end, "bounds": box, "subject": piece.entity, "part": piece.part})
		for other in span.near(box, "physical", excluded):
			pair(span, piece, other, competing.has(other.entity))
	if not any_physical:
		gaps.append({"from": span.begin, "to": span.end, "reason": "missing_envelope"})
	if not _probe.is_empty() and not roots.is_empty():
		_profiles(span, roots.front(), excluded, pieces)

func _contact(span,request: Dictionary) -> void:
	# Contact offsets belong to the actual bodies, including when their
	# parent frames rotate. Keep the segment in the publication footprint.
	var subject: Array = span.path_of(request.patient)
	for helper in request.helpers:
		var hand: Array = span.path_of(helper)
		if subject.is_empty() or hand.is_empty():
			gaps.append({"from":span.begin,"to":span.end,"reason":"contact_frame"})
			return
		var a := Space.motion(hand,request.origin.length())
		var b := Space.motion(subject,request.contact.length())
		var bounds := AABB(Space.transform(hand,0.0)*request.origin,Vector3.ZERO)
		for u in [0.0,1.0]:
			bounds = bounds.expand(Space.transform(hand,u)*request.origin).expand(Space.transform(subject,u)*request.contact)
		bounds = bounds.grow(maxf(a.turn,b.turn)+precision.meters)
		ranges.append({"from":span.begin,"to":span.end,"bounds":bounds,"subject":helper})
		var pieces: Array = span.near(bounds,"physical",span.subtree([helper,request.patient]))
		var pending := [[span.begin,span.end]]
		while not pending.is_empty():
			var interval: Array = pending.pop_back()
			var first: int = interval[0]
			var last: int = interval[1]
			if lost_contact>=0 and first>=lost_contact: continue
			var mid := first+((last-first)>>1)
			var length := maxi(1,span.end-span.begin)
			var half := float(last-mid)/length
			var u := float(mid-span.begin)/length
			var start: Vector3 = Space.transform(hand,u)*request.origin
			var end: Vector3 = Space.transform(subject,u)*request.contact
			var uncertain := false
			var blocked: bool = start.distance_to(end)>request.reach
			if not blocked and last>first:
				if a.turn+b.turn>0:
					uncertain = start.distance_to(end)+(a.speed+b.speed)*half>request.reach
				else:
					# Distance is convex under linear relative translation.
					for t in [first,last]:
						var v := float(t-span.begin)/length
						var x: Vector3 = Space.transform(hand,v)*request.origin
						var y: Vector3 = Space.transform(subject,v)*request.contact
						if x.distance_to(y)>request.reach: uncertain = true
			var segment := {"points":[start,end],"normals":[],"faces":[],"edges":[Vector2i(0,1)],"radius":0.0}
			for piece in pieces:
				var sample := Geometry.sample(piece,u)
				var hit := Geometry.clip(sample,start,end) if not start.is_equal_approx(end) else {}
				if not hit.is_empty() and hit.enter<1 and hit.exit>0:
					blocked = true
					break
				if first==last: continue
				var shift: float = (maxf(a.speed,b.speed)+piece.speed)*half
				if shift>0 and Geometry.separate(segment,sample).gap<=shift:
					uncertain = true
			if not blocked and not uncertain: continue
			if blocked: lost_contact = mid if lost_contact<0 else mini(lost_contact,mid)
			if first<last:
				if not blocked: pending.append([mid+1,last])
				if not blocked or first<mid: pending.append([first,mid-1 if blocked else mid])

# Probe section lines in the moving frame, at both knots and through turns.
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
		out.openings = openings
		out.lost_contact = lost_contact
		out.clearances = widths
		out.narrowest = smallest
		out.probe = _probe.duplicate(true)
	return out
