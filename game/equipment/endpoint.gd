extends RefCounted
## P2/P5. Only the endpoint bound to the current appointment can be used.
var _gear: WeakRef
var backup: Callable
var _directory

func _init(provider, appointments) -> void:
	_gear = weakref(provider)
	_directory = appointments

func frontier() -> int:
	return _directory.frontier.call()

func term(actor: String, at: int) -> Dictionary:
	return _directory.active.call(actor,at) if _gear.get_ref()!=null else {}

func available(actor: String, channel: String, rule: Dictionary, op: String, now: int, target := {}, required := 0) -> Dictionary:
	var service = _gear.get_ref()
	if service == null:
		return {}
	return _resolve(actor,channel,rule,op,service.facts.cursor(),term(actor,now),target,required)

# Restore the original choice, including a degraded mode. Current damage or
# reassignment may interrupt execution later, but cannot replace that choice.
func recognizes(action: Dictionary, rule: Dictionary) -> bool:
	var service = _gear.get_ref()
	if not action.get("actor") is String or not action.get("channel") is String or not action.get("op") is String:
		return false
	if service == null or not action.get("seq") is int or not action.get("start") is int or not action.get("term") is int or not action.get("manual") is bool or not action.get("recipient",{}) is Dictionary:
		return false
	var current: Dictionary = service.facts.cursor()
	var cut := {"run":current.run,"seq":action.seq,"at":action.start}
	var record: Dictionary = _directory.history_at.call(current.at).get("terms",{}).get(action.actor,{}).get(action.term,{})
	if not _directory.held_at.call(record,action.start,action.get("through",-1),action.seq):
		return false
	if service.facts.read(action.actor,["placement"],cut).get("status") != "present":
		return false
	var original := _resolve(action.actor,action.channel,rule,action.op,cut,record.grant,action.get("recipient",{}))
	if original.is_empty() or action.get("due") != action.start + original.duration:
		return false
	# The next equipment wake is local to the current clock, not the use.
	original.erase("until")
	for key in original:
		if action.get(key) != original[key]:
			return false
	return original.device or (not action.has("item") and not action.has("resources"))

func _resolve(actor: String, channel: String, rule: Dictionary, op: String, cut: Dictionary, grant: Dictionary, target: Dictionary, required := 0) -> Dictionary:
	var service = _gear.get_ref()
	var now: int = cut.at
	var fn: String = rule.get("functions",{}).get(op,"")
	if grant.is_empty() or service==null:
		return {}
	if fn=="":
		if rule.mode in ["shout","courier"] or op=="alert":
			return {"device":false,"duration":rule.duration,"subject":actor}
		return {}
	var endpoint := _binding(actor,channel,cut,grant)
	if endpoint.is_empty(): return {}
	var row: Dictionary = endpoint.row
	var item: String = endpoint.item
	var host: String = endpoint.host
	var permit: Dictionary = row.service.get("backup",{}).get(fn,{})
	if permit.is_empty() or not backup.call(permit,now) or target.is_empty() or permit.get("target")!=target or permit.get("actor")!=actor or permit.get("term")!=grant.term or permit.get("until",0)<=now or permit.get("channel")!=channel or permit.get("epoch")!=row.service.epoch:
		permit = {}
	var use: Dictionary = service.capacity(item,fn,cut,permit)
	if use.is_empty():
		return {}
	if required>0 and not _fits(row,use,now,required,false):
		return {"status":"storage_full"}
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
	return gear.row(action.item,gear.facts.cursor()).inscriptions.get(piece.extent) is int

# A recorded communication has a release time. Personal notes do not.
func recorded(item: String, extent: String, count: int, until: int) -> bool:
	var gear = _gear.get_ref()
	var cut: Dictionary = gear.facts.cursor()
	var last: Dictionary = gear.facts.last_present(item,["inscriptions"])
	if last.status!="present": return false
	var entry = last.facts.get("inscriptions",{}).get(extent)
	if last.get("departure",{}).get("at",cut.at)>=until or count==0:
		return entry == null
	return entry is Dictionary and entry.bytes == count and entry.until == until

# Start and commit can see different device contents.
func _fits(row: Dictionary, use: Dictionary, at: int, count: int, note: bool) -> bool:
	var model: Dictionary = _gear.get_ref().definition(row.model)
	var remaining: int = model.functions[use.function].get("note_bytes",use.storage) if note else use.storage
	if model.has("bytes"):
		remaining = mini(remaining,model.bytes)
	for entry in row.inscriptions.values():
		if entry is int:
			remaining -= entry
		elif entry.until>at:
			remaining -= entry.bytes
	return remaining>=count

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
		if not backup.call(allowance,cut.at) or allowance.remaining<action.cost or allowance.time<action.duration: return false
		allowance.remaining -= action.cost
		allowance.time -= action.duration
	if count>0:
		if not _fits(row,action,action.due,count,not action.has("record_bytes")):
			return false
		if action.has("record_bytes"):
			part.set_entry(action.item,"inscriptions",action.id,{"bytes":count,"until":action.record_until})
		else:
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

# Identity after a completed operation is independent of the resources
# required to start another. Never return the mutable equipment row.
func matches_endpoint(actor: String, appointment: int, channel: String, item: String, host: String, epoch: int, now: int) -> bool:
	var service = _gear.get_ref()
	if service==null: return false
	var cut: Dictionary = service.facts.cursor()
	if cut.at!=now: return false
	var current := term(actor,now)
	if current.get("term")!=appointment: return false
	var endpoint := _binding(actor,channel,cut,current)
	return not endpoint.is_empty() and endpoint.item==item and endpoint.host==host and endpoint.row.service.epoch==epoch and not endpoint.row.service.scrap

func _binding(actor: String, channel: String, cut: Dictionary, grant: Dictionary) -> Dictionary:
	var service = _gear.get_ref()
	var binding: Dictionary = grant.get("devices",{}).get(channel,{})
	var host: String = binding.get("host",actor)
	var item: String = binding.get("item","")
	if binding.has("socket"):
		var attached: Array = service.facts.read(binding.socket,["members"],cut).get("facts",{}).get("members",[])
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
		var person: Dictionary = service.facts.read(actor,["placement"],cut).get("facts",{})
		var seat: String = person.get("placement",{}).get("host","")
		if seat!=host:
			var station: Dictionary = service.facts.read(seat,["kind","placement","hull"],cut).get("facts",{})
			if station.get("kind")!="component" or station.placement.get("host")!=host or not station.hull.get("usable",false): return {}
			if binding.get("station")!=seat: return {}
	return {"host":host,"item":item,"row":row}
