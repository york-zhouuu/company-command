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
	return {"method":method,"can":eligible,"step":perform,"reserve":resources}

func invalidate(id: String,seat: String,cut: Dictionary):
	return _reservation.call(id,seat,cut)

func method(plan: Dictionary,cut: Dictionary) -> Dictionary:
	var state: Dictionary = _facts.read(plan.item,["hull"],cut).get("facts",{}).get("hull",{})
	var rule: Dictionary = _models.get(state.get("model"),{}).get("methods",{}).get(plan.method,{})
	if rule.is_empty(): return {}
	var i: int = state.progress.get(plan.method,0)
	if i<0 or i>=rule.steps.size(): return {}
	return {"index":i,"rule":rule.duplicate(true),"epoch":state.parts[rule.part].revision}

func resources(plan: Dictionary,rule: Dictionary) -> Array:
	var need := [["vehicle",plan.item],["place",Fixed.identity(plan.item,rule.part)]]
	if plan.has("tractor"): need.append(["vehicle",plan.tractor])
	for actor in plan.team:
		for use in rule.get("resources",[])+["move"]: need.append([actor,use])
	for item in plan.get("tools",{}).values()+plan.get("materials",{}).values():
		need.append(["device",item])
	return need

func eligible(job: Dictionary,cut: Dictionary) -> bool:
	var plan: Dictionary = job.plan
	var rule: Dictionary = job.rule
	var current := method(plan,cut)
	if current.get("epoch")!=job.epoch or current.get("index")!=job.index or plan.team.size()<rule.get("people",1): return false
	var step: Dictionary = rule.steps[job.index]
	if step.get("cost",0)+job.spent>plan.budget: return false
	if step.effect=="receive" and (not plan.has("recipient") or plan.recipient not in plan.team or plan.recipient==plan.team.front()): return false
	var target := Fixed.identity(plan.item,rule.part)
	var where: Dictionary = _facts.position(target,cut)
	if where.status!="ok": return false
	var movement: bool = step.effect in ["drive","tow"]
	var driver := ""
	if movement:
		var vehicle: String = plan.get("tractor","") if step.effect=="tow" else plan.item
		var host: Dictionary = _facts.read(vehicle,["hull"],cut).get("facts",{}).get("hull",{})
		var access: Dictionary = host.get("uses",{}).get(step.get("use","drive"),{})
		driver = access.get("operator","")
		if driver not in plan.team or not access.get("available",false) or (step.effect=="tow" and vehicle==plan.item): return false
	for actor in plan.team:
		var status: Dictionary = _station.call(actor,step.get("action","service"),cut)
		if status.status!="ok": return false
		if actor==driver: continue
		var anchor: Dictionary = _facts.position(actor,cut)
		if anchor.status!="ok" or not _reach.call(actor,target,anchor.pose.point,where.pose.point,rule.reach): return false
	if step.has("tool") and _tool(job,step,cut,"eligibility",false)==null: return false
	if step.has("material"):
		var quantity: int = step.get("quantity",1)
		var item: String = plan.get("materials",{}).get(step.material,"")
		if quantity<=0 or quantity+step.get("cost",0)+job.spent>plan.budget or item==plan.get("tools",{}).get(step.get("tool","")): return false
		if _supply.call("eligibility",plan.team,item,{"tool":step.material,"cost":quantity},false,0.0,cut)==null: return false
	return true

func _tool(job: Dictionary,step: Dictionary,cut: Dictionary,key: String,charge: bool):
	var item: String = job.plan.get("tools",{}).get(step.tool,"")
	return _supply.call(key,job.plan.team,item,step,charge,step.get("load",0.0),cut)

func perform(job: Dictionary,draft,cut: Dictionary) -> Dictionary:
	var plan: Dictionary = job.plan
	var rule: Dictionary = job.rule
	var step: Dictionary = rule.steps[job.index]
	var part = _facts.begin(draft.key,plan.item,"fixed_work",cut,str(job.index))
	var state: Dictionary = part.read(plan.item,["hull"]).hull
	var spec: Dictionary = _models[state.model]
	var k: String = rule.part
	var patch: Dictionary = state.parts[k]
	Exposure.advance(state,spec,cut.at)
	Exposure.settle_loads(state,spec,cut.at)
	Exposure.accrue(state,spec,cut.at)
	if step.has("tool"):
		var tool = _tool(job,step,cut,draft.key,true)
		if tool==null: return {"status":"missing_tool"}
		draft.include(tool)
	var cost: int = step.get("cost",0)
	if step.has("material"):
		var material: String = plan.get("materials",{}).get(step.material,"")
		var qty: int = step.get("quantity",1)
		if qty<=0 or material==plan.get("tools",{}).get(step.get("tool","")) or cost+qty+job.spent>plan.budget: return {"status":"material_budget"}
		var supply = _supply.call(draft.key,plan.team,material,{"tool":step.material,"cost":qty},true,0.0,cut)
		if supply==null: return {"status":"missing_material"}
		cost += qty
		draft.include(supply)
	var sign: Dictionary = step.get("feedback",{}).duplicate(true)
	match step.effect:
		"inspect":
			var observable: String = "damaged" if patch.remaining<spec.parts[k].strength else "intact"
			sign = step.get("readings",{}).get(observable,sign)
		"brace": patch.braced = true
		"free": patch.free = true
		"open","close":
			if not patch.free and patch.remaining<=spec.parts[k].strength*spec.parts[k].get("jam",-1): return {"status":"obstructed"}
			patch.open = step.effect=="open"
		"isolate": patch.isolated = true
		"drive","tow":
			state.recovery = {"completed":"","source":step.effect,"point":plan.destination,"operator":plan.team.front(),"at":cut.at,
				"tractor":plan.get("tractor",""),"attached":step.effect=="tow"}
		"release": state.recovery = {"completed":""}
		"receive":
			state.recovery = {"completed":"received","recipient":plan.recipient,"at":cut.at,"team":plan.team.duplicate()}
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
	if job.index+1<rule.steps.size(): state.progress[plan.method] = job.index+1
	else: state.progress.erase(plan.method)
	state.revision += 1
	Exposure.reschedule(state,spec,cut.at)
	state.next = Exposure.deadline(state)
	part.record = {"part":k,"effect":step.effect,"method":plan.method,"step":job.index,"team":plan.team.duplicate(),"spent":cost}
	part.set_fact(plan.item,"hull",state)
	part.emit_here(step.get("signals",{}),cut.at)
	draft.include(part)
	if not sign.is_empty(): draft.feedback(sign,cut.at)
	if step.get("outward",false) and step.effect in ["free","brace"]:
		draft.record.outward = "rescue"
		draft.record.active = plan.team.duplicate()
	return {"status":"submitted","cost":cost,"epoch":patch.revision,"emission":{}}

func close() -> void:
	_facts = null
	_station = Callable()
	_reach = Callable()
	_supply = Callable()
	_reservation = Callable()
