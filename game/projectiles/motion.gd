extends RefCounted
## Position, velocity and distance are always evaluated from the physical
## change of law. An intermediate publication cannot round or re-anchor them.

static func launch(output: Dictionary, proof: Dictionary, rule: Dictionary) -> Dictionary:
	var branch := {"source":output.source.duplicate(),"slot":output.slot,"profile":proof.profile,
		"line":JSON.stringify([output.source,output.slot]),"met":{},"origin":output.at,"at":output.at,"point":output.start,"velocity":output.direction*rule.speed,
		"acceleration":rule.get("acceleration",Vector3.ZERO),"phase":0,"range":rule.range,
		"end":proof.until,"cursor":output.at,"inside":{},"amount":proof.amount}
	if rule.has("support"):
		branch.seed = {"source":output.source.duplicate(),"slot":output.slot,"sequence":0,"profile":proof.profile}
		if rule.support.source=="onboard": branch.scan = output.at+rule.sensor.period
		elif not proof.get("supported",false):
			steer(branch,rule,{"lost":true,"at":output.at,"usable":output.at,"until":output.at})
		if proof.has("guidance"):
			steer(branch,rule,proof.guidance)
	return branch

static func _addresses(branch: Dictionary,input: Dictionary) -> bool:
	return input.lost or not branch.has("signal_lock") or input.get("signal")==branch.signal_lock

# Inputs here are already paid and measured. Preserve the current anchor
# until a reading becomes usable. Failure to obtain evidence is not loss.
static func steer(branch: Dictionary, rule: Dictionary, input: Dictionary) -> void:
	var at: int = branch.cursor
	if input.usable>at:
		if branch.has("incoming"):
			branch.get_or_add("queued",[]).append(input.duplicate(true))
		else: branch.incoming = input.duplicate(true)
		return
	# Multiple samples can be in progress before the initial lock. A
	# reading about another signal neither renews nor invalidates this one.
	if not _addresses(branch,input): return
	branch.erase("expiry")
	branch.merge(sample(branch,at),true)
	branch.at = at
	branch.control = input.duplicate(true)
	var lost: bool = input.lost or input.until<=at
	if lost:
		branch.control.lost = true
		branch.erase("scan")
		branch.erase("incoming")
		branch.erase("queued")
		branch.erase("guidance_end")
		match rule.support.loss:
			"stop": branch.end = at
			"coast":
				branch.acceleration = Vector3.ZERO
				branch.phase = rule.get("segments",[]).size()
			"unguided":
				branch.acceleration = rule.get("acceleration",Vector3.ZERO) if branch.phase==0 else rule.segments[branch.phase-1].acceleration
		return
	if input.has("signal"): branch.signal_lock = input.signal
	branch.guidance_end = input.until
	branch.velocity = input.direction.normalized()*branch.velocity.length()

static func primitive(x: float, perpendicular: float) -> float:
	if perpendicular<=0.0: return 0.5*x*absf(x)
	return 0.5*(x*sqrt(x*x+perpendicular*perpendicular)+perpendicular*perpendicular*asinh(x/perpendicular))

static func distance(v: Vector3, a: Vector3, seconds: float) -> float:
	var magnitude := a.length()
	if magnitude==0: return v.length()*seconds
	var x := v.dot(a)/magnitude
	var y := v.cross(a).length()/magnitude
	return maxf(0.0,(primitive(x+magnitude*seconds,y)-primitive(x,y))/magnitude)

static func sample(branch: Dictionary, at: int) -> Dictionary:
	var dt := float(at-branch.at)*0.000001
	var a: Vector3 = branch.acceleration
	var v: Vector3 = branch.velocity
	return {"point":branch.point+(v+0.5*dt*a)*dt,"velocity":v+a*dt,
		"range":branch.range-distance(v,a,dt)}

static func until_change(branch: Dictionary, rule: Dictionary) -> int:
	var stop: int = mini(branch.end,branch.get("guidance_end",branch.end))
	if branch.has("incoming"): stop = mini(stop,branch.incoming.usable)
	var phases: Array = rule.get("segments",[])
	if branch.phase<phases.size():
		stop = mini(stop,branch.origin+phases[branch.phase].at)
	if sample(branch,stop).range>0: return stop
	var left: int = branch.cursor
	while left<stop:
		var mid: int = left+((stop-left)>>1)
		if sample(branch,mid).range>0: left = mid+1
		else: stop = mid
	return stop

static func span(branch: Dictionary, rule: Dictionary, through: int) -> Dictionary:
	var start := sample(branch,branch.cursor)
	var target := sample(branch,through)
	var span_time := float(through-branch.cursor)*0.000001
	if branch.has("tail"):
		start = branch.tail
		span_time = branch.tail.seconds
	var dt := span_time
	if target.range<0 and not branch.has("tail"):
		var lo := 0.0
		while dt-lo>0.000000000001:
			var mid := (dt+lo)*0.5
			if mid==dt or mid==lo: break
			if distance(start.velocity,branch.acceleration,mid)<start.range: lo = mid
			else: dt = mid
	var endpoint: Vector3 = target.point if target.range>=0 else start.point+(start.velocity+branch.acceleration*(0.5*dt))*dt
	return {"law":{"at":branch.at,"point":branch.point,"velocity":branch.velocity},
		"trace":branch.signal,"signals":rule.get("signals",{}),"encounter_signals":rule.get("encounter_signals",{}),"profile":branch.profile,"amount":branch.amount,"line":branch.line,"order":branch.order,"met":branch.met.duplicate(),"point":start.point,"end":endpoint,"tail":branch.has("tail"),"history":branch.get("tail",{}).get("history",{}),"velocity":start.velocity,
		"acceleration":branch.acceleration,"seconds":dt,"inside":branch.inside.duplicate(true),
		"terminal":through>=branch.end or target.range<=0 or stops_at(branch,rule,through),"radius":rule.radius,"error":rule.tolerance}

static func stops_at(branch: Dictionary, rule: Dictionary, at: int) -> bool:
	if not rule.has("support") or rule.support.loss!="stop": return false
	if branch.has("incoming") and branch.incoming.usable==at:
		var input: Dictionary = branch.incoming
		return _addresses(branch,input) and (input.lost or input.until<=at)
	return false

static func advance(branch: Dictionary, rule: Dictionary, at: int) -> void:
	branch.cursor = at
	var segments: Array = rule.get("segments",[])
	if branch.phase<segments.size() and at==branch.origin+segments[branch.phase].at:
		branch.merge(sample(branch,at),true)
		branch.at = at
		branch.acceleration = segments[branch.phase].acceleration
		branch.phase += 1
	if branch.get("guidance_end",-1)==at:
		# A new payment at this cut may renew the instrument. Expire
		# only after all the actual same-time receipts have been read.
		branch.expiry = at
		branch.erase("guidance_end")
	while branch.has("incoming") and branch.incoming.usable<=at:
		var current: Dictionary = branch.incoming
		branch.erase("incoming")
		if not branch.get("queued",[]).is_empty(): branch.incoming = branch.queued.pop_front()
		steer(branch,rule,current)

# Split only complete units. The fractional order is stable under a different
# traversal order or a different publication size.
static func split(amount: float, quantum: float, weights: Dictionary) -> Dictionary:
	var total := 0.0
	var labels := weights.keys()
	labels.sort()
	for key in labels: total += weights[key]
	if total<=0.0: return {}
	var count := roundi(amount/quantum)
	var left := count
	var ranked := []
	var assigned := {}
	for key in labels:
		var share: float = count*(weights[key]/total)
		var units := floori(share)
		assigned[key] = units
		left -= units
		ranked.append({"name":key,"remainder":share-units})
	ranked.sort_custom(func(a,b): return a.remainder>b.remainder if a.remainder!=b.remainder else a.name<b.name)
	for i in left: assigned[ranked[i].name] += 1
	for key in labels: assigned[key] *= quantum
	return assigned

# P04 gives each face a ceiling. P09e gives the whole eligible front one
# direction budget, including paths that will never hit anything. Allocate
# each of those columns against the remaining integral face capacities.
static func front(amount: float,rule: Dictionary,weights: Dictionary,regions: Dictionary,terminal: bool) -> Dictionary:
	var quantum: float = rule.quantum
	var portions := split(amount,quantum,weights)
	var by_face := {}
	var room := {}
	var count := 0
	for face in portions:
		by_face[face] = {"direct":portions[face]}
		if terminal or regions[face].kind=="vehicle" or not rule.has("distribution"): continue
		var units := roundi(portions[face]/quantum)
		if units==0: continue
		room[face] = units
		count += units
	if count>0:
		var limits := split(count,1.0,rule.distribution)
		for index in rule.children.size():
			var direction := str(index)
			var assignments := split(limits[direction],1.0,room)
			for face in room:
				var taken := roundi(assignments.get(face,0.0))
				room[face] -= taken
				by_face[face][direction] = taken*quantum
				by_face[face].direct = room[face]*quantum
	return {"portions":portions,"by_face":by_face}
