extends RefCounted
const Geometry = preload("../spatial/vehicle_contact.gd")
const Fixed = preload("structure.gd")

# Independent contacts compete for the same finite material at this cut.
# A new branch can spend only the remainder confirmed by its last receiver.
static func divide(root: String,spec: Dictionary,state: Dictionary,inputs: Array,ports: Dictionary) -> Dictionary:
	var routes := []
	for input in inputs:
		var lot: Dictionary = ports.available.call(input.source,input.slot)
		if lot.is_empty() or lot.claimed or lot.until<input.scene.cut.at: return {"error":"unassigned_contact"}
		var hit: Dictionary = input.hit
		var path := Geometry.trace(input.scene,hit,input.visited)
		if path.get("error")=="outside_target" and input.has("due"):
			path = {"layers":[],"exit":hit.point}
		if path.has("error"): return path
		var division := {"shares":{},"pass":{},"stopped":0.0}
		var branch := {"source":input.source,"slot":input.slot,"division":division}
		routes.append({"input":input,"allocation":branch,"amount":lot.amount,"layers":path.layers,"exit":path.exit})
	# Advance only fronts that have reached the next fixed layer. A stopped
	# branch has no claim on material deeper inside the vehicle.
	var consumed := {}
	for route in routes:
		route.left = route.amount
		route.visited = route.input.visited.duplicate()
		route.cursor = 0
	while true:
		var fronts := {}
		for route in routes:
			if route.left<=0 or route.cursor>=route.layers.size(): continue
			var face: Dictionary = route.layers[route.cursor]
			if face.kind!="component": continue
			var speed: float = route.input.hit.get("speed",0)
			if speed>0 and face.start>route.input.scene.epsilon+speed/1000000.0: continue
			route.cursor += 1
			route.visited.append(face.id)
			var factor: float = spec.parts[face.zone].get("response",{}).get(route.input.kind,1.0)
			var front: Dictionary = fronts.get_or_add(face.zone,{"work":0.0,"routes":[]})
			front.work += route.left*factor
			if factor>0: front.routes.append(route)
		if fronts.is_empty(): break
		for k in fronts:
			var front: Dictionary = fronts[k]
			if front.work<=0: continue
			var used: float = consumed.get(k,0.0)
			var spend := minf(front.work,maxf(0.0,state.parts[k].remaining-used))
			consumed[k] = used+spend
			for route in front.routes: route.left *= 1.0-spend/front.work
	var pending := []
	var travel := []
	var allocations := []
	for route in routes:
		var input: Dictionary = route.input
		var division: Dictionary = route.allocation.division
		var left: float = route.left
		var visited: Array = route.visited
		var first := -1.0
		var targets := []
		var weight := 0.0
		var speed: float = input.hit.get("speed",0.0)
		var gap: float = input.hit.point.distance_to(route.exit)
		var threshold: float = input.scene.epsilon+speed/1000000.0
		for face in route.layers.slice(route.cursor):
			if left<=0: break
			if speed>0 and face.start>threshold:
				gap = face.start
				break
			if face.kind=="component": break
			if first<0: first = face.start
			if face.start-first>input.scene.epsilon: break
			targets.append(face)
			weight += face.weight
		division.stopped = route.amount-left
		if left>0 and not targets.is_empty():
			var rest: float = route.amount
			var spent := 0.0
			for face in targets:
				var amount := minf(rest,maxf(0,left-spent)) if face==targets.back() else minf(maxf(0,left-spent),left*face.weight/weight)
				if amount<=0: continue
				var token := "%010d" % division.shares.size()
				var basis := {"work":amount,"point":face.point,"normal":input.hit.normal.normalized(),"exit":face.exit}
				division.shares[token] = {"to":"H4" if face.kind=="person" else "E5","subject":face.id,"basis":basis}
				pending.append({"source":input.source,"slot":input.slot,"token":token,"visited":visited+targets.map(func(t):return t.id),
					"kind":input.kind,"exterior":input.exterior,"speed":speed,"direction":basis.normal,"basis":[input.scene.cut.seq,input.scene.cut.at]})
				spent += amount
				rest -= amount
			# Store the exact subtraction order used by E2.
			division.stopped = rest
		elif left>0 and input.exterior and speed>0 and gap>threshold:
			var due: int = input.scene.cut.at+ceili(gap*1000000.0/speed)
			var direction: Vector3 = input.hit.normal.normalized()
			var target: Vector3 = input.hit.point+direction*gap
			var auth: Dictionary = ports.available.call(input.source,input.slot)
			if due<=auth.until:
				division.transit = {"point":target,"due":due,"root":root,"direction":direction,"speed":speed,"visited":visited.duplicate()}
				travel.append({"due":due,"hit":{"normal":direction,"point":target,"speed":speed},
					"kind":input.kind,"visited":visited,"exterior":true,"slot":str(allocations.size())+"/balance"})
			else: division.stopped = route.amount
		elif left>0 and input.exterior:
			division.stopped = route.amount-left
			division["pass"].outside = {"to":"H5","amount":left,"contact":{"point":route.exit,
				"normal":input.hit.normal.normalized(),"subject":root,"error":input.scene.epsilon,"kind":input.kind}}
		else:
			division.stopped = route.amount
		allocations.append(route.allocation)
	for k in consumed: Fixed.absorb(state,spec,k,consumed[k],inputs.front().scene.cut.at)
	return {"allocations":allocations,"pending":pending,"travel":travel,"consumed":consumed}

static func pressure(state: Dictionary,subject: String,hit: Dictionary,scene: Dictionary,spec: Dictionary,at: int) -> String:
	var key := JSON.stringify([subject,hit.part])
	var prior: Dictionary = state.pressure.get(key,{})
	if hit.change!="begin" and prior.get("from")!=hit.from: return "pressure_history"
	if hit.change=="end":
		state.pressure.erase(key)
		return ""
	var path := Geometry.trace(scene,hit,[])
	if path.has("error"): return path.error
	var k: String = scene.rows[subject].get("hull",{}).get("interface",{}).get("part","")
	if k=="":
		for face in path.layers:
			if face.kind=="component":
				k = face.zone
				break
	if k=="": return "pressure_without_contact"
	state.pressure[key] = {"from":at,"part":k,"point":hit.point,"normal":hit.normal,
		"load":hit.load,"last":at,"due":-1}
	return ""
