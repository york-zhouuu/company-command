extends RefCounted
## E5 authoritative business rules. All changes, including derived operating
## conditions, go through E2. No owner is given this object as its input.
const Rules = preload("capabilities.gd")
const Catalogue = preload("../resources/equipment_catalog.gd")
const Exposure = preload("exposure.gd")
const Workshop = preload("workshop.gd")
const Device = preload("endpoint.gd")
const Sensors = preload("instruments.gd")
const Continuity = preload("continuity.gd")
const FIELDS = ["kind","model","placement","stock","owner","functions","service","inscriptions","mass","mobility","geometry","socket"]
var facts
var _models := {}
var _ids := []
var _last := {}
var _wear := {}
var _power := {}
var _next := -1
var _work = Workshop.new()
var _sensors = Sensors.new()
var _exposure = Exposure.new()
var _continuity = Continuity.new()
var _staged := {}
var _layer_demands: Callable
var _ready := false

static func declaration() -> Dictionary:
	return {"version":3,"fields":{
		"model":{"type":TYPE_STRING,"writers":[]},
		"owner":{"type":TYPE_STRING},"inscriptions":{"type":TYPE_DICTIONARY,"indexed":true},
		"functions":{"type":TYPE_DICTIONARY},"stock":{"type":TYPE_INT,"minimum":0,"consistent":balanced},
		"service":{"type":TYPE_DICTIONARY,"consistent":balanced}},
		"relations":{"mounted":{"writer":"E5","capacity":slots,"fits":mount},
		"carried":{"writer":"E5","fits":carry}}}

static func balanced(row: Dictionary) -> bool:
	if row.get("kind")!="device" or not row.has("service"):
		return false
	var total := 0
	for amount in row.service.lots.values():
		if not amount is int or amount<0:
			return false
		total += amount
	return total==row.stock

static func slots(_host: Dictionary) -> int:
	return 1

static func mount(device: Dictionary, host: Dictionary) -> bool:
	return device.has("model") and device.model in host.get("socket",[])

static func carry(device: Dictionary, host: Dictionary) -> bool:
	return device.has("model") and host.has("identity")

# Called after H1 resolves its physical anchors, before E2 accepts any entity.
func deploy(content: Dictionary, address: Dictionary, storage, saved: Dictionary, coverage: Callable) -> String:
	_models = content.get("equipment",{}).duplicate(true)
	var issue := Catalogue.freeze(_models)
	if issue!="":
		return issue
	var rows: Dictionary = content.entities.get("E5",{})
	issue = _continuity.open(address,storage,rows,content,saved)
	if issue!="":
		return issue
	issue = Catalogue.deploy(_models,rows,coverage)
	if issue!="":
		return issue
	if not rows.is_empty():
		content.entities.E5 = rows
	_ids = rows.keys()
	var anchors: Dictionary = content.entities.get("H3",{})
	var links := {}
	for id in rows:
		var binding: Dictionary = rows[id].placement
		if binding.get("relation")!="mounted" or not anchors.has(binding.host): continue
		var socket: Dictionary = anchors[binding.host].hull.get("interface",{})
		if not socket.get("mounted",false): return "unavailable_mount/"+id
		links[id] = socket
	var enabled := Rules.resolve(rows,_models,0,links)
	for id in rows:
		rows[id].functions = enabled[id]
	return ""

func install(reader, agenda, reach: Callable, sample: Callable) -> String:
	facts = reader
	_work.install(self,reach)
	_exposure.install(self)
	_sensors.install(self,sample)
	var current := snapshot(facts.cursor())
	if current.size()!=_ids.size():
		return "E5/missing_deployment"
	var point: Dictionary = facts.cursor()
	for id in current:
		if not balanced(current[id]):
			return "E5/inconsistent_item"
		_last[id] = point.at
		_sensors.start(id,current[id],point.at)
	_plan(current,point.at)
	agenda.before_observation(self)
	_ready = true
	return ""

func endpoint(directory):
	return Device.new(self,directory)

func bind_layers(demands: Callable) -> void:
	_layer_demands = demands

func layer_receipt(subject: String, allocation: String, share: String, owner: String) -> Dictionary:
	return _exposure.receipt(subject,allocation,share,owner) if _ready else {"status":"obsolete"}

func vehicle_supply(mandate: Dictionary,key: String,cut: Dictionary) -> Dictionary:
	if not _ready or facts.cursor()!=cut: return {"status":"obsolete"}
	return _work.vehicle_supply(mandate,key,cut)

func media_protection(actor: String,medium: String,loads: Dictionary,cut: Dictionary) -> Dictionary:
	if facts==null or facts.cursor()!=cut: return {"error":"obsolete_protection"}
	var host: Dictionary = facts.read(actor,["members"],cut)
	if host.status!="present": return {"error":"missing_wearer"}
	var adjusted := loads.duplicate()
	for id in host.facts.get("members",[]):
		var item := row(id,cut)
		if item.is_empty() or not item.placement.get("worn",false) or item.placement.get("host")!=actor: continue
		var layer: Dictionary = _models[item.model].get("protection",{})
		if layer.is_empty() or not item.functions.get(layer.function,false): continue
		var fraction: float = layer.get("media",{}).get(medium,0.0)
		for zone in adjusted:
			if zone in layer.zones: adjusted[zone] *= 1.0-fraction
	return {"loads":adjusted}

func medical() -> Dictionary:
	return {"protect":_exposure.protect,"apply":_exposure.apply_layers,"supply":_work.supply,"available":_work.available}

func fieldwork() -> Dictionary:
	return {"step_basis":_work.step_basis,"physical":_work.physical,"method":_work.method,"step":_work.perform,"can":_work.eligible,"reserve":_work.resources,"confirm":_work.acknowledge}

func consumer(role: String) -> Dictionary:
	if role=="C4":
		return {"methods":_work.options}
	if role in ["H3","H5"]:
		var port := {"capacity":capability.bind(role)}
		if role=="H5":
			port.emissions = _work.emissions
		return port
	return {}

func operating_basis(id: String, cut: Dictionary, without_cooldown := "") -> Dictionary:
	var rows := snapshot(cut)
	if not rows.has(id): return {}
	for item in rows:
		if energy_due(item,rows[item],cut.at)>rows[item].stock and item==id: return {}
		_elapsed(item,rows[item],cut.at)
	if without_cooldown!="": rows[id].service.cooldown.erase(without_cooldown)
	rows[id].functions = Rules.resolve(rows,_models,cut.at,_connections(rows,cut))[id]
	return rows[id]


func definition(model: String) -> Dictionary:
	return _models[model]

func row(id: String, cut: Dictionary) -> Dictionary:
	if id not in _ids or facts==null:
		return {}
	return facts.read(id,FIELDS,cut).get("facts",{})

func snapshot(cut: Dictionary) -> Dictionary:
	var all := {}
	for id in _ids:
		var found := row(id,cut)
		if not found.is_empty():
			all[id] = found
	return all

func capability(id: String, function: String, cut: Dictionary, role: String) -> Dictionary:
	var result := {"version":2,"item":id,"status":"forbidden"}
	if role not in ["H3","H5"]: return result
	if not _ready or facts==null:
		result.status = "not_ready"
		return result
	if cut!=facts.cursor():
		result.status = "obsolete"
		return result
	result.merge({"at":cut.at,"seq":cut.seq,"until":-1})
	var current := row(id,cut)
	if current.is_empty() or not _models.has(current.get("model")):
		result.status = "missing_basis"
		return result
	var model: Dictionary = _models[current.model]
	result.merge({"epoch":current.service.epoch,"revision":current.service.revision})
	if not model.functions.has(function):
		result.status = "unsupported"
		return result
	var spec: Dictionary = model.functions[function]
	if role not in spec.get("consumers",["H3","H5"]): return result
	result.until = _use_edge(id,function,cut,{})
	var mode := Rules.mode(current,model,function,{})
	if mode.is_empty():
		result.status = "unavailable"
		return result
	result.status = "limited" if mode.quality<1.0 or spec.get("parts",[]).any(func(k):return current.service.patch.get(k,0)>cut.at) else "ok"
	result.mode = mode
	return result

func _use_edge(id: String,name: String,cut: Dictionary,seen: Dictionary) -> int:
	var key := JSON.stringify([id,name])
	if seen.has(key): return -1
	seen[key] = true
	var item := row(id,cut)
	if item.is_empty(): return -1
	var model: Dictionary = _models[item.model]
	if not model.functions.has(name): return -1
	var spec: Dictionary = model.functions[name]
	var edges := [item.service.cooldown.get(name,-1)]
	for zone in spec.get("parts",[]):
		edges.append(item.service.patch.get(zone,-1))
		if _wear.get(id,{}).has(zone): edges.append(_failure(_wear[id][zone],model.parts[zone].strength))
	if _power.has(id) and (spec.get("drain",0)>0 or spec.get("minimum_stock",0)>0 or spec.get("cost",0)>0):
		edges.append(_last[id]+maxi(1,ceili((1000000.0-item.service.get("residue",0))/_power[id])))
	for need in spec.get("all",[])+spec.get("any",[]):
		var link: PackedStringArray = need.split("/",true,1)
		var peer: String = id if link.size()==1 else item.service.ports.get(link[0],"")
		if peer!="": edges.append(_use_edge(peer,link[link.size()-1],cut,seen))
	var earliest := -1
	for at in edges:
		if at>cut.at and (earliest<0 or at<earliest): earliest = at
	return earliest

func _connections(rows: Dictionary,cut: Dictionary) -> Dictionary:
	var interfaces := {}
	for id in rows:
		var link: Dictionary = rows[id].placement
		if link.get("relation")!="mounted": continue
		var host: Dictionary = facts.read(link.host,["kind","hull"],cut).get("facts",{})
		if host.get("kind") not in ["vehicle","component"]: continue
		var fixed: Dictionary = host.get("hull",{})
		interfaces[id] = fixed.get("interface",{}).duplicate(true)
	return interfaces

func capacity(id: String, function: String, cut: Dictionary, scope := {}) -> Dictionary:
	if not _ready or not facts.accepting_input() and cut.is_empty():
		return {}
	var current := row(id,cut)
	if current.is_empty():
		return {}
	var value := Rules.mode(current,_models[current.model],function,scope)
	if not value.is_empty():
		value.merge({"item":id,"revision":current.service.revision,"at":cut.at,"seq":cut.seq,"until":_next})
	return value

func attach_samples(bind: Callable) -> void:
	var source: Dictionary = bind.call(_sensors.take,_sensors.recognizes)
	_sensors.connect_source(source.offer,source.binding)

func deliver_samples(_cut: Dictionary, _round: int) -> String:
	return _sensors.publish()

func _edge(at: int) -> void:
	if _next<0 or at<_next:
		_next = at

func _failure(origin: Dictionary, strength: float) -> int:
	var at: int = origin.at + maxi(1,ceili((strength-origin.base)*1000000.0/origin.rate))
	# Use the same rounding as the published damage at the last microsecond.
	return at-1 if at-1>origin.at and _damage(origin,at-1)>=strength else at

func _damage(origin: Dictionary, at: int) -> float:
	return origin.base+(at-origin.at)*origin.rate/1000000.0

func _plan(rows: Dictionary, at: int) -> void:
	_next = -1
	var previous := _wear
	_wear = {}
	_power.clear()
	for id in rows:
		var item: Dictionary = rows[id]
		var rule: Dictionary = _models[item.model]
		var state: Dictionary = item.service
		for entry in item.inscriptions.values():
			if entry is Dictionary:
				_edge(entry.until)
		if state.scrap:
			continue
		for table in [state.cooldown,state.patch]:
			for limit in table.values():
				if limit>at:
					_edge(limit)
		var power := 0
		var use := false
		for name in rule.functions:
			var fn: Dictionary = rule.functions[name]
			if Rules.active(item,name,fn):
				power += fn.get("drain",0)
				use = true
		var prior: Dictionary = previous.get(id,{})
		var forces := {}
		for pressure in state.pressure.values():
			for part in pressure.weights:
				var medium: String = pressure.get("medium","pressure")
				var factor: float = rule.parts[part].get("pressure",0) if medium=="pressure" else rule.parts[part].get("exposure",{}).get(medium,0.0)
				forces[part] = forces.get(part,0.0)+pressure.load*pressure.weights[part]*factor
		for key in rule.get("parts",{}):
			var material_rule: Dictionary = rule.parts[key]
			var rate: float = forces.get(key,0.0)+(material_rule.get("wear",0) if use else 0)
			var damage: float = state.damage.get(key,0.0)
			if rate<=0 or damage>=material_rule.strength:
				continue
			var origin: Dictionary = prior.get(key,{})
			if origin.get("rate")!=rate or _damage(origin,_last[id])!=damage:
				origin = {"rate":rate,"base":damage,"at":_last[id]}
			_wear.get_or_add(id,{})[key] = origin
			_edge(_failure(origin,material_rule.strength))
		if power>0:
			_power[id] = power
			_edge(_last[id]+maxi(1,ceili((1000000.0-state.get("residue",0))/power)))
	var sample := _sensors.next_at()
	if sample>=0:
		_edge(sample)

func next_at() -> int:
	return _next

func energy_due(id: String,item: Dictionary,at: int) -> int:
	if not _power.has(id) or at<=_last[id]: return 0
	@warning_ignore("integer_division")
	return (item.service.get("residue",0)+(at-_last[id])*_power[id])/1000000

func _elapsed(id: String, item: Dictionary, at: int) -> void:
	var elapsed: int = at-_last[id]
	if elapsed<=0:
		return
	var state: Dictionary = item.service
	if _power.has(id):
		var spent := energy_due(id,item,at)
		var energy: int = state.get("residue",0)+elapsed*_power[id]
		state.residue = energy%1000000
		if spent>0:
			Rules.draw(item,mini(spent,item.stock))
	for zone in _wear.get(id,{}):
		var origin: Dictionary = _wear[id][zone]
		var strength: float = _models[item.model].parts[zone].strength
		var damage := _damage(origin,at)
		if at>=_failure(origin,strength):
			damage = maxf(damage,strength)
		# An action at this cut can already have repaired or struck the part.
		var change: float = state.damage.get(zone,0.0)-_damage(origin,_last[id])
		state.damage[zone] = damage+change

# A changed row is proposed once. Mutations made by work, media or
# protection are already committed when this dependent cut is calculated.
func write(part, before: Dictionary, after: Dictionary) -> void:
	var id: String = part.subject
	for field in ["placement","stock","functions","owner","geometry"]:
		if after.has(field) and after[field]!=before.get(field):
			part.set_fact(id,field,after[field])
	if (after.placement!=before.placement or after.geometry!=before.geometry) and (before.geometry.get("physical",false) or after.geometry.get("physical",false)):
		part.spatial = {"item":id,"from":before.placement,"target":after.placement}
	if after.placement!=before.placement:
		after.service.epoch += 1
		after.service.erase("backup")
	if after.service!=before.service or not part.edits.is_empty():
		after.service.revision += 1
		part.set_fact(id,"service",after.service)

func collect_due(cut: Dictionary) -> Dictionary:
	_staged.clear()
	var current := snapshot(cut)
	var prior := current.duplicate(true)
	var notices := {}
	for letter in facts.inbox():
		notices.get_or_add(letter.subject,[]).append(letter)
		if not current.has(letter.subject):
			return {"error":"equipment_recipient"}
	for id in current:
		_elapsed(id,current[id],cut.at)
		var entries: Dictionary = current[id].inscriptions
		for key in entries.keys():
			if entries[key] is Dictionary and entries[key].until<=cut.at:
				entries.erase(key)
	var sampled: Dictionary = _sensors.measure(current,cut)
	if sampled.has("error"):
		return sampled
	var effects := {}
	var limits: Dictionary = _exposure.divide(notices,cut,_layer_demands)
	if limits.has("error"):
		return limits
	for id in notices:
		var info: Dictionary = _exposure.receive(id,current[id],notices[id],cut,limits.direct)
		if info.has("error"):
			return info
		effects[id] = info
	var ready := Rules.resolve(current,_models,cut.at,_connections(current,cut))
	var groups := []
	for id in current:
		var after: Dictionary = current[id]
		after.functions = ready[id]
		if prior[id]==after and not notices.has(id) and not sampled.has(id):
			_last[id] = cut.at
			continue
		var part = facts.begin("E5/"+str(cut.seq+1),id,"condition",cut)
		var changes: Dictionary = effects.get(id,{})
		part.record = changes.get("record",{}).duplicate(true)
		for letter in notices.get(id,[]):
			part.acknowledge(letter.id)
			part.cause(letter.seq)
		if sampled.has(id):
			part.record.measurements = sampled[id]
		var signals := {}
		if prior[id].functions!=after.functions:
			signals.merge(_models[after.model].get("signals",{}))
		for zone in after.service.damage:
			if after.service.damage[zone]>prior[id].service.damage.get(zone,0):
				var affected: Dictionary = _models[after.model].parts[zone]
				if prior[id].service.damage.get(zone,0)<affected.strength and after.service.damage[zone]>=affected.strength:
					signals.merge(affected.get("signals",{}),true)
		if not signals.is_empty():
			part.emit_here(signals,cut.at)
		for key in prior[id].inscriptions:
			if not after.inscriptions.has(key):
				part.set_entry(id,"inscriptions",key,null)
		write(part,prior[id],after)
		_staged[part] = {"id":id,"effects":changes,"samples":sampled.get(id,[])}
		groups.append(part)
	if groups.is_empty():
		_plan(current,cut.at)
	return {"groups":groups,"again":not groups.is_empty()}

func applied(receipts: Dictionary) -> String:
	var problem := ""
	for part in receipts:
		var result: Dictionary = receipts[part]
		if result.status not in ["applied","already_applied"]:
			problem = "equipment/"+result.status
			continue
		var change: Dictionary = _staged[part]
		_last[change.id] = result.at
		_exposure.confirm(change.effects,result)
		_sensors.confirm(change.id,change.samples,result)
		_staged.erase(part)
	# Deferred devices still owe the old interval at its original rates.
	if _staged.is_empty():
		_plan(snapshot(facts.cursor()),facts.cursor().at)
	return problem

func seal(battle: String, branch: String, proof: Dictionary) -> Dictionary:
	return _continuity.seal(self,battle,branch,proof)

func capture() -> Dictionary:
	return {"version":3,"last":_last.duplicate(),"wear":_wear.duplicate(true),"exposure":_exposure.capture(),"samples":_sensors.capture(),
		"campaign":_continuity.capture(),"emissions":_work.capture(),"point":facts.cursor().seq}

func restore(state: Dictionary) -> bool:
	var point: Dictionary = facts.cursor()
	if state.get("version")!=3 or state.get("point")!=point.seq or state.get("campaign")!=_continuity.capture():
		return false
	for id in _ids:
		if state.last.get(id,-1)<0 or state.last[id]>point.at:
			return false
	_last = state.last.duplicate()
	if not _sensors.restore(state.samples) or not _work.restore(state.emissions) or not _exposure.restore(state.exposure):
		return false
	var saved = state.get("wear",{})
	if not saved is Dictionary:
		return false
	for id in saved:
		if not _last.has(id) or not saved[id] is Dictionary:
			return false
		for origin in saved[id].values():
			if not origin is Dictionary or not origin.get("at") is int or origin.at<0 or origin.at>_last[id] or not origin.get("base") is float or origin.base<0:
				return false
	_wear = saved
	_plan(snapshot(point),point.at)
	return not state.has("wear") or _wear==saved

func close() -> void:
	_ready = false
	_layer_demands = Callable()
	_staged.clear()
	facts = null
	_work = null
	_sensors = null
	_exposure = null
func catalogue_entry(model: String) -> Dictionary:
	return _models.get(model,{})

func falling_profiles() -> Dictionary:
	var result := {}
	for id in _ids:
		var item := row(id,facts.cursor())
		if item.get("geometry",{}).get("physical",false):
			var rule: Dictionary = _models[item.model]
			result[id] = {"device":true,"gravity":rule.get("gravity",9.81),"tolerance":rule.get("tolerance",0.01)}
	return result
func closing_rows(cut: Dictionary) -> Dictionary:
	var rows := snapshot(cut)
	for id in rows:
		_elapsed(id,rows[id],cut.at)
	return rows

func occupied(id: String,cut: Dictionary):
	var original := row(id,cut)
	if original.is_empty(): return null
	var regions := {}
	var model: Dictionary = _models[original.model]
	for name in model.get("parts",{}):
		if model.parts[name].has("region"): regions[name] = model.parts[name].region
	return {"regions":regions,"required":Catalogue.needs_coverage(model)}
