extends RefCounted
const Fixed = preload("structure.gd")
const Exposure = preload("environment.gd")
var _models := {}
var _facts
var _station: Callable
var _reach: Callable
var _supply: Callable
var _reservation: Callable
var _zones := {}
var _own := []
var _seat: Callable
var _current: Callable

func install(models: Dictionary,facts,ports: Dictionary) -> void:
	_models = models
	_facts = facts
	_station = ports.station
	_reach = ports.reach
	_supply = ports.supply
	_reservation = ports.reservation
	_zones = ports.zones.duplicate()
	_own = ports.own.duplicate()
	_seat = ports.authority.seat
	_current = ports.authority.current_recovery

func port() -> Dictionary:
	return {"handoff":handoff,"station_use":station_use,"step_basis":step_basis,"method":method,"can":eligible,"step":perform,"reserve":resources}

# E3 presents only the reference of its own completed movement/transfer.
# This is evidence for a group proposal. No change to presence occurs here.
func handoff(root: String, effect: Array, cut: Dictionary) -> Dictionary:
	if not _current.is_valid() or root not in _own or cut!=_facts.cursor(): return {}
	var state: Dictionary = _facts.read(root,["hull"],cut).get("facts",{}).get("hull",{})
	var receipt: Dictionary = state.get("recovery",{})
	var key: String = receipt.get("motion",receipt.get("receipt",""))
	if key=="" or _facts.receipt(key).get("effect")!=effect or not _current.call(root,receipt): return {}
	var roots := [root]
	var basis := {"effect":effect.duplicate(),"at":receipt.at,"vehicles":roots,"operator":receipt.operator}
	if receipt.get("completed")=="received" and receipt.has("rear"):
		basis.rear = receipt.rear.post
		return basis
	if not _zones.has(receipt.get("zone")): return {}
	var box: AABB = _zones[receipt.zone]
	if receipt.source=="tow":
		if receipt.tractor not in _own: return {}
		roots.append(receipt.tractor)
	for id in roots:
		var pose: Dictionary = _facts.position(id,cut)
		if pose.status!="ok" or not preload("../world/zone.gd").contains(box,pose.pose.point): return {}
	basis.zone = receipt.zone
	return basis

# P3. An installed operation is bound to its real station operator and
# the same generations as the other devices contributing to that use.
func station_use(mount: String, item: String, operator: String, name: String, fn: String, cut: Dictionary) -> Dictionary:
	var socket: Dictionary = _facts.read(mount,["hull"],cut).get("facts",{}).get("hull",{}).get("interface",{})
	if not socket.get("mounted",false): return {}
	var state: Dictionary = _facts.read(socket.vehicle,["hull"],cut).get("facts",{}).get("hull",{})
	var use: Dictionary = state.get("uses",{}).get(name,{})
	if not use.get("available",false) or use.operator!=operator or operator=="": return {}
	var spec: Dictionary = _models[state.model].uses[name]
	if not spec.has("station"): return {}
	if _station.call(operator,spec.get("action",name),cut).get("status")!="ok": return {}
	var selected: Dictionary = use.devices.get(socket.part,{})
	if selected.get("item")!=item or selected.get("mode",{}).get("function")!=fn: return {}
	var tools := []
	for k in use.devices:
		var tool: Dictionary = use.devices[k]
		if not tool.has("mode"): return {}
		if k==socket.part: continue
		tools.append({"id":tool.item,"mount":Fixed.identity(socket.vehicle,k),
			"purpose":tool.mode.function,"mode":tool.mode.duplicate(true),"cost":tool.mode.cost})
	return {"station":Fixed.identity(socket.vehicle,spec.station),"mount":mount,
		"epoch":selected.mode.epoch,"mode":selected.mode.duplicate(true),"tools":tools}

func invalidate(id: String,seat: String,cut: Dictionary):
	return _reservation.call(id,seat,cut)

func method(plan: Dictionary,cut: Dictionary) -> Dictionary:
	var state: Dictionary = _facts.read(plan.item,["hull"],cut).get("facts",{}).get("hull",{})
	var rule: Dictionary = _models.get(state.get("model"),{}).get("methods",{}).get(plan.method,{})
	if rule.is_empty(): return {}
	if plan.has("exit_zone"):
		if plan.item not in _own or not _zones.has(plan.exit_zone): return {}
		if rule.steps.back().effect not in ["drive","tow"]: return {}
		if rule.steps.back().effect=="tow" and plan.get("tractor") not in _own: return {}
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
			"receive":
				valid = state.recovery.get("receipt")==prior.key and state.recovery.recipient==plan.get("recipient")
				valid = valid and state.recovery.get("rear",{}).get("post")==plan.get("rear_post") and prior.operator==_operator(plan,index)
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
	if plan.has("exit_zone") and index==rule.steps.size()-1:
		current.boundary = _zones[plan.exit_zone]
	return {"model":state.model,"index":index,"rule":current,"epoch":patch.revision}

func _operator(plan: Dictionary,index: int) -> String:
	return preload("../resources/action_methods.gd").vehicle_operator(plan,index)

func resources(plan: Dictionary,rule: Dictionary,index: int) -> Array:
	var need := [["vehicle",plan.item],["place",Fixed.identity(plan.item,rule.part)]]
	for item in rule.mounted:
		need.append(["device",item.id])
		for resource in item.mode.resources: need.append({"key":[rule.operator,resource],"source":item.id,"use":item.purpose})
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
		if movement:
			# Assistants on this step must travel with the group. Passengers
			# do not participate in the active team or supply a signature.
			if actor!=driver:
				var seat: String = _seat.call(actor)
				var station: Dictionary = _facts.read(seat,["placement"],cut).get("facts",{})
				var root: String = station.get("placement",{}).get("host","")
				if root!=plan.item and (step.effect!="tow" or root!=plan.tractor): return {"status":"not_aboard"}
			continue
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
			var reached: Vector3 = job.reached
			state.recovery = {"completed":"","source":step.effect,"point":reached,"operator":rule.operator,"at":cut.at,"motion":key,"coupling":step.get("coupling",0.0),
				"tractor":plan.get("tractor",""),"attached":step.effect=="tow"}
			if rule.has("boundary"):
				if not preload("../world/zone.gd").contains(rule.boundary,reached): return {"status":"outside_zone"}
				state.recovery.zone = plan.exit_zone
		"release": state.recovery = {"completed":""}
		"receive":
			var pose: Dictionary = _facts.position(plan.item,cut)
			if pose.status!="ok": return {"status":"missing_position"}
			if job.has("rear"):
				var grant: Dictionary = job.rear
				if grant.at!=cut.at or grant.item!=plan.item or grant.operator!=rule.operator or grant.actor!=plan.recipient or grant.step!=job.index:
					return {"status":"conditions_changed"}
				state.recovery = {"completed":"received","recipient":plan.recipient,"operator":rule.operator,"receipt":key,
					"at":cut.at,"rear":grant.duplicate(true),"point":pose.pose.point}
			else:
				# A local exchange grants no custody to the rear.
				state.recovery = {"completed":"","recipient":plan.recipient,"operator":rule.operator,"receipt":key,"at":cut.at}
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
	if rule.has("boundary"): part.record.zone = plan.exit_zone
	if step.effect=="receive":
		part.record.recipient = plan.recipient
		if job.has("rear"): part.record.rear = job.rear.duplicate(true)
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
	_seat = Callable()
	_current = Callable()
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
