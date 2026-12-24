extends RefCounted
## P2. A positive dependency must be grounded in a working, powered part.
## No bootstrap by cycles. The projection is rebuilt only on a relevant cut.
static func link(rows: Dictionary, ready: Dictionary, item: String, need: String, interfaces: Dictionary) -> bool:
	var pair := need.split("/",true,1)
	if pair.size()==1:
		return ready[item].get(need,false)
	var target: String = rows[item].service.ports.get(pair[0],"")
	if not rows.has(target):
		return false
	var here: Dictionary = rows[item].placement
	var there: Dictionary = rows[target].placement
	var joined: bool = there.get("host")==item or here.get("host")==target or (here.has("host") and here.host==there.get("host"))
	if interfaces.has(item) and interfaces.has(target):
		var a: Dictionary = interfaces[item]
		var b: Dictionary = interfaces[target]
		joined = a.get("vehicle")!=null and a.vehicle==b.get("vehicle") and b.get("part") in a.get("links",[]) and a.get("part") in b.get("links",[])
	return joined and ready[target].get(pair[1],false)

static func sound(row: Dictionary, rule: Dictionary, name: String, at: int, required := -1) -> bool:
	var spec: Dictionary = rule.functions[name]
	var state: Dictionary = row.service
	if state.scrap or state.cooldown.get(name,0)>at or state.get("isolated",[]).has(name):
		return false
	if row.stock<maxi(spec.get("minimum_stock",0),spec.get("cost",0) if required<0 else required):
		return false
	if spec.get("drain",0)>0 and row.stock==0:
		return false
	if spec.has("relation") and row.placement.get("relation")!=spec.relation:
		return false
	if spec.get("worn",false) and not row.placement.get("worn",false):
		return false
	if rule.get("protection",{}).get("function")==name and state.absorbed>=rule.protection.capacity:
		return false
	for part in spec.get("parts",[]):
		if state.damage.get(part,0)>=rule.parts[part].strength and state.patch.get(part,0)<=at:
			return false
	return true

static func resolve(rows: Dictionary, models: Dictionary, at: int, interfaces := {}, payment := {}) -> Dictionary:
	var ready := {}
	var pending := []
	for id in rows:
		var row: Dictionary = rows[id]
		var rule: Dictionary = models[row.model]
		ready[id] = {}
		for name in rule.functions:
			ready[id][name] = false
			var fixed: Dictionary = interfaces.get(id,{})
			if interfaces.has(id) and (not fixed.get("mounted",false) or name in fixed.get("blocked",[])): continue
			if sound(row,rule,name,at,payment.get(id,{}).get(name,-1)):
				pending.append([id,name])
	while not pending.is_empty():
		var deferred := []
		for pair in pending:
			var id: String = pair[0]
			var spec: Dictionary = models[rows[id].model].functions[pair[1]]
			var fulfilled := true
			for need in spec.get("all",[]):
				fulfilled = fulfilled and link(rows,ready,id,need,interfaces)
			var alternative: bool = spec.get("any",[]).is_empty()
			for need in spec.get("any",[]):
				alternative = alternative or link(rows,ready,id,need,interfaces)
			if alternative and fulfilled:
				ready[id][pair[1]] = true
			else:
				deferred.append(pair)
		if deferred.size()==pending.size():
			break
		pending = deferred
	return ready

static func active(row: Dictionary, name: String, spec: Dictionary) -> bool:
	return row.functions.get(name,false) and row.service.active.get(name,spec.get("passive",false))

static func operating(row: Dictionary, models: Dictionary) -> Dictionary:
	var gains := {}
	if not row.get("present",false) or not models.has(row.get("model")) or row.placement.get("relation")!="carried":
		return gains
	var functions: Dictionary = models[row.model].functions
	for name in functions:
		var spec: Dictionary = functions[name]
		if active(row,name,spec):
			for sense in spec.get("sensory",{}):
				gains[sense] = maxf(gains.get(sense,1.0),spec.sensory[sense])
	return gains

static func draw(row: Dictionary, quantity: int) -> Dictionary:
	if quantity<0 or row.stock<quantity:
		return {}
	var lots: Dictionary = row.service.lots
	var keys := lots.keys()
	keys.sort()
	var moved := {}
	for key in keys:
		if quantity==0:
			break
		var take := mini(quantity,lots[key])
		moved[key] = take
		quantity -= take
		row.stock -= take
		lots[key] -= take
		if lots[key]==0:
			lots.erase(key)
	return moved

static func add(row: Dictionary, lots: Dictionary) -> void:
	for source in lots:
		row.stock += lots[source]
		row.service.lots[source] = row.service.lots.get(source,0)+lots[source]

static func mode(row: Dictionary, rule: Dictionary, name: String, approval: Dictionary) -> Dictionary:
	if not rule.functions.has(name):
		return {}
	for choice in [name]+rule.functions[name].get("fallback",[]):
		if not row.functions.get(choice,false):
			continue
		var spec: Dictionary = rule.functions[choice]
		if choice!=name:
			if choice not in approval.get("modes",[]) or not spec.get("automatic",false):
				continue
			if spec.get("purpose",name)!=approval.get("purpose") or spec.get("risk",0)>approval.get("risk",-1) or spec.get("cost",0)>approval.get("remaining",-1) or spec.get("duration",0)>approval.get("time",-1):
				continue
			if spec.get("audience","same")!="same":
				continue
		return {"function":choice,"duration":spec.get("duration",0),"cost":spec.get("cost",0),
			"resources":spec.get("resources",[]).duplicate(),"quality":spec.get("quality",1.0),
			"precision":spec.get("precision",0),"mode":spec.get("mode",choice),"epoch":row.service.epoch,
			"storage":spec.get("storage",rule.get("bytes",0)),"cooldown":spec.get("cooldown",0)}
	return {}
