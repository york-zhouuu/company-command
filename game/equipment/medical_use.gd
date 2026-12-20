extends RefCounted
## E5. Worn layers are evaluated at the contact cut. Consumption and
## failure are proposed once per item, alongside their beneficiary.
var _reader
var _models: Dictionary

func _init(port, catalog: Dictionary) -> void:
	_reader = port
	_models = catalog

func layers(actor: String, point: Dictionary, portions: Dictionary, previous: Array, ledger: Dictionary) -> Dictionary:
	var host: Dictionary = _reader.read(actor,["members"],point)
	if host.status!="present":
		return {"error":"wearer_basis"}
	var worn := []
	for id in host.facts.get("members",[]):
		var snapshot: Dictionary = _reader.read(id,["model","placement","functions","service"],point)
		if snapshot.status!="present":
			return {"error":"equipment_basis"}
		var row: Dictionary = snapshot.facts
		if row.placement.get("relation")!="carried" or not row.placement.get("worn",false):
			continue
		var layer: Dictionary = _models.get(row.get("model"),{}).get("protection",{})
		if not layer.is_empty() and id not in previous and row.functions.get(layer.function,false):
			worn.append({"id":id,"layer":layer,"row":row})
	worn.sort_custom(func(a,b): return a.layer.order<b.layer.order or (a.layer.order==b.layer.order and a.id<b.id))
	var used := 0.0
	var processed := previous.duplicate()
	for item in worn:
		var layer: Dictionary = item.layer
		var key: String = item.id
		var prior: float = ledger.get(key,{}).get("spent",item.row.get("service",{}).get("absorbed",0.0))
		var eligible := 0.0
		for zone in portions:
			if zone in layer.zones:
				eligible += portions[zone]
		if eligible<=0:
			continue
		var amount := minf(maxf(0,layer.capacity-prior),eligible*layer.fraction)
		for zone in portions:
			if zone in layer.zones:
				portions[zone] *= 1.0-amount/eligible
		processed.append(key)
		used += amount
		if amount>0:
			ledger[key] = {"spent":prior+amount,"layer":layer}
	return {"used":used,"processed":processed}

func contribute(group, ledger: Dictionary, at: Dictionary) -> void:
	for item in ledger:
		var part = _reader.begin(group.key,item,"protection",at)
		var row: Dictionary = part.read(item,["service","functions"])
		var current: Dictionary = row.get("service",{})
		var usage: Dictionary = ledger[item]
		current.absorbed = usage.spent
		part.set_fact(item,"service",current)
		if usage.spent>=usage.layer.capacity:
			part.set_entry(item,"functions",usage.layer.function,false)
		group.include(part)

func supply(action: String, team: Array, item: String, step: Dictionary, charge: bool, capacity: float, point: Dictionary):
	var part = _reader.begin(action,item,"rescue_supply",point)
	var row: Dictionary = part.read(item,["model","functions","stock","placement"])
	var tool: String = step.tool
	var info: Dictionary = _models.get(row.get("model"),{}).get("functions",{}).get(tool,{})
	var count: int = step.get("cost",0) if charge else 0
	if row.get("placement",{}).get("host") not in team or not row.get("functions",{}).get(tool,false) or row.get("stock",0)<count or info.get("capacity",0)<capacity:
		return null
	if count>0:
		part.set_fact(item,"stock",row.stock-count)
	part.record = {"function":tool,"consumed":count}
	return part
