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
var material
var facts
var _models := {}
var _ids := []
var _last := {}
var _rates := {}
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
func deploy(content: Dictionary, address: Dictionary, storage, saved: Dictionary) -> String:
	_models = content.get("equipment",{}).duplicate(true)
	var issue := Catalogue.freeze(_models)
	if issue!="":
		return issue
	var rows: Dictionary = content.entities.get("E5",{})
	issue = _continuity.open(address,storage,rows,content,saved)
	if issue!="":
		return issue
	issue = Catalogue.deploy(_models,rows)
	if issue!="":
		return issue
	if not rows.is_empty():
		content.entities.E5 = rows
	_ids = rows.keys()
	var enabled := Rules.resolve(rows,_models,0)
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

func medical() -> Dictionary:
	return {"protect":_exposure.protect,"apply":_exposure.apply_layers,"supply":_work.supply}

func fieldwork() -> Dictionary:
	return {"method":_work.method,"step":_work.perform,"can":_work.eligible,"reserve":_work.resources,"confirm":_work.acknowledge}

func consumer(role: String) -> Dictionary:
	if role=="C4":
		return {"methods":_work.options}
	if role in ["H3","H5"]:
		var port := {"capacity":capability}
		if role=="H5":
			port.emissions = _work.emissions
		return port
	return {}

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

func capability(id: String, function: String, cut: Dictionary) -> Dictionary:
	if facts==null or cut!=facts.cursor():
		return {}
	return capacity(id,function,cut)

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
	var source: Dictionary = bind.call(_sensors.take)
	_sensors.connect_source(source.offer,source.binding)

func deliver_samples(_cut: Dictionary, _round: int) -> String:
	return _sensors.publish()

func _edge(at: int) -> void:
	if _next<0 or at<_next:
		_next = at

func _plan(rows: Dictionary, at: int) -> void:
	_next = -1
	_rates.clear()
	for id in rows:
		var item: Dictionary = rows[id]
		var rule: Dictionary = _models[item.model]
		var state: Dictionary = item.service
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
		var rates := {}
		var forces := {}
		for pressure in state.pressure.values():
			for part in pressure.weights:
				forces[part] = forces.get(part,0.0)+pressure.load*pressure.weights[part]
		for key in rule.get("parts",{}):
			var material_rule: Dictionary = rule.parts[key]
			var rate: float = forces.get(key,0.0)*material_rule.get("pressure",0)+(material_rule.get("wear",0) if use else 0)
			var left: float = material_rule.strength-state.damage.get(key,0.0)
			if rate>0 and left>0:
				rates[key] = rate
				_edge(_last[id]+maxi(1,ceili(left*1000000.0/rate)))
		if power>0:
			_edge(_last[id]+maxi(1,ceili((1000000.0-state.get("residue",0))/power)))
		if power>0 or not rates.is_empty():
			_rates[id] = {"power":power,"parts":rates}
	var sample := _sensors.next_at()
	if sample>=0:
		_edge(sample)

func next_at() -> int:
	return _next

func _elapsed(id: String, item: Dictionary, at: int) -> void:
	var elapsed: int = at-_last[id]
	if elapsed<=0 or not _rates.has(id):
		return
	var state: Dictionary = item.service
	var rate: Dictionary = _rates[id]
	var energy: int = state.get("residue",0)+elapsed*rate.power
	state.residue = energy%1000000
	@warning_ignore("integer_division")
	var spent: int = energy/1000000
	if spent>0:
		Rules.draw(item,mini(spent,item.stock))
	for zone in rate.parts:
		state.damage[zone] = state.damage.get(zone,0.0)+elapsed*rate.parts[zone]/1000000.0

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
	var ready := Rules.resolve(current,_models,cut.at)
	var groups := []
	for id in current:
		var after: Dictionary = current[id]
		after.functions = ready[id]
		if prior[id]==after and not notices.has(id) and not sampled.has(id):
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
		write(part,prior[id],after)
		_staged[part] = {"id":id,"effects":changes,"samples":sampled.get(id,[])}
		groups.append(part)
	if groups.is_empty():
		for id in current:
			_last[id] = cut.at
		_plan(current,cut.at)
	return {"groups":groups,"again":not groups.is_empty()}

func applied(receipts: Dictionary) -> String:
	for part in receipts:
		var result: Dictionary = receipts[part]
		if result.status not in ["applied","already_applied"]:
			return "equipment/"+result.status
		var change: Dictionary = _staged[part]
		_last[change.id] = result.at
		_exposure.confirm(change.effects,result)
		_sensors.confirm(change.id,change.samples,result)
	_staged.clear()
	for id in _ids:
		_last[id] = facts.cursor().at
	_plan(snapshot(facts.cursor()),facts.cursor().at)
	return ""

func seal(battle: String, branch: String, proof: Dictionary) -> Dictionary:
	return _continuity.seal(self,battle,branch,proof)

func capture() -> Dictionary:
	return {"version":3,"last":_last.duplicate(),"exposure":_exposure.capture(),"samples":_sensors.capture(),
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
	_plan(snapshot(point),point.at)
	return true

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
