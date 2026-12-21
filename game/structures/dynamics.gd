extends RefCounted
## Velocities use metres per simulation second. Work is apportioned once
## across simultaneous peers, even if several convex pieces meet one peer.
const Frame = preload("frame.gd")
const Solid = preload("solids.gd")
const US = 1000000.0

static func release(part: Dictionary, velocity: Vector3, axis = null) -> void:
	part.moving = true
	part.loose = true
	# Broken joints do not return on landing. The detached material
	# retains only its surviving compressive section.
	if part.wear>=1:
		part.broken = true
		part.wear = 0.0
	part.foundation = false
	part.velocity = velocity
	part.erase("resting")
	if axis!=null:
		part.pivot = axis

static func offset(part: Dictionary, dt: float, kit: Dictionary) -> Dictionary:
	var frame: Transform3D = part.frame
	var v: Vector3 = part.velocity
	var dv = Vector3.DOWN*kit.gravity*dt
	if part.has("pivot"):
		var hinge = part.pivot
		var arm = frame*Solid.extent(part.pieces).get_center()-hinge.point
		var radial = arm.slide(hinge.axis)
		var tangent = hinge.axis.cross(radial).normalized()
		var omega = (v+dv*0.5).dot(tangent)/maxf(kit.precision,radial.length())
		var turn = Basis(hinge.axis,omega*dt)
		frame = Transform3D(turn*frame.basis,hinge.point+turn*(frame.origin-hinge.point))
		v = turn*tangent*(v+dv).dot(tangent)
	else:
		frame.origin += (v+dv*0.5)*dt
		v += dv
	return {"frame":frame,"velocity":v}

# One physical interval per moving piece. Other owners may sample it, but
# only its own endpoint or a real interaction can start another interval.
static func interval(p: Dictionary, start: int, kit: Dictionary) -> Dictionary:
	var seconds := sqrt(8.0 * kit.precision / kit.gravity)
	var extent: AABB = Solid.extent(p.pieces)
	var floor_time := INF
	if p.has("pivot"):
		seconds = minf(seconds,kit.precision/maxf(p.velocity.length(),kit.rest_speed))
	else:
		var height := maxf(0.0,(p.frame*extent).position.y - p.base)
		var vy: float = p.velocity.y
		floor_time = (vy + sqrt(vy*vy + 2.0*kit.gravity*height))/kit.gravity
		if floor_time <= 0:
			# A sliding body already on the floor must make time progress.
			floor_time = sqrt(2.0*kit.precision/kit.gravity)
	var span := maxi(1,ceili(minf(seconds,floor_time)*US))
	var finish := offset(p,span/US,kit)
	var ground := floor_time <= span/US
	if p.has("pivot") and finish.velocity.y < 0 and (finish.frame*extent).position.y <= p.base:
		# Locate the first ground crossing of this short hinge arc in µs.
		var low := 0
		while span-low > 1:
			var mid := low + ((span-low) >> 1)
			var state := offset(p,mid/US,kit)
			if (state.frame*extent).position.y <= p.base:
				span = mid
				finish = state
			else:
				low = mid
		ground = true
	return {"start":start,"due":start+span,"ground":ground,"frame":p.frame,
		"velocity":p.velocity,"finish":finish.frame,"speed":finish.velocity}

# Use the same short chord and rotation interpolation as the G3 sweep.
static func sample(leg: Dictionary, at: int) -> Dictionary:
	if at == leg.start:
		return {"frame":leg.frame,"velocity":leg.velocity}
	if at == leg.due:
		return {"frame":leg.finish,"velocity":leg.speed}
	var u := float(at-leg.start)/float(leg.due-leg.start)
	return {"frame":Transform3D(leg.frame.basis.slerp(leg.finish.basis,u),
		leg.frame.origin.lerp(leg.finish.origin,u)),"velocity":leg.velocity.lerp(leg.speed,u)}

static func predict(air: Dictionary, start: int, end: int) -> Dictionary:
	var result := {"start":start,"at":end,"paths":{},"final":{},"arrivals":{}}
	if end <= start:
		return result
	for id in air:
		var leg: Dictionary = air[id]
		var before: Transform3D = sample(leg,start).frame
		var after := sample(leg,end)
		result.final[id] = after
		result.paths[id] = [{"at":start,"point":before.origin,"basis":before.basis},
			{"at":end,"point":after.frame.origin,"basis":after.frame.basis}]
		if end == leg.due:
			result.arrivals[id] = leg.ground
	return result

static func apply_flight(parts: Dictionary, flight: Dictionary, proof: Dictionary, kit: Dictionary) -> Dictionary:
	var out = {"impacts":{},"strikes":{},"signals":{},"contacts":{}}
	var collisions = {}
	for id in flight.final:
		parts[id].merge(flight.final[id],true)
		if flight.arrivals.has(id):
			out.signals[id] = "travel"
	for hit in proof.get("contacts",[]):
		collisions.get_or_add(hit.a,{})[hit.b] = hit
		if flight.final.has(hit.b):
			var reverse = hit.duplicate()
			reverse.a = hit.b
			reverse.b = hit.a
			reverse.normal = -hit.normal
			collisions.get_or_add(hit.b,{})[hit.a] = reverse
	for id in flight.final:
		var p: Dictionary = parts[id]
		if flight.arrivals.get(id,false) and p.velocity.y < 0:
			var box: AABB = p.frame*Solid.extent(p.pieces)
			p.frame.origin.y += p.base-box.position.y
			var pt = box.get_center()
			pt.y = p.base
			collisions.get_or_add(id,{})[""] = {"a":id,"b":"","normal":Vector3.UP,"point":pt,"kind":"ground"}
		if not collisions.has(id):
			continue
		var original: Vector3 = p.velocity
		var v = original
		var mass: float = Frame.describe(p,kit).mass
		var total = 0.0
		var weights = {}
		var floor_hit = false
		var stops = {}
		var keys = collisions[id].keys()
		keys.sort()
		for other in keys:
			var hit = collisions[id][other]
			var n: Vector3 = hit.normal
			var speed = maxf(0,-original.dot(n))
			if speed<=0:
				continue
			out.contacts[id] = true
			if parts.has(other):
				out.contacts[other] = true
			weights[other] = speed*speed
			total += weights[other]
			v -= minf(0,v.dot(n))*n
			if n.y>0:
				floor_hit = true
				stops[other] = {"point":hit.point,"normal":n,"kind":hit.get("kind","fixture")}
			v = v.move_toward(Vector3.ZERO,speed*kit.materials[p.material].friction)
		if total<=0:
			continue
		p.erase("pivot")
		var work = maxf(0,(original.length_squared()-v.length_squared())*mass*0.5)
		for other in weights:
			var amount = work*weights[other]/total
			var hit = collisions[id][other]
			var radius = kit.cell*0.5
			var region = AABB(hit.point-Vector3.ONE*radius,Vector3.ONE*2*radius)
			var subjects = [id,other] if other!="" else [id]
			for key in subjects:
				var share = amount/subjects.size()
				if parts.has(key) and share>=kit.energy_step:
					out.impacts.get_or_add(key,[]).append({"id":JSON.stringify([id,key,other,flight.at]),
						"action":{"work":share,"region":region},"source":{"motion":id,"at":flight.at}})
				elif key!=id:
					out.strikes.get_or_add(key,[]).append({"part":id,"work":share,"point":hit.point,
						"normal":-hit.normal,"kind":hit.kind,"at":flight.at,"surface":hit.get("second",""),
						"from":flight.start,"region":hit.get("region",region),"relative":hit.get("relative",original)})
		p.velocity = v
		out.signals[id] = "impact"
		if floor_hit and v.length()<=kit.rest_speed:
			p.velocity = Vector3.ZERO
			p.moving = false
			p.resting = stops
			p.foundation = stops.has("")
			out.signals[id] = "settle"
	return out
