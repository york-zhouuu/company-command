extends RefCounted
## P3–P5. Methods describe physical work. No timers or character intents live here.
const Rules = preload("capabilities.gd")
var _owner: WeakRef
var _reach: Callable
var _outputs := {}
var gear:
	get: return _owner.get_ref()

func install(service, reach: Callable) -> void:
	_owner = weakref(service)
	_reach = reach

# C4 supplies only the actor's known model and signs. No real item lookup.
func options(known: Dictionary) -> Array:
	var result := []
	var model: Dictionary = gear.catalogue_entry(known.get("model",""))
	for key in model.get("methods",{}):
		var spec: Dictionary = model.methods[key]
		if spec.has("sign") and spec.sign not in known.get("signs",[]):
			continue
		result.append({"method":key,"purpose":spec.get("purpose",key),"requirements":spec.get("requirements",[]).duplicate(),
			"risk":spec.get("risk",0),"estimate":spec.get("estimate",null),"team":spec.get("people",1)})
	return result

func method(plan: Dictionary, cut: Dictionary) -> Dictionary:
	var item: Dictionary = gear.row(plan.item,cut)
	if item.is_empty():
		return {}
	var rule: Dictionary = gear.definition(item.model).get("methods",{}).get(plan.method,{})
	if rule.is_empty():
		return {}
	var index: int = item.service.repairs.get(plan.method,0)
	if index<0 or index>=rule.steps.size():
		return {}
	return {"method":plan.method,"index":index,"epoch":item.service.epoch,"version":item.service.version,
		"rule":rule.duplicate(true),"model":item.model}

func resources(plan: Dictionary, rule: Dictionary) -> Array:
	var list := [["device",plan.item]]
	for id in plan.get("tools",{}).values()+plan.get("materials",{}).values():
		list.append(["device",id])
	for actor in plan.team:
		for name in rule.get("resources",[]):
			list.append([actor,name])
		if not rule.get("mobile",false):
			list.append([actor,"move"])
	for field in ["station","socket"]:
		if plan.has(field):
			list.append(["place",plan[field]])
	for step in rule.steps:
		for code in step.get("resources",[]):
			list.append([plan.team.front(),code])
	return list

func _near(actor: String, id: String, limit: float, cut: Dictionary) -> bool:
	var a: Dictionary = gear.facts.position(actor,cut)
	var b: Dictionary = gear.facts.position(id,cut)
	return a.status=="ok" and b.status=="ok" and _reach.call(actor,id,a.pose.point,b.pose.point,limit)

func eligible(action: Dictionary, cut: Dictionary) -> bool:
	var plan: Dictionary = action.plan
	var work := method(plan,cut)
	if work.is_empty() or work.epoch!=action.epoch or work.index!=action.index:
		return false
	var rule: Dictionary = work.rule
	var step: Dictionary = rule.steps[action.index]
	var item: Dictionary = gear.row(plan.item,cut)
	if item.service.scrap and not rule.get("salvage",false):
		return false
	if item.service.has("falling") or plan.team.size()<rule.get("people",1):
		return false
	if rule.has("station") and not _near(plan.team.front(),plan.get("station",""),rule.reach,cut):
		return false
	if item.placement.get("relation")=="carried" and item.placement.host not in plan.team:
		return false
	for actor in plan.team:
		var row: Dictionary = gear.facts.read(actor,["pose","body_limits","stress_limits"],cut).get("facts",{})
		if row.is_empty() or not _near(actor,plan.item,rule.reach,cut):
			return false
		if rule.has("poses") and row.get("pose") not in rule.poses:
			return false
		for field in ["body_limits","stress_limits"]:
			for limit in row.get(field,{}).values():
				for blocked in limit.get("blocks",[]):
					if blocked in rule.get("resources",[])+step.get("resources",[])+[step.op,plan.method]:
						return false
	for need in step.get("tools",[]):
		var id: String = plan.get("tools",{}).get(need,"")
		var tool: Dictionary = gear.row(id,cut)
		if not tool.get("functions",{}).get(need,false) or not _near(plan.team.front(),id,rule.reach,cut):
			return false
		if tool.placement.get("relation")=="carried" and tool.placement.host not in plan.team:
			return false
	if step.op=="install":
		var socket: String = plan.get("socket","")
		if not _near(plan.team.front(),socket,rule.reach,cut): return false
		var fixed: Dictionary = gear.facts.read(socket,["kind","hull"],cut).get("facts",{})
		if fixed.get("kind")=="component" and not fixed.get("hull",{}).get("interface",{}).get("mounted",false): return false
	return true

func _stock(id: String,team: Array,purpose: String,count: int,mass: float,cut: Dictionary,vehicle: bool) -> Dictionary:
	var item: Dictionary = gear.row(id,cut)
	if item.is_empty(): return {"status":"missing_item"}
	if item.placement.get("host") not in team or (vehicle and item.placement.get("relation")!="carried"):
		return {"status":"not_held"}
	if not item.functions.get(purpose,false): return {"status":"unavailable"}
	var fn: Dictionary = gear.definition(item.model).functions[purpose]
	if vehicle and "H3" not in fn.get("consumers",["H3"]): return {"status":"forbidden"}
	var due: int = gear.energy_due(id,item,cut.at) if vehicle else 0
	if count<0 or count>item.stock-due: return {"status":"insufficient_stock"}
	if mass<0 or fn.get("capacity",0)<mass: return {"status":"overload"}
	return {"status":"ok","row":item}

func _draw(key: String,id: String,kind: String,item: Dictionary,purpose: String,count: int,cut: Dictionary):
	var part = gear.facts.begin(key,id,kind,cut)
	part.read(id,["placement","functions","service","stock"])
	var updated := item.duplicate(true)
	var available := updated.duplicate(true)
	if kind in ["vehicle_use","installed_use"]: Rules.draw(available,gear.energy_due(id,item,cut.at))
	var lots := Rules.draw(available,count)
	for lot in lots:
		updated.service.lots[lot] -= lots[lot]
		if updated.service.lots[lot]==0: updated.service.lots.erase(lot)
	updated.stock -= count
	if kind=="installed_use":
		var delay: int = gear.definition(item.model).functions[purpose].get("cooldown",0)
		if delay>0: updated.service.cooldown[purpose] = cut.at+delay
	gear.write(part,item,updated)
	part.record = {"purpose":purpose,"lots":lots}
	return part

func supply(key: String, team: Array, id: String, step: Dictionary, charge: bool, mass: float, cut: Dictionary):
	var count: int = step.get("cost",0) if charge else 0
	var available := _stock(id,team,step.tool,count,mass,cut,false)
	if available.status!="ok": return null
	return _draw(key,id,"clinical_use",available.row,step.tool,count,cut)

func vehicle_supply(mandate: Dictionary,key: String,cut: Dictionary) -> Dictionary:
	var items := {}
	for use in mandate.uses:
		if items.has(use.id): return {"status":"duplicate_item"}
		if use.has("mount"):
			var row: Dictionary = gear.row(use.id,cut)
			if row.is_empty() or row.placement.get("relation")!="mounted" or row.placement.get("host")!=use.mount: return {"status":"mount_changed"}
			var issued: Dictionary = gear.capability(use.id,use.purpose,cut,"H3")
			if issued.get("mode")!=use.mode or issued.epoch!=use.mode.epoch or use.cost!=use.mode.cost: return {"status":"operation_changed"}
			if row.stock-gear.energy_due(use.id,row,cut.at)<use.cost: return {"status":"insufficient_stock"}
			items[use.id] = row
			continue
		var available := _stock(use.id,mandate.team,use.purpose,use.cost,use.mass,cut,true)
		if available.status!="ok": return available
		items[use.id] = available.row
	if key!="":
		for use in mandate.uses:
			mandate.include.call(_draw(key,use.id,"installed_use" if use.has("mount") else "vehicle_use",items[use.id],use.purpose,use.cost,cut))
	return {"status":"ok"}

func _material(action: Dictionary, step: Dictionary, row: Dictionary, draft, group, cut: Dictionary) -> bool:
	var recipe: Dictionary = step.get("materials",{})
	var transfer: bool = step.op in ["charge","transfer","unload","split","combine"]
	var cost: int = step.get("count",0)
	var item_model: Dictionary = gear.definition(row.model)
	if transfer and recipe.size()!=1:
		return false
	var changed := {}
	for kind in recipe:
		var id: String = action.plan.get("materials",{}).get(kind,"")
		if id==action.plan.item or changed.has(id) or not _near(action.plan.team.front(),id,action.rule.reach,cut):
			return false
		var held: Dictionary = gear.row(id,cut)
		if held.get("model")!=kind or held.service.scrap:
			return false
		if held.placement.get("relation")=="carried" and held.placement.host not in action.plan.team:
			return false
		var other: Dictionary = gear.definition(kind)
		var amount: int = recipe[kind]
		if amount<=0 or (transfer and item_model.get("unit","piece")!=other.get("unit","piece")):
			return false
		var after := held.duplicate(true)
		if step.op in ["unload","split"]:
			if row.stock<amount or held.stock+amount>other.get("limit",0):
				return false
			Rules.add(after,Rules.draw(row,amount))
		else:
			if held.stock<amount:
				return false
			var lots := Rules.draw(after,amount)
			if transfer:
				if row.stock+amount>item_model.get("limit",0):
					return false
				Rules.add(row,lots)
		var part = gear.facts.begin(draft.key,id,"material",cut)
		gear.write(part,held,after)
		group.include(part)
		changed[id] = amount
		cost += amount
	if cost+action.spent>action.budget or row.stock<step.get("count",0):
		return false
	Rules.draw(row,step.get("count",0))
	draft.record.materials = changed
	draft.record.cost = cost
	return true

func perform(action: Dictionary, group, cut: Dictionary) -> Dictionary:
	var plan: Dictionary = action.plan
	var step: Dictionary = action.rule.steps[action.index]
	var actor: String = plan.team.front()
	var original: Dictionary = gear.row(plan.item,cut)
	var row := original.duplicate(true)
	var part = gear.facts.begin(group.key,plan.item,"service",cut)
	var state: Dictionary = row.service
	var model: Dictionary = gear.definition(row.model)
	if not _material(action,step,row,part,group,cut):
		return {"status":"interrupted"}
	var fn: String = step.get("function","")
	var subject: String = plan.get("recipient",actor)
	var emission := {}
	var signals: Dictionary = step.get("signals",{}).duplicate(true)
	match step.op:
		"inspect":
			for zone in step.get("zones",[]):
				if state.damage.get(zone,0)>0:
					signals.merge(model.parts[zone].get("signs",{}),true)
		"repair","patch":
			if step.op=="patch":
				state.patch[step.part] = cut.at+step.lifetime
			else:
				state.damage[step.part] = maxf(0,state.damage.get(step.part,0)-step.get("restore",state.damage.get(step.part,0)))
				state.patch.erase(step.part)
			if step.has("protection"):
				state.absorbed = maxf(0,state.absorbed-step.protection)
		"install":
			row.placement = {"point":step.get("offset",Vector3.ZERO),"relation":"mounted","host":plan.socket}
		"remove","recover","deliver","carry","wear":
			if subject not in plan.team:
				return {"status":"interrupted"}
			row.placement = {"point":step.get("offset",Vector3.ZERO),"relation":"carried","host":subject,"worn":step.op=="wear"}
			if step.op in ["deliver","recover"] or step.get("assign",false):
				row.owner = subject
		"drop","discard","strip":
			var where: Dictionary = gear.facts.position(actor,cut)
			row.placement = {"point":where.pose.point,"basis":where.pose.basis}
			state.scrap = step.op=="discard"
		"enable","disable":
			state.active[fn] = step.op=="enable"
			state.get_or_add("backup",{}).erase(fn)
			if step.op=="enable" and plan.has("backup"):
				var permit: Dictionary = plan.backup.duplicate(true)
				var vote: Dictionary = action.votes[actor]
				permit.merge({"actor":actor,"term":vote.term,"purpose":fn,"epoch":state.epoch,
					"until":mini(permit.until,vote.until)},true)
				state.backup[fn] = permit
		"fire","intercept","operate":
			var use := Rules.mode(row,model,fn,{})
			if use.is_empty() or use.cost+part.record.cost+action.spent>action.budget or use.duration>step.duration:
				return {"status":"interrupted"}
			Rules.draw(row,use.cost)
			part.record.cost += use.cost
			if use.cooldown>0:
				state.cooldown[use.function] = cut.at+use.cooldown
			if step.op!="operate":
				var direction: Vector3 = plan.get("direction",Vector3.ZERO)
				if not direction.is_normalized():
					return {"status":"interrupted"}
				var pose: Dictionary = gear.facts.position(plan.item,cut).pose
				var output: Dictionary = model.functions[use.function].output.duplicate(true)
				output.merge({"delegate":"H5","until":cut.at+output.life,"exit":pose.point+pose.basis*step.get("offset",Vector3.ZERO)},true)
				emission = {"id":group.key,"item":plan.item,"start":output.exit,"at":cut.at,
					"direction":direction,"mode":use.mode,"kind":output.kind,"unit":output.unit}
				part.record.issues = {"emission":output}
				part.record.emission = emission
	if step.has("isolate"):
		state.isolated = step.isolate.duplicate()
	if step.has("connect"):
		for socket in step.connect:
			var target: String = plan.get("tools",{}).get(step.connect[socket],"")
			if target=="":
				return {"status":"interrupted"}
			state.ports[socket] = target
	if step.has("disconnect"):
		for socket in step.disconnect:
			state.ports.erase(socket)
	if step.has("geometry"):
		row.geometry = step.geometry.duplicate(true)
	var next: int = action.index+1
	if next<action.rule.steps.size():
		state.repairs[plan.method] = next
	else:
		state.repairs.erase(plan.method)
	state.last_work = group.key
	part.record.step = action.index
	part.record.method = plan.method
	gear.write(part,original,row)
	if signals.has("body"):
		group.feedback(signals.body.data,cut.at)
		signals.erase("body")
	part.emit_here(signals,cut.at)
	group.include(part)
	group.require("E5")
	return {"status":"submitted","cost":part.record.cost,"emission":emission,"epoch":state.epoch}

func acknowledge(entry: Dictionary, receipt: Dictionary) -> void:
	if entry.is_empty():
		return
	var item := entry.duplicate(true)
	item.effect = receipt.effect
	_outputs[item.id] = item

func emissions(after: int, limit: int) -> Dictionary:
	var page := []
	if gear==null or after<0 or after>_outputs.size() or limit<=0:
		return {"status":"unavailable"}
	for i in range(after,mini(after+limit,_outputs.size())):
		page.append(_outputs.values()[i].duplicate(true))
	return {"status":"ok","next":after+page.size(),"items":page}

func capture() -> Dictionary:
	return _outputs.duplicate(true)

func restore(data: Dictionary) -> bool:
	for item in data.values():
		if gear==null or item.get("id","")=="" or not item.get("effect") is Array:
			return false
	_outputs = data.duplicate(true)
	return true
