extends RefCounted
const Geometry = preload("../spatial/vehicle_contact.gd")
const Fixed = preload("structure.gd")

# Independent contacts compete for the same finite material at this cut.
# A new branch can spend only the remainder confirmed by its last receiver.
static func divide(root: String,spec: Dictionary,state: Dictionary,inputs: Array,ports: Dictionary) -> Dictionary:
	var routes := []
	for input in inputs:
		var lot: Dictionary = ports.available.call(input.source,input.slot)
		if lot.has("error"): return lot
		if lot.is_empty() or lot.claimed or lot.until<input.scene.cut.at: return {"error":"unassigned_contact"}
		var hit: Dictionary = input.hit
		var path: Dictionary = input.scene.path
		var division := {"shares":{},"pass":{},"stopped":0.0}
		var branch := {"source":input.source,"slot":input.slot,"division":division}
		routes.append({"input":input,"allocation":branch,"grant":lot,"amount":lot.amount,"layers":path.layers,"exit":path.exit})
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
			if route.left<=0 or route.cursor>=route.layers.size() or route.has("targets"): continue
			var start: float = route.layers[route.cursor].start
			var speed: float = route.input.hit.get("speed",0)
			if speed>0 and start>route.input.scene.epsilon+speed/1000000.0: continue
			route.last_front = route.layers[route.cursor]
			var parallel := []
			var weight := 0.0
			while route.cursor<route.layers.size():
				var face: Dictionary = route.layers[route.cursor]
				if face.start-start>route.input.scene.epsilon: break
				parallel.append(face)
				weight += face.weight
				route.cursor += 1
			# Concurrent cover shares the incoming amount. A fixed patch
			# cannot consume the fraction belonging to an adjacent patch.
			route.front = route.left
			route.weight = weight
			for face in parallel:
				if face.kind!="component":
					route.get_or_add("targets",[]).append(face)
					continue
				route.visited.append(face.token)
				var factor: float = spec.parts[face.zone].get("response",{}).get(route.input.kind,1.0)
				var portion: float = route.left*face.weight/weight
				var front: Dictionary = fronts.get_or_add(face.zone,{"work":0.0,"routes":[]})
				front.work += portion*factor
				if factor>0: front.routes.append({"route":route,"amount":portion})
		if fronts.is_empty(): break
		for k in fronts:
			var front: Dictionary = fronts[k]
			if front.work<=0: continue
			var used: float = consumed.get(k,0.0)
			var spend := minf(front.work,maxf(0.0,state.parts[k].remaining-used))
			consumed[k] = used+spend
			for share in front.routes:
				share.route.left = maxf(0.0,share.route.left-share.amount*spend/front.work)
	var pending := []
	var travel := []
	var allocations := []
	for route in routes:
		var input: Dictionary = route.input
		var division: Dictionary = route.allocation.division
		var left: float = route.left
		var visited: Array = route.visited
		var targets: Array = route.get("targets",[])
		var weight := 0.0
		for face in targets: weight += face.weight
		var speed: float = input.hit.get("speed",0.0)
		var gap: float = input.hit.point.distance_to(route.exit)
		var threshold: float = input.scene.epsilon+speed/1000000.0
		if route.cursor<route.layers.size(): gap = minf(gap,route.layers[route.cursor].start)
		division.stopped = route.amount-left
		if left>0 and not targets.is_empty():
			var budget := minf(left,route.front*weight/route.weight)
			var rest: float = route.amount
			var spent := 0.0
			for face in targets:
				var amount := minf(rest,maxf(0,budget-spent)) if face==targets.back() else minf(maxf(0,budget-spent),budget*face.weight/weight)
				if amount<=0: continue
				var token := "%010d" % division.shares.size()
				var basis := {"work":amount,"point":face.point,"normal":input.hit.normal.normalized(),"exit":face.exit}
				division.shares[token] = {"to":"H4" if face.kind=="person" else "E5","subject":face.id,"basis":basis,"original":input.scene.cut.seq,"zone":face.zone}
				pending.append({"source":input.source,"slot":input.slot,"token":token,"visited":visited+targets.map(func(t):return t.token),
					"kind":input.kind,"exterior":input.exterior,"speed":speed,"direction":basis.normal,"basis":[input.scene.cut.seq,input.scene.cut.at]})
				spent += amount
				rest -= amount
			# Store the exact subtraction order used by E2.
			division.stopped = minf(rest,route.amount-left)
			if left>budget and rest>division.stopped:
				division.carry = true
				pending.append({"source":input.source,"slot":input.slot,"token":"","kind":input.kind,"exterior":input.exterior})
			else: division.stopped = rest
		elif left>0 and input.exterior and (route.grant.get("halt",false) or route.grant.get("hard",-1)==input.scene.cut.at):
			division.stopped = route.amount
		elif left>0 and input.exterior and speed>0 and gap>threshold:
			var due: int = input.scene.cut.at+ceili(gap*1000000.0/speed)
			var direction: Vector3 = input.hit.normal.normalized()
			var target: Vector3 = input.hit.point+direction*gap
			var auth: Dictionary = route.grant
			if auth.until==input.scene.cut.at:
				auth = ports.extend.call(input.source,input.slot,due)
			if auth.has("error"): return auth
			var limit := mini(auth.get("until",-1),auth.get("edge",-1))
			if limit>input.scene.cut.at:
				if due>limit:
					due = limit
					target = input.hit.point+direction*(speed*float(due-input.scene.cut.at)/1000000.0)
				division.transit = {"start":input.scene.cut.at,"origin":input.hit.point,"point":target,"due":due,"root":root,"direction":direction,"speed":speed,"visited":visited.duplicate()}
				travel.append({"start":input.scene.cut.at,"origin":input.hit.point,"due":due,"hit":{"normal":direction,"point":target,"speed":speed},
					"kind":input.kind,"visited":visited,"exterior":true,"slot":str(allocations.size())+"/balance"})
			else:
				# The original owner can see and renew this unspent slot;
				# it cannot become absorption or an invented outside exit.
				return {"error":"pending_renewal"}
		elif left>0 and input.exterior:
			if not route.grant.has("quantum"): return {"error":"missing_vehicle_origin"}
			var quantum: float = route.grant.quantum
			var returned := preload("../world/measure.gd").transferable(left,quantum)
			division.stopped = route.amount-returned
			if returned>0:
				division["pass"].outside = {"to":"H5","amount":returned,"contact":{"version":2,"at":input.scene.cut.at,
					"point":route.exit,"direction":input.hit.normal,"speed":speed,
					"subject":root,"error":input.scene.epsilon,"kind":input.kind}}
		else:
			division.stopped = route.amount
		# A hard expiry or a sub-quantum remnant also ends an intact
		# carrier. Never infer a stop from the hull envelope alone.
		if input.exterior and route.grant.get("entry",false) and (not division.shares.is_empty() or division.stopped==route.amount and division["pass"].is_empty()):
			if route.has("last_front") and route.last_front.get("exterior",false):
				route.allocation.skin = route.last_front.exit
			elif route.cursor==0 and not input.scene.path.get("inside_room",false):
				route.allocation.skin = input.hit.point
		route.allocation.visited = visited+targets.map(func(t):return t.token)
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
	var path: Dictionary = scene.rays.get(key,{"error":"missing_pressure_basis"})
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
