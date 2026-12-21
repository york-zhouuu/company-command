extends RefCounted
## P2/P5. Only the endpoint bound to the current appointment can be used.
var _gear: WeakRef
var _directory

func _init(provider, appointments) -> void:
	_gear = weakref(provider)
	_directory = appointments

func term(actor: String, at: int) -> Dictionary:
	return _directory.active(actor,at) if _gear.get_ref()!=null else {}

func available(actor: String, channel: String, rule: Dictionary, op: String, now: int, target := {}) -> Dictionary:
	var service = _gear.get_ref()
	var grant := term(actor,now)
	var fn: String = rule.get("functions",{}).get(op,"")
	if grant.is_empty() or service==null:
		return {}
	if fn=="":
		if rule.mode in ["shout","courier"] or op=="alert":
			return {"device":false,"duration":rule.duration,"subject":actor}
		return {}
	var binding: Dictionary = grant.get("devices",{}).get(channel,{})
	var host: String = binding.get("host",actor)
	var cut: Dictionary = service.facts.cursor()
	var item: String = binding.get("item","")
	if binding.has("socket"):
		var attached: Array = service.facts.read(binding.socket,["members"]).get("facts",{}).get("members",[])
		item = ""
		for candidate in attached:
			var installed: Dictionary = service.row(candidate,cut)
			if installed.get("placement",{}).get("relation")=="mounted":
				item = candidate
				break
	var row: Dictionary = service.row(item,cut)
	if row.is_empty() or row.placement.get("host")!=binding.get("socket",host):
		return {}
	if binding.has("socket") and not binding.get("remote",false):
		var anchor: String = binding.socket
		while anchor!=host:
			var mount: Dictionary = service.facts.read(anchor,["placement"],cut).get("facts",{})
			if not mount.get("placement",{}).has("host"):
				return {}
			anchor = mount.placement.host
	if host!=actor and not binding.get("remote",false):
		var person: Dictionary = service.facts.read(actor,["placement"]).get("facts",{})
		if person.get("placement",{}).get("host")!=host:
			return {}
	var permit: Dictionary = row.service.get("backup",{}).get(fn,{})
	if target.is_empty() or permit.get("target")!=target or permit.get("actor")!=actor or permit.get("term")!=grant.term or permit.get("until",0)<=now or permit.get("channel")!=channel or permit.get("epoch")!=row.service.epoch:
		permit = {}
	var use: Dictionary = service.capacity(item,fn,cut,permit)
	if use.is_empty():
		return {}
	use.duration = maxi(rule.duration,use.duration)
	use.since = now
	var boundary: int = grant.get("until",-1)
	if use.function!=fn:
		boundary = permit.until if boundary<0 else mini(boundary,permit.until)
	if boundary>=0:
		use.until = boundary if use.until<0 else mini(boundary,use.until)
	if use.function!=fn and (now+use.duration>permit.until or use.duration>permit.time):
		return {}
	use.merge({"subject":item,"device":true,"host":host,"primary":fn,"recipient":target.duplicate(true)})
	return use

func held(actor: String, channel: String, rule: Dictionary, piece: Dictionary, now: int) -> bool:
	var action := available(actor,channel,rule,"display",now)
	if not action.has("item") or piece.get("carrier")!=action.item:
		return false
	var gear = _gear.get_ref()
	return gear.row(action.item,gear.facts.cursor()).inscriptions.has(piece.extent)

func contribute(group, action: Dictionary, count := 0) -> bool:
	if not action.device:
		return count==0
	var provider = _gear.get_ref()
	var cut: Dictionary = provider.facts.cursor()
	var row: Dictionary = provider.row(action.item,cut)
	if row.is_empty() or row.service.epoch!=action.epoch or not row.functions.get(action.function,false) or row.stock<action.cost:
		return false
	var part = provider.facts.begin(action.id,action.item,"device_use",cut)
	var after := row.duplicate(true)
	if action.function!=action.primary:
		if not after.service.get("backup",{}).has(action.primary):
			return false
		var allowance: Dictionary = after.service.backup[action.primary]
		allowance.remaining -= action.cost
		allowance.time -= action.duration
	if count>0:
		var model: Dictionary = provider.definition(row.model)
		var spec: Dictionary = model.functions[action.function]
		var remaining: int = spec.get("storage",action.storage) if action.has("record_bytes") else spec.get("note_bytes",action.storage)
		if model.has("bytes"):
			remaining = mini(remaining,model.bytes)
		for size in row.inscriptions.values():
			remaining -= size
		if remaining<count:
			return false
		part.set_entry(action.item,"inscriptions",action.id,count)
	if action.cooldown>0:
		after.service.cooldown[action.function] = action.due+action.cooldown
	var charge := preload("capabilities.gd").draw(after,action.cost)
	provider.write(part,row,after)
	part.record = {"operation":action.op,"epoch":action.epoch,"function":action.function,"consumed":charge,"bytes":count}
	group.include(part)
	group.require("E5")
	return true
func linked(item: String, epoch: int, endpoint: Dictionary) -> bool:
	var service = _gear.get_ref()
	if service==null or not endpoint.has("item"):
		return false
	var cut: Dictionary = service.facts.cursor()
	var instrument: Dictionary = service.row(item,cut)
	if instrument.is_empty() or instrument.service.epoch!=epoch or instrument.service.scrap:
		return false
	var source: Dictionary = service.row(endpoint.item,cut)
	return item==endpoint.item or (item in source.service.ports.values() and source.placement.get("host")==instrument.placement.get("host"))
