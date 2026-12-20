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

static func predict(flying: Dictionary, start: int, end: int, kit: Dictionary) -> Dictionary:
	var result = {"start":start,"at":end,"paths":{},"final":{}}
	if end<=start:
		return result
	for id in flying:
		var member: Dictionary = flying[id]
		var after = offset(member,(end-start)/US,kit)
		result.final[id] = after
		result.paths[id] = [{"at":start,"point":member.frame.origin,"basis":member.frame.basis},
			{"at":end,"point":after.frame.origin,"basis":after.frame.basis}]
	return result

static func bound(flying: Dictionary, start: int, end: int, kit: Dictionary) -> int:
	var stop = end
	for p in flying.values():
		var distance = kit.precision
		var speed = p.velocity.length()
		var time = sqrt(8.0*distance/kit.gravity)
		if p.has("pivot"):
			time = minf(time, distance/maxf(speed,kit.rest_speed))
		else:
			var bottom: float = (p.frame*Solid.extent(p.pieces)).position.y
			var h = maxf(0.0,bottom-p.base)
			var vy: float = p.velocity.y
			time = minf(time,(vy+sqrt(vy*vy+2*kit.gravity*h))/kit.gravity)
			if h<=distance and vy<=0:
				time = sqrt(2.0*distance/kit.gravity)
		stop = mini(stop,start+maxi(1,ceili(time*US)))
	return stop

static func apply_flight(parts: Dictionary, flight: Dictionary, proof: Dictionary, kit: Dictionary) -> Dictionary:
	var out = {"impacts":{},"strikes":{},"signals":{}}
	var collisions = {}
	for id in flight.final:
		parts[id].merge(flight.final[id],true)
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
		var box: AABB = p.frame*Solid.extent(p.pieces)
		if box.position.y<=p.base+kit.precision and p.velocity.y<0:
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
