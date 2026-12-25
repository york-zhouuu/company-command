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
		var minimum := 0
		var needs: Array = spec.get("resources",[]).duplicate()
		var unknown := ["availability"]
		for stage in spec.steps:
			minimum += stage.duration
			for field in ["material","tool"]:
				if stage.has(field) and stage[field] not in needs: needs.append(stage[field])
		result.append({"stages":preload("../resources/action_methods.gd").stages(spec),"method":key,"minimum":minimum,"unit":"us","resources":needs,"unknown":unknown,
			"version":model.version,"until":known.get("until"),"purpose":spec.get("purpose",key),"requirements":spec.get("requirements",[]).duplicate(),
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
	var result := {"method":plan.method,"index":index,"epoch":item.service.epoch,"version":item.service.version,
		"rule":rule.duplicate(true),"model":item.model}
	var stage: Dictionary = result.rule.steps[index]
	if plan.has("protection") and index==rule.steps.size()-1 and not gear.defense.permits(plan,item,stage): return {}
	if stage.op in ["fire","intercept","operate"]:
		var basis: Dictionary = gear.operating_basis(plan.item,cut)
		if basis.is_empty(): return {}
		var mode := Rules.mode(basis,gear.definition(item.model),stage.function,{})
		if mode.is_empty(): return {}
		stage.duration = maxi(stage.duration,mode.duration)
		stage.resources = stage.get("resources",[]).duplicate()
		for name in mode.resources:
			if name not in stage.resources: stage.resources.append(name)
	if stage.op in ["fire","intercept"] and item.placement.get("relation")=="mounted":
		var link: Dictionary = gear.facts.read(item.placement.host,["kind"],cut).get("facts",{})
		if link.is_empty(): return {}
		if link.kind=="component": result.emitter_mount = item.placement.host
	return result

static func _tools(step: Dictionary) -> Array:
	var names: Array = step.get("tools",[]).duplicate()
	if step.has("tool") and step.tool not in names: names.append(step.tool)
	return names

func resources(plan: Dictionary, rule: Dictionary, index: int) -> Array:
	var list := [["device",plan.item]]
	var step: Dictionary = rule.steps[index]
	for name in _tools(step):
		if ["device",plan.tools[name]] not in list: list.append(["device",plan.tools[name]])
	for name in step.get("materials",{}):
		if ["device",plan.materials[name]] not in list: list.append(["device",plan.materials[name]])
	for actor in plan.team:
		for name in rule.get("resources",[]):
			list.append([actor,name])
		if not rule.get("mobile",false):
			list.append([actor,"move"])
	for field in ["station","socket"]:
		if plan.has(field):
			list.append(["place",plan[field]])
	for tool in rule.get("supporting_station",{}).get("tools",[]):
		if ["device",tool.id] not in list: list.append(["device",tool.id])
		for resource in tool.mode.resources:
			list.append({"key":[rule.operator,resource],"source":tool.id,"use":tool.mode.function})
	for code in step.get("resources",[]):
		var required := [rule.get("operator",plan.team.front()),code]
		if required not in list: list.append(required)
	var exclusive := [["device",plan.item]]
	for name in step.get("materials",{}): exclusive.append(["device",plan.materials[name]])
	for tool in rule.get("supporting_station",{}).get("tools",[]): exclusive.append(["device",tool.id])
	return preload("../resources/action_methods.gd").demands(list,rule,step,exclusive)

func _near(actor: String, id: String, limit: float, cut: Dictionary) -> bool:
	var a: Dictionary = gear.facts.position(actor,cut)
	var b: Dictionary = gear.facts.position(id,cut)
	return a.status=="ok" and b.status=="ok" and _reach.call(actor,id,a.pose.point,b.pose.point,limit)

func eligible(action: Dictionary, cut: Dictionary) -> bool:
	var plan: Dictionary = action.plan
	var operator: String = action.rule.operator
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
	if rule.has("station") and not _near(operator,plan.get("station",""),rule.reach,cut):
		return false
	if item.placement.get("relation")=="carried" and item.placement.host not in plan.team:
		return false
	for actor in plan.team:
		var row: Dictionary = gear.facts.read(actor,["pose","body_limits","stress_limits"],cut).get("facts",{})
		if row.is_empty() or not _near(actor,plan.item,rule.reach,cut):
			return false
		if rule.has("poses") and row.get("pose") not in rule.poses:
			return false
		var required: Array = rule.get("resources",[])+[step.op,plan.method]
		if actor==operator:
			required.append_array(action.rule.steps[action.index].get("resources",[]))
		for field in ["body_limits","stress_limits"]:
			for limit in row.get(field,{}).values():
				for blocked in limit.get("blocks",[]):
					if blocked in required:
						return false
	for need in _tools(step):
		var id: String = plan.get("tools",{}).get(need,"")
		var tool: Dictionary = gear.row(id,cut)
		var function: String = step.get("function",need) if step.get("tool")==need or step.get("reservable",false) else need
		if not tool.get("functions",{}).get(function,false) or not _near(operator,id,rule.reach,cut):
			return false
		if tool.placement.get("relation")=="carried" and tool.placement.host not in plan.team:
			return false
	if step.op=="install":
		var socket: String = plan.get("socket","")
		if not _near(operator,socket,rule.reach,cut): return false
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

# Material already spent in a paid interval is independent of whether
# the final control succeeds. Possession changes only on successful pickup.
func apply_input(key: String, actor: String, id: String, item: Dictionary, stage: Dictionary, phase: String, count: int, cut: Dictionary) -> Dictionary:
	var original: Dictionary = gear.row(id,cut)
	if original.is_empty() or original.model!=item.name: return {}
	var held: bool = original.placement.get("relation")=="carried" and original.placement.host==actor
	if item.kind=="material":
		if gear.tool_use(actor,id,{"kind":"material","model":item.name,"quantity":item.quantity},cut).status!="ok": return {}
	elif phase=="start" and item.kind=="tool":
		var request := {"model":item.name,"function":stage.function,"reach":stage.reach,"cost":item.cost}
		if gear.tool_use(actor,id,request,cut).status!="ok": return {}
	elif not held: return {}
	if count<0 or count>original.stock-gear.energy_due(id,original,cut.at): return {}
	var next: Dictionary = original.duplicate(true)
	var part = gear.facts.begin(key,id,"interaction_use",cut)
	part.read(id,["placement","functions","stock","service"])
	if not held:
		next.placement = {"point":Vector3.ZERO,"relation":"carried","host":actor,"worn":false}
	var lots := Rules.draw(next,count)
	gear.write(part,original,next)
	part.require("E3")
	part.record = {"input":item.kind,"model":item.name,"epoch":original.service.epoch,"actor":actor,"lots":lots,"amount":count,"elapsed_use":phase!="start" and stage.get("pay")=="elapsed" and item.kind=="tool"}
	return {"part":part}

func available(team: Array,id: String,step: Dictionary,charge: bool,mass: float,cut: Dictionary) -> bool:
	return _stock(id,team,step.tool,step.get("cost",0) if charge else 0,mass,cut,false).status=="ok"

func physical(team: Array, uses: Array, cut: Dictionary) -> bool:
	return vehicle_supply({"team":team,"uses":uses},"",cut).status=="ok"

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

func _material(action: Dictionary, step: Dictionary, row: Dictionary, draft, include: Callable, cut: Dictionary) -> bool:
	var recipe: Dictionary = step.get("materials",{})
	var transfer: bool = step.op in ["charge","transfer","unload","split","combine"]
	var cost: int = step.get("count",0)
	var item_model: Dictionary = gear.definition(row.model)
	if transfer and recipe.size()!=1:
		return false
	var changed := {}
	for kind in recipe:
		var id: String = action.plan.get("materials",{}).get(kind,"")
		if id==action.plan.item or changed.has(id) or not _near(action.rule.operator,id,action.rule.reach,cut):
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
			var due: int = gear.energy_due(id,held,cut.at)
			if held.stock-due<amount: return false
			var available := held.duplicate(true)
			Rules.draw(available,due)
			var lots := Rules.draw(available,amount)
			_consume(after,lots)
			if transfer:
				if row.stock+amount>item_model.get("limit",0):
					return false
				Rules.add(row,lots)
		var part = gear.facts.begin(draft.key,id,"material",cut)
		gear.write(part,held,after)
		include.call(part)
		changed[id] = amount
		cost += amount
	if row.stock<step.get("count",0):
		return false
	Rules.draw(row,step.get("count",0))
	draft.record.materials = changed
	draft.record.cost = cost
	return true

func perform(action: Dictionary, key: String, include: Callable, cut: Dictionary) -> Dictionary:
	var plan: Dictionary = action.plan
	var step: Dictionary = action.rule.steps[action.index]
	var actor: String = action.rule.operator
	var original: Dictionary = gear.row(plan.item,cut)
	var row := original.duplicate(true)
	var part = gear.facts.begin(key,plan.item,"service",cut)
	var state: Dictionary = row.service
	var model: Dictionary = gear.definition(row.model)
	if step.op not in ["fire","intercept","operate"] and not _material(action,step,row,part,include,cut):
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
				var permit: Dictionary = action.backup_authority.duplicate(true)
				if permit.actor!=actor: return {"status":"unavailable"}
				permit.purpose = fn
				permit.epoch = state.epoch
				state.backup[fn] = permit
		"fire","intercept","operate":
			var charge := _operation(action,original,cut)
			if charge.is_empty(): return {"status":"interrupted"}
			_debit(part,row,charge)
			part.record.cost = charge.total
			part.record.materials = charge.materials
			for tool in charge.assisting:
				var supply = gear.facts.begin(key,tool.id,"installed_use" if not tool.mode.is_empty() else "material",cut)
				var updated: Dictionary = tool.row.duplicate(true)
				_debit(supply,updated,tool)
				gear.write(supply,tool.row,updated)
				include.call(supply)
			if step.op!="operate":
				var aim: Dictionary = action.aim
				if aim.is_empty() or aim.operator!=action.rule.operator or aim.at!=cut.at or aim.step!=action.index:
					return {"status":"missing_aim"}
				emission = output_record(action,row,aim,charge.mode,key)
				if emission.is_empty(): return {"status":"missing_output"}
				if step.has("supplements"):
					emission.supplements = step.supplements
					var recent := {}
					for previous in _outputs.values():
						if previous.item!=plan.item or previous.get("method")!=plan.method or previous.get("ordinal")!=step.supplements: continue
						if recent.is_empty() or recent.effect[0]<previous.effect[0]: recent = previous
					if recent.get("action")==emission.action:
						emission.prior = {"source":recent.effect.duplicate(),"slot":recent.slot}
				part.record.projectile_output = emission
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
	if next<action.step_count:
		state.repairs[plan.method] = next
	else:
		state.repairs.erase(plan.method)
	state.last_work = key
	part.record.step = action.index
	part.record.method = plan.method
	gear.write(part,original,row)
	if signals.has("body"):
		var contact: Dictionary = signals.body.data
		action.contact = contact
		signals.erase("body")
	part.emit_here(signals,cut.at)
	include.call(part)
	var result := {"status":"submitted","cost":part.record.cost,"emission":emission,"epoch":state.epoch}
	if action.has("contact"): result.contact = action.contact
	return result

func output_record(action: Dictionary,row: Dictionary,aim: Dictionary,mode: Dictionary,key: String) -> Dictionary:
	var plan: Dictionary = action.plan
	var step: Dictionary = action.rule.steps[action.index]
	var fn: String = step.function
	var output: Dictionary = gear.definition(row.model).functions[fn].output
	if gear.propagation.outputs.get(JSON.stringify([row.model,fn]))!=output.profile: return {}
	var offset = step.get("offset",Vector3.ZERO)
	if not offset is Vector3: return {}
	var definition: Dictionary = gear.propagation.profiles[output.profile]
	return {"id":key,"item":plan.item,"ordinal":action.index,
		"supported":plan.has("protection") and action.index+1==action.step_count,
		"credits":definition.sensor.budget if definition.get("support",{}).get("source")=="onboard" else 0,"operation":aim.operation,
		"model":row.model,"version":row.service.version,"epoch":row.service.epoch,"function":fn,"mode":mode.mode,
		"host":row.placement.get("host",""),"offset":offset,"direction":aim.direction,"frame":aim.frame,
		"rule_version":gear.propagation.revision,"profile":output.profile,
		"quantum":gear.propagation.profiles[output.profile].quantum,
		"action":[action.id,action.revision],"method":plan.method,
		"amount":output.amount,"unit":output.unit,"kind":output.kind,"life":output.life}

func acknowledge(entry: Dictionary, receipt: Dictionary) -> void:
	if entry.is_empty():
		return
	for slot in receipt.get("releases",{}):
		var issued: Dictionary = receipt.releases[slot]
		if issued.operation!=entry.operation or issued.subject!=entry.item: continue
		_outputs[entry.id] = {"id":entry.id,"item":issued.subject,"effect":receipt.effect.duplicate(),
			"action":issued.action.duplicate(),"method":issued.method,"ordinal":issued.ordinal,
			"slot":slot,"start":issued.exit,"direction":issued.direction,"at":issued.at,
			"mode":issued.mode,"kind":issued.kind,"unit":issued.unit}

func capture() -> Dictionary:
	return _outputs.duplicate(true)

func restore(data: Dictionary) -> bool:
	for item in data.values():
		if gear==null or item.get("id","")=="" or not item.get("effect") is Array:
			return false
	_outputs = data.duplicate(true)
	return true

func step_basis(action: Dictionary, cut: Dictionary) -> Dictionary:
	var step: Dictionary = action.rule.steps[action.index]
	var row: Dictionary = gear.row(action.plan.item,cut)
	if row.is_empty(): return {}
	if step.op in ["fire","intercept","operate"]:
		var use := _operation(action,row,cut)
		if use.is_empty(): return {}
		var measure := {"charge":use.total,"count":step.get("count",0)}
		for item in [use]+use.assisting:
			measure["mode/"+item.id] = item.mode.get("cost",0)
		for name in step.get("materials",{}): measure["material/"+name] = step.materials[name]
		return measure
	var amount: int = step.get("count",0)
	var measures := {"count":amount}
	if row.stock<amount: return {}
	for name in step.get("materials",{}):
		var id: String = action.plan.get("materials",{}).get(name,"")
		var material: Dictionary = gear.row(id,cut)
		var quantity: int = step.materials[name]
		if material.get("model")!=name or material.service.scrap or id==action.plan.item: return {}
		if material.placement.get("relation")=="carried" and material.placement.host not in action.plan.team: return {}
		if step.op in ["charge","transfer","combine"] and row.stock+quantity>gear.definition(row.model).get("limit",0): return {}
		if not _near(action.rule.operator,id,action.rule.reach,cut): return {}
		if step.op in ["unload","split"]:
			if row.stock<quantity+step.get("count",0) or material.stock+quantity>gear.definition(name).get("limit",0): return {}
		elif material.stock-gear.energy_due(id,material,cut.at)<quantity: return {}
		measures["material/"+name] = quantity
		amount += quantity
	measures.charge = amount
	return measures

# Quote and publication resolve exactly the same physical uses. A station
# may mention the operator's own device again. A material use is additive.
func _operation(action: Dictionary, original: Dictionary, cut: Dictionary) -> Dictionary:
	var step: Dictionary = action.rule.steps[action.index]
	var primary: String = action.plan.item
	var station: Dictionary = action.rule.get("supporting_station",{})
	var uses := {primary:{"purpose":step.function,"quantity":step.get("count",0),"row":original}}
	if not station.is_empty():
		if station.mount!=original.placement.get("host"): return {}
		uses[primary].mode = station.mode
		for tool in station.tools:
			var installed: Dictionary = gear.row(tool.id,cut)
			if installed.is_empty() or installed.placement.get("host")!=tool.mount: return {}
			if uses.has(tool.id):
				if uses[tool.id].mode!=tool.mode: return {}
				continue
			uses[tool.id] = {"purpose":tool.purpose,"mode":tool.mode,"quantity":0,"row":installed}
	var materials := {}
	for kind in step.get("materials",{}):
		var id: String = action.plan.get("materials",{}).get(kind,"")
		var material: Dictionary = gear.row(id,cut)
		if material.get("model")!=kind or material.service.scrap or step.materials[kind]<=0: return {}
		if material.placement.get("relation")=="carried" and material.placement.host not in action.plan.team: return {}
		if not _near(action.rule.operator,id,action.rule.reach,cut): return {}
		var use: Dictionary = uses.get_or_add(id,{"quantity":0,"row":material})
		use.quantity += step.materials[kind]
		materials[id] = step.materials[kind]
	var total := 0
	for id in uses:
		var use: Dictionary = uses[id]
		var available: Dictionary = gear.operating_basis(id,cut)
		if available.is_empty(): return {}
		var mode := {}
		if use.has("purpose"):
			mode = Rules.mode(available,gear.definition(use.row.model),use.purpose,{})
			if mode.is_empty() or mode.duration>step.duration or use.get("mode",mode)!=mode: return {}
		if available.stock<use.quantity or available.stock-use.quantity<mode.get("cost",0): return {}
		var amount: int = use.quantity+mode.get("cost",0)
		var lots := Rules.draw(available,amount)
		var taken := 0
		for quantity in lots.values(): taken += quantity
		if taken!=amount: return {}
		use.merge({"id":id,"mode":mode,"lots":lots,"at":cut.at},true)
		total += amount
	var request: Dictionary = uses[primary]
	uses.erase(primary)
	request.assisting = uses.values()
	request.total = total
	request.materials = materials
	return request

static func _consume(row: Dictionary, lots: Dictionary) -> void:
	for lot in lots:
		row.service.lots[lot] -= lots[lot]
		row.stock -= lots[lot]
		if row.service.lots[lot]==0: row.service.lots.erase(lot)

static func _debit(part, row: Dictionary, charge: Dictionary) -> void:
	part.read(charge.id,["placement","service","stock","functions"])
	_consume(row,charge.lots)
	if charge.mode.get("cooldown",0)>0: row.service.cooldown[charge.mode.function] = charge.at+charge.mode.cooldown
	part.record.lots = charge.lots
	if not charge.mode.is_empty(): part.record.purpose = charge.mode.function
