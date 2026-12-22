extends RefCounted
const Fixed = preload("structure.gd")
const Exposure = preload("environment.gd")
var _models := {}
var _facts
var _station: Callable
var _reach: Callable
var _supply: Callable
var _reservation: Callable
var _exits := []

func install(models: Dictionary,facts,ports: Dictionary) -> void:
	_models = models
	_facts = facts
	_station = ports.station
	_reach = ports.reach
	_supply = ports.supply
	_reservation = ports.reservation
	_exits = ports.exits.duplicate()

func port() -> Dictionary:
	return {"step_basis":step_basis,"method":method,"can":eligible,"step":perform,"reserve":resources}

func invalidate(id: String,seat: String,cut: Dictionary):
	return _reservation.call(id,seat,cut)

func method(plan: Dictionary,cut: Dictionary) -> Dictionary:
	var state: Dictionary = _facts.read(plan.item,["hull"],cut).get("facts",{}).get("hull",{})
	var rule: Dictionary = _models.get(state.get("model"),{}).get("methods",{}).get(plan.method,{})
	if rule.is_empty(): return {}
	var patch: Dictionary = state.parts[rule.part]
	var done: Dictionary = state.progress.get(plan.method,{})
	var index := 0
	while index<rule.steps.size() and done.has(index):
		var prior: Dictionary = done[index]
		var effect: String = rule.steps[index].effect
		if prior.part!=rule.part or prior.effect!=effect: break
		if prior.get("superseded",false):
			index += 1
			continue
		var valid := false
		match effect:
			"brace": valid = patch.braced
			"free": valid = patch.free
			"isolate": valid = patch.isolated
			"open","close": valid = patch.open==(effect=="open")
			"drive","tow":
				valid = state.recovery.get("motion")==prior.key and state.recovery.get("source")==effect and state.recovery.operator==prior.operator
				valid = valid and state.recovery.get("point")==plan.get("destination") and state.recovery.get("tractor","")==plan.get("tractor","")
			"receive": valid = state.recovery.get("receipt")==prior.key and state.recovery.recipient==plan.get("recipient")
			_: valid = prior.remaining==patch.remaining and prior.team==plan.team and prior.operator==_operator(plan,index)
		if not valid: break
		index += 1
	if index>=rule.steps.size(): return {}
	var step: Dictionary = rule.steps[index]
	var actor := _operator(plan,index)
	var tools := []
	var duration: int = step.duration
	var station := ""
	if step.effect in ["drive","tow"]:
		var vehicle: String = plan.get("tractor","") if step.effect=="tow" else plan.item
		if vehicle=="" or (step.effect=="tow" and vehicle==plan.item): return {}
		var carrier: Dictionary = _facts.read(vehicle,["hull"],cut).get("facts",{}).get("hull",{})
		var use: Dictionary = carrier.get("uses",{}).get(step.get("use","drive"),{})
		if not use.get("available",false) or (actor!="" and actor!=use.operator): return {}
		actor = use.operator
		var function: Dictionary = _models[carrier.model].uses.get(step.get("use","drive"),{})
		if not function.has("station"): return {}
		station = Fixed.identity(vehicle,function.station)
		for part in use.devices:
			var device: Dictionary = use.devices[part]
			if not device.has("mode"): return {}
			var mode: Dictionary = device.mode
			duration = maxi(duration,mode.duration)
			tools.append({"id":device.item,"purpose":mode.function,"cost":mode.cost,"mount":Fixed.identity(vehicle,part),"mode":mode.duplicate(true)})
	if actor not in plan.team: return {}
	var current: Dictionary = rule.duplicate(true)
	current.steps[index].duration = duration
	current.operator = actor
	if station!="": current.driver_station = station
	current.mounted = tools
	return {"model":state.model,"index":index,"rule":current,"epoch":patch.revision}

func _operator(plan: Dictionary,index: int) -> String:
	var assigned: String = plan.get("operators",{}).get(index,plan.get("operator",""))
	if assigned=="" and plan.team.size()==1: return plan.team[0]
	return assigned

func resources(plan: Dictionary,rule: Dictionary,index: int) -> Array:
	var need := [["vehicle",plan.item],["place",Fixed.identity(plan.item,rule.part)]]
	for item in rule.mounted:
		need.append(["device",item.id])
		for resource in item.mode.resources: need.append([rule.operator,resource])
	if plan.has("tractor"): need.append(["vehicle",plan.tractor])
	for actor in plan.team:
		for use in rule.get("resources",[])+["move"]: need.append([actor,use])
	var step: Dictionary = rule.steps[index]
	if rule.has("driver_station") and ["place",rule.driver_station] not in need: need.append(["place",rule.driver_station])
	for resource in step.get("resources",[]):
		if [rule.operator,resource] not in need: need.append([rule.operator,resource])
	for field in ["tool","material"]:
		if step.has(field): need.append(["device",plan[field+"s"][step[field]]])
	var exclusive := [["vehicle",plan.item]]
	if plan.has("tractor"): exclusive.append(["vehicle",plan.tractor])
	if step.has("material"): exclusive.append(["device",plan.materials[step.material]])
	if step.has("tool") and step.get("cost",0)>0: exclusive.append(["device",plan.tools[step.tool]])
	for item in rule.mounted: exclusive.append(["device",item.id])
	return preload("../resources/action_methods.gd").demands(need,rule,step,exclusive)

func eligible(job: Dictionary,cut: Dictionary) -> Dictionary:
	var plan: Dictionary = job.plan
	var rule: Dictionary = job.rule
	var current := method(plan,cut)
	if current.get("epoch")!=job.epoch or current.get("index")!=job.index or plan.team.size()<rule.get("people",1): return {"status":"conditions_changed"}
	var stage: Dictionary = current.rule.duplicate()
	if stage.steps.size()!=job.step_count: return {"status":"conditions_changed"}
	stage.steps = {job.index:stage.steps[job.index]}
	if stage!=rule: return {"status":"conditions_changed"}
	var step: Dictionary = rule.steps[job.index]
	if step.effect=="receive" and (not plan.has("recipient") or plan.recipient not in plan.team or plan.recipient==rule.operator): return {"status":"conditions_changed"}
	var target := Fixed.identity(plan.item,rule.part)
	var where: Dictionary = _facts.position(target,cut)
	if where.status!="ok": return {"status":"conditions_changed"}
	var movement: bool = step.effect in ["drive","tow"]
	var driver := ""
	if movement:
		var vehicle: String = plan.get("tractor","") if step.effect=="tow" else plan.item
		var host: Dictionary = _facts.read(vehicle,["hull"],cut).get("facts",{}).get("hull",{})
		var access: Dictionary = host.get("uses",{}).get(step.get("use","drive"),{})
		driver = access.get("operator","")
		if driver not in plan.team or not access.get("available",false) or (step.effect=="tow" and vehicle==plan.item): return {"status":"conditions_changed"}
	for actor in plan.team:
		var status: Dictionary = _station.call(actor,step.get("action","service"),cut)
		if status.status!="ok": return {"status":"conditions_changed"}
		if actor==driver: continue
		var anchor: Dictionary = job.anchors[actor]
		if anchor.status!="ok": return {"status":"conditions_changed"}
		if step.effect=="inspect" and actor==rule.operator:
			var part: Dictionary = _facts.read(target,["geometry"],cut).get("facts",{})
			var region: Dictionary = part.get("geometry",{}).get("solids",{}).get(rule.part,{})
			if region.is_empty(): return {"status":"missing_surface"}
			var frame := Transform3D(where.pose.basis,where.pose.point)
			var local: Vector3 = frame.affine_inverse()*anchor.pose.point
			var box: AABB = region.box
			var surface: Vector3 = local.clamp(box.position,box.end)
			if step.has("normal"):
				var axis: int = step.normal.abs().max_axis_index()
				surface[axis] = box.end[axis] if step.normal[axis]>0 else box.position[axis]
				if (local-surface).dot(step.normal)<0: return {"status":"wrong_side"}
			if step.has("access"):
				var gate: Dictionary = _facts.read(Fixed.identity(plan.item,step.access),["passage"],cut).get("facts",{})
				if not gate.get("passage",{}).get("open",false): return {"status":"no_access"}
			if not _reach.call(actor,target,anchor.pose.point,frame*surface,rule.reach,true): return {"status":"out_of_reach"}
		elif not _reach.call(actor,target,anchor.pose.point,where.pose.point,rule.reach): return {"status":"conditions_changed"}
	return {"status":"ok"}

func _use(job: Dictionary,cut: Dictionary,key: String) -> Dictionary:
	var step: Dictionary = job.rule.steps[job.index]
	if not step.has("tool") and not step.has("material") and job.rule.mounted.is_empty(): return {"status":"ok"}
	return _supply.call(job.id,job.revision,job.index,key,cut)

func perform(job: Dictionary,key: String,include: Callable,cut: Dictionary) -> Dictionary:
	var plan: Dictionary = job.plan
	var rule: Dictionary = job.rule
	var step: Dictionary = rule.steps[job.index]
	var part = _facts.begin(key,plan.item,"fixed_work",cut,str(job.index))
	var state: Dictionary = part.read(plan.item,["hull"]).hull
	var spec: Dictionary = _models[state.model]
	var k: String = rule.part
	var patch: Dictionary = state.parts[k]
	Exposure.advance(state,spec,cut.at)
	var previous: Dictionary = state.parts.duplicate(true)
	var affected := {k:true} if step.effect in ["brace","free","open","close","isolate"] else {}
	Exposure.settle_loads(state,spec,cut.at,affected)
	var receipt := _use(job,cut,key)
	if receipt.status!="ok": return receipt
	var cost: int = step.get("cost",0)
	if step.has("material"): cost += step.get("quantity",1)
	for item in rule.mounted: cost += item.cost
	var sign: Dictionary = step.get("feedback",{}).duplicate(true)
	match step.effect:
		"inspect":
			var observable: String = "deformed" if patch.strain>0 else "unconfirmed"
			if step.has("access"): observable = "damaged" if patch.remaining<spec.parts[k].strength else "intact"
			sign = step.get("readings",{}).get(observable,sign)
		"brace": patch.braced = true
		"free": patch.free = true
		"open","close":
			if not patch.free and patch.remaining<=spec.parts[k].strength*spec.parts[k].get("jam",-1): return {"status":"obstructed"}
			patch.open = step.effect=="open"
		"isolate": patch.isolated = true
		"drive","tow":
			state.recovery = {"completed":"","source":step.effect,"point":plan.destination,"operator":rule.operator,"at":cut.at,"motion":key,"coupling":step.get("coupling",0.0),
				"tractor":plan.get("tractor",""),"attached":step.effect=="tow"}
		"release": state.recovery = {"completed":""}
		"receive":
			var pose: Dictionary = _facts.position(plan.item,cut)
			if pose.status!="ok": return {"status":"missing_position"}
			state.recovery = {"completed":"received","recipient":plan.recipient,"operator":rule.operator,"receipt":key,
				"at":cut.at,"team":plan.team.duplicate(),"point":pose.pose.point}
		"withdraw":
			var proof: Dictionary = state.recovery
			var pose: Dictionary = _facts.position(plan.item,cut)
			if pose.status!="ok" or proof.get("point")!=pose.pose.point or not _exits.any(func(area):return area.has_point(pose.pose.point)):
				return {"status":"not_withdrawn"}
			if proof.get("source")=="tow":
				if not proof.get("attached",false) or plan.get("tractor")!=proof.tractor: return {"status":"released"}
				var tractor: Dictionary = _facts.position(proof.tractor,cut)
				if tractor.status!="ok" or tractor.pose.point.distance_to(pose.pose.point)>step.get("coupling",rule.reach): return {"status":"not_attached"}
				proof.completed = "towed"
			elif proof.get("source")=="drive": proof.completed = "self"
			else: return {"status":"missing_motion"}
			proof.at = cut.at
	if step.effect in ["open","close","brace","free","isolate"]: patch.revision += 1
	if job.index+1<job.step_count:
		var completed: Dictionary = state.progress.get_or_add(plan.method,{})
		for index in completed:
			if index>=job.index: continue
			var prior: Dictionary = completed[index]
			if (step.effect in ["open","close"] and prior.effect in ["open","close"]) or (step.effect in ["release","receive","drive","tow"] and prior.effect in ["drive","tow","receive","release"]):
				prior.superseded = true
		completed[job.index] = {"remaining":patch.remaining,"part":k,"effect":step.effect,"revision":patch.revision,"team":plan.team.duplicate(),"operator":rule.operator,"key":key}
	else: state.progress.erase(plan.method)
	state.revision += 1
	Exposure.settle_support_changes(state,spec,previous,cut.at,affected)
	Exposure.changed(state,spec,previous,cut.at)
	Exposure.reschedule(state,spec,cut.at,affected)
	state.next = Exposure.deadline(state)
	part.record = {"operator":rule.operator,"part":k,"effect":step.effect,"method":plan.method,"step":job.index,"team":plan.team.duplicate(),"spent":cost}
	part.set_fact(plan.item,"hull",state)
	var local_id := Fixed.identity(plan.item,k)
	var local = _facts.begin(key,local_id,"local_work",cut,str(job.index))
	if step.effect in ["open","close"]:
		var projection := Fixed.projection(plan.item,k,spec,state)
		var before: Dictionary = local.read(local_id,projection.keys())
		for field in projection:
			if before.get(field)!=projection[field]: local.set_fact(local_id,field,projection[field])
		if local.edits.get(local_id,{}).has("geometry"):
			local.spatial = {"subject":local_id,"reshape":"active"}
	local.emit_here(Fixed.signals(plan.item,step.get("signals",{})),cut.at)
	if not local.edits.is_empty() or not local.pulses.is_empty(): include.call(local)
	include.call(part)
	return {"status":"submitted","cost":cost,"epoch":patch.revision,"emission":{},"sign":sign.duplicate(true),
		"rescue":step.get("outward",false) and step.effect in ["free","brace"]}

func close() -> void:
	_facts = null
	_station = Callable()
	_reach = Callable()
	_supply = Callable()
	_reservation = Callable()

func step_basis(job: Dictionary, _cut: Dictionary) -> Dictionary:
	var step: Dictionary = job.rule.steps[job.index]
	var amount: int = step.get("cost",0)
	var measures := {}
	if step.has("tool"): measures["tool/"+step.tool] = amount
	if step.has("material"):
		measures["material/"+step.material] = step.get("quantity",1)
		amount += step.get("quantity",1)
	for item in job.rule.mounted:
		measures["mode/"+item.id] = item.cost
		amount += item.cost
	measures.charge = amount
	return measures
