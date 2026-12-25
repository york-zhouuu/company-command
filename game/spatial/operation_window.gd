extends RefCounted
## G3. A request describes just its own occupied shapes over [from,to).
## Both parties use the same span of the measured world. No occupant list
## or hidden object identity is delivered to the requester.
const Span = preload("span.gd")
const Motion = preload("motion.gd")
const Geometry = preload("geometry.gd")
const Track = preload("../world/trajectory.gd")

static func measure(ctx: Dictionary, request: Dictionary) -> Dictionary:
	var cut: Dictionary = ctx.point
	var first: int = maxi(cut.at,request.from)
	var last: int = request.to
	var peer: Dictionary = request.get("peer",{})
	if not peer.is_empty():
		first = maxi(first,peer.from)
		last = mini(last,peer.to)
	var answer := {"point":cut.duplicate(),"from":first,"to":last,"precision":ctx.precision.duplicate(),"contacts":[],"widths":[],"uncovered":[]}
	if last<first: return answer
	var curves := {}
	for side in [request,peer]:
		for actor in side.get("paths",{}):
			var path: Array = side.paths[actor]
			if curves.has(actor) or not Track.valid(path) or path.front().at>first or path.back().at<last:
				answer.uncovered.append({"from":first,"to":last})
				return answer
			curves[actor] = path
	var motion: Dictionary = ctx.structure.call(cut,last)
	if motion.has("error"): return {}
	if peer.is_empty() and not request.get("allocation",false) and first<last:
		var active: Dictionary = ctx.moving_hosts.call(cut,last)
		if active.has("error"): return {}
		for id in active.paths:
			if not curves.has(id): curves[id] = active.paths[id]
	var moving := {}
	for id in motion.paths: moving[id] = true
	for id in motion.paths:
		if not curves.has(id): curves[id] = motion.paths[id]
	var view = ctx.timeline.current
	var roots: Array = request.roots
	var own: Dictionary = view.subtree(roots)
	var others: Dictionary = view.subtree(peer.get("roots",[]))
	if roots.is_empty() or not view.rows.has_all(roots+peer.get("roots",[])):
		answer.uncovered.append({"from":first,"to":last})
		return answer
	var touching := {}
	var owners := {}
	for root in roots:
		for member in view.subtree([root]): owners[member] = root
	var local_motion := false
	var area := {}
	for pair in Span.intervals(first,last,curves):
		var span = Span.new(view,curves,pair[0],pair[1])
		var probe = Motion.new(ctx.precision,{"distance":ctx.precision.meters})
		answer.uncovered.append_array(span.missing)
		if request.has("reach"):
			var pieces := 1
			var arc: float = 0.0
			for key in [request.actor,request.reach.surface]:
				var path: Array = span.path_of(key)
				if not path.is_empty(): arc += preload("index.gd").motion(path,request.reach.distance).speed
			var reach_path: Array = span.path_of(request.actor)
			if reach_path.is_empty(): return {}
			var a0 := preload("index.gd").transform(reach_path,0.0).origin
			var a1 := preload("index.gd").transform(reach_path,1.0).origin
			var around := AABB(a0,Vector3.ZERO).expand(a1).grow(request.reach.distance+arc+ctx.precision.meters)
			area["reach"] = area["reach"].merge(around) if area.has("reach") else around
			for shape in span.near(around,"physical",own):
				arc = maxf(arc,shape.speed)
				if moving.has(shape.entity): local_motion = true
			pieces = maxi(1,mini(pair[1]-pair[0],ceili(arc/ctx.precision.meters)))
			var blocked := -1
			for sample in range(pieces+1):
				var u := float(sample)/pieces
				var stamp: int = pair[0]+roundi((pair[1]-pair[0])*u)
				if not _reaches(span,request,own,ctx.precision.meters,u):
					answer.reachable = false
					if blocked<0: blocked = stamp
				elif blocked>=0:
					answer.uncovered.append({"from":blocked,"to":stamp,"source":"reach","retry":stamp})
					blocked = -1
			if blocked>=0: answer.uncovered.append({"from":blocked,"to":pair[1],"source":"reach"})
			if not answer.has("reachable"): answer.reachable = true
			if request.get("pickup",false): continue
		var bodies := {}
		for actor in own:
			for a in span.pieces(actor):
				if "physical" not in a.shape.uses: continue
				if peer.is_empty():
					probe._openings(span,a,own,owners)
					var box: AABB = a.box.grow(ctx.precision.meters)
					area[a.entity] = area[a.entity].merge(box) if area.has(a.entity) else box
				if peer.is_empty() and not moving.is_empty():
					for id in moving:
						if span.pieces(id).any(func(piece):return piece.box.intersects(a.box.grow(ctx.precision.meters))): local_motion = true
				bodies[actor] = true
				for b in span.near(a.box.grow(ctx.precision.meters),"physical",own):
					if not peer.is_empty() and not others.has(b.entity): continue
					if _grip(request,a,b) or not peer.is_empty() and _grip(peer,b,a): continue
					var hits := probe.pair(span,a,b,not peer.is_empty())
					var key := JSON.stringify([a.entity,a.part,b.entity,b.part])
					for hit in hits.get("contacts",[]):
						if hit.enter>=last and first<last: continue
						var initial: bool = hit.initial and (hit.enter==first or touching.get(key,-1)==pair[0])
						if initial and hit.exit==pair[1]: touching[key] = pair[1]
						else: touching.erase(key)
						var leaving := false
						if initial:
							var start := Geometry.separate(Geometry.sample(a,0),Geometry.sample(b,0))
							var end := Geometry.separate(Geometry.sample(a,1),Geometry.sample(b,1))
							leaving = hit.gap>=start.gap-ctx.precision.meters and end.gap>start.gap
						answer.contacts.append({"from":hit.enter,"to":mini(last,hit.exit+1),"leaving":leaving,
							"subject":a.entity,"part":a.part,"surface":b.part,"object":b.entity,
							"penetration":hit.state in ["overlap","uncertain"] or hit.entry_state=="overlap","initial":initial})
		for root in roots+peer.get("roots",[]):
			if not span.subtree([root]).keys().any(func(k):return bodies.has(k) or span.pieces(k).any(func(p):return "physical" in p.shape.uses)):
				answer.uncovered.append({"from":pair[0],"to":pair[1],"source":"missing_envelope"})
		answer.get_or_add("openings",[]).append_array(probe.openings)
		answer.widths.append_array(probe.widths)
		answer.uncovered.append_array(probe.gaps)
	if peer.is_empty() and not area.is_empty():
		answer.ranges = area.values()
	if local_motion:
		answer.motion_end = motion.at
		if motion.at<last and (not request.get("allocation",false) or answer.get("openings",[]).any(func(g):return moving.has(g.source) and view.mouths.get(g.id,{}).has("local"))): answer.uncovered.append({"from":maxi(first,motion.at),"to":last,"source":"motion"})
	return answer

static func _grip(request: Dictionary, piece: Dictionary, target: Dictionary) -> bool:
	return piece.entity==request.actor and target.entity==request.get("surface") and piece.part==request.get("grip") and target.part==request.get("patch")

static func _reaches(span, request: Dictionary, own: Dictionary, epsilon: float, u: float) -> bool:
	var grip: Dictionary = request.reach
	var chain: Array = span.path_of(request.actor)
	if chain.is_empty(): return false
	var start: Vector3 = preload("index.gd").transform(chain,u).origin
	var finish: Vector3 = grip.point
	if grip.has("local"):
		var target: Array = span.path_of(grip.surface)
		if target.is_empty(): return false
		finish = preload("index.gd").transform(target,u)*grip.local
	if start.distance_to(finish)>grip.distance: return false
	for shape in span.near(AABB(start,Vector3.ZERO).expand(finish).grow(epsilon),"physical",{}):
		if own.has(shape.entity) and shape.entity!=grip.surface: continue
		var clipped := Geometry.clip(Geometry.sample(shape,u),start,finish)
		if clipped.is_empty() or clipped.exit<=0 or clipped.enter>=1.0: continue
		if shape.entity==grip.surface and (request.get("pickup",false) or (1.0-clipped.enter)*start.distance_to(finish)<=epsilon): continue
		return false
	return true
