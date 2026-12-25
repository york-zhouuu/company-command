extends RefCounted
## One read-only projection per candidate. No restored operation may publish
## a new receipt or infer history from a present-day location.
var _open := {}
var _used := {}
var _drives := {}
var _devices := {}
var _grants := {}
var _issue := ""
var _pay_issue := ""
var _through := {}
var _closing := {}
var _inputs := {}

func _supply(world, entry: Dictionary, point: Dictionary, part: Dictionary) -> void:
	var rec: Dictionary = part.record
	var id: String = part.subject
	var before: Dictionary = world.row_at(id,{"run":point.run,"seq":entry.seq-1,"at":entry.at})
	var after: Dictionary = world.row_at(id,{"run":point.run,"seq":entry.seq,"at":entry.at})
	if rec.has("motor_use"):
		var use: Dictionary = rec.motor_use
		# A cut can switch the feed before the time already spent is billed.
		var interval: Dictionary = _closing.get(id,{}).get("loads",_devices.get(id,{}))
		if use.from!=_through.get(id) or use.to!=entry.at or use.from>=use.to or use.loads!=interval:
			_pay_issue = "power_interval"
			return
		var rate := 0
		for load in interval.values(): rate += load.rate
		if interval.is_empty() or use.rate<rate or use.before!=before.service.get("residue",0): _pay_issue = "power_rate"
		var due: int = use.before+(use.to-use.from)*use.rate
		@warning_ignore("integer_division")
		if use.paid!=mini(before.stock,due/1000000) or use.after!=due%1000000 or after.service.get("residue",0)!=use.after or before.stock-after.stock<use.paid: _pay_issue = "power_debit"
		_through[id] = entry.at
		_closing.erase(id)
	if rec.has("loads") and rec.has("supply"):
		if rec.unit!="charge_per_second" or rec.at!=entry.at or rec.supply!=id: _pay_issue = "power_source"
		if before.service.get("drive_loads",{})!=rec.prior or before.service.epoch!=rec.epoch or rec.prior!=_devices.get(id,{}): _pay_issue = "power_epoch"
		if after.service.get("drive_loads",{})!=rec.loads: _pay_issue = "power_load"
		for load in rec.loads.values():
			if load.epoch!=rec.epoch or load.host!=before.placement.get("host") or load.start>entry.at: _pay_issue = "power_host"
		if not rec.prior.is_empty() and _through.get(id,-1)<entry.at:
			if not _closing.has(id): _closing[id] = {"loads":rec.prior,"at":entry.at}
		else:
			if not _closing.has(id): _through[id] = entry.at
		_devices[id] = rec.loads
	if not rec.has("elapsed_use"): return
	if before.get("model")!=rec.model or before.service.epoch!=rec.epoch or before.stock-after.stock!=rec.amount or rec.amount<0: _pay_issue = "tool_consumption"
	if after.placement.get("host")!=rec.actor: _pay_issue = "tool_custody"
	var lots: Dictionary = before.service.lots.duplicate()
	var count := 0
	for lot in rec.lots:
		if rec.lots[lot]<=0 or rec.lots[lot]>lots.get(lot,0): _pay_issue = "tool_lots"
		count += rec.lots[lot]
		lots[lot] = lots.get(lot,0)-rec.lots[lot]
		if lots[lot]==0: lots.erase(lot)
	if lots!=after.service.lots or count!=rec.amount: _pay_issue = "tool_lots"
	var item := {"unit":rec.input+"/"+rec.model,"subject":id,"count":rec.amount,"actor":rec.actor}
	_inputs.get_or_add(rec.expense,[]).append(item)

func _matches(row: Dictionary, plan: Dictionary) -> bool:
	var totals := {}
	for item in _inputs.get(row.expense,[]):
		var pair: PackedStringArray = item.unit.split("/",true,1)
		if item.actor!=row.operator or item.subject!=plan.get(pair[0]+"s",{}).get(pair[1]): return false
		if item.count>0: totals[item.unit] = totals.get(item.unit,0)+item.count
	return totals==row.debit

func collect(world, point: Dictionary) -> void:
	for seq in range(2,point.seq+1):
		var entry: Dictionary = world.entry(seq).duplicate()
		entry.seq = seq
		for group in entry.effects.values():
			var stopped: bool = group.get("physical",{}).has("stopped")
			for part in group.intent:
				var rec: Dictionary = part.record
				if part.owner=="D2" and not stopped:
					var granted: Dictionary = part.edits.get(part.subject,{}).get("reservation",{})
					if not granted.is_empty() and granted.get("token")==part.key and entry.patch.get(part.subject,{}).get("reservation")==granted:
						var address: Array = JSON.parse_string(part.key)
						if address[2]=="reserve" or address[2]=="transfer" and group.intent.any(func(other):return other.owner=="D1" and other.subject==part.subject and JSON.parse_string(other.key)[2]=="transfer_consent"):
							_grants[part.subject] = granted
				if part.owner=="H2" and rec.has("drives"): _drives = rec.drives
				if part.owner=="E5" and (rec.has("motor_use") or rec.has("loads") and rec.has("supply") or rec.has("elapsed_use") and (not stopped or rec.elapsed_use)):
					_supply(world,entry,point,part)
				if part.owner!="E3": continue
				for work in rec.get("released_controls",{}):
					var last: Dictionary = rec.released_controls[work]
					_close(work,last.expense,last.debit,entry.at,group.ref,"stopped")
				if rec.get("outward")!="interaction": continue
				var id: String = rec.work
				if rec.to!=entry.at or rec.control.work!=id or rec.control.team!=rec.team: _issue = "control_source"
				var debit: Dictionary = rec.get("previous_debit",{}) if rec.phase=="exchange" else rec.debit
				if stopped:
					if _open.has(id) and rec.phase!="start":
						for item in group.intent:
							if item.owner=="E5" and item.record.get("elapsed_use",false):
								var key: String = item.record.input+"/"+item.record.model
								_add(_open[id],{key:item.record.amount})
					continue
				if rec.phase=="exchange":
					if not _open.has(id): _issue = "orphan_exchange"
					else: _close(id,_open[id].expense,debit,entry.at,group.ref,"handover")
				if rec.phase in ["start","exchange"]:
					if _open.has(id) or _used.has(rec.expense): _issue = "duplicate_control"
					_open[id] = {"operator":rec.actor,"expense":rec.expense,"id":id,"step":rec.step,"from":entry.at,"debit":rec.debit.duplicate(),
						"team":rec.team,"hands":rec.hands,"lease":rec.control.lease,"part":rec.control.part,"station":rec.station,
						"root":group.root,"effect":group.ref,"basis":part.basis,"signatures":rec.signatures}
				else:
					_close(id,rec.expense,debit,entry.at,group.ref,"completed" if rec.phase=="finish" else "stopped")
	for id in _devices:
		if _devices[id].is_empty(): continue
		if _through.get(id)!=point.at: _pay_issue = "power_gap"
		var mounted: Dictionary = world.row_at(id,point)
		for load in _devices[id].values():
			if mounted.get("service",{}).get("epoch")!=load.epoch or mounted.placement.get("host")!=load.host: _pay_issue = "power_installation"
	if not _closing.is_empty(): _pay_issue = "power_not_paid"
	for expense in _inputs:
		if not _used.has(expense) and not _open.values().any(func(r):return r.expense==expense): _pay_issue = "orphan_input"

func _add(row: Dictionary, debit: Dictionary) -> void:
	for unit in debit: row.debit[unit] = row.debit.get(unit,0)+debit[unit]

func _close(id: String,expense: String,debit: Dictionary,at: int,effect: Array,outcome: String) -> void:
	var row: Dictionary = _open.get(id,{})
	if row.get("expense")!=expense or row.from>at:
		_issue = "orphan_release"
		return
	_add(row,debit)
	row.end = at
	row.finish = effect
	row.outcome = outcome
	_used[expense] = row
	_open.erase(id)

func check(caller: String, query: Dictionary) -> bool:
	if caller in ["D1","E3"] and _issue!="": return false
	match caller:
		"D2": return _grants.get(query.slot)==query.grant
		"H2":
			if query.get("drives")!=_drives: return false
			var connected := {}
			for device in _devices:
				for source in _devices[device]:
					var load: Dictionary = _devices[device][source]
					connected.get_or_add(device,{})[source] = {"host":load.host,"function":load.function,"rate":load.rate}
			return connected==query.motors
		"E5":
			if _pay_issue!="": return false
			var loads: Dictionary = query.loads
			for id in _devices:
				if _devices[id]!=loads.get(id,{}): return false
			for id in loads:
				if loads[id]!=_devices.get(id,{}): return false
			return true
		"E3":
			if query.has("active"): return _open.size()==query.active.size() and _open.keys().all(func(id):return _open[id].expense==query.active.get(id))
			var row: Dictionary = _open.get(query.id,{})
			if row.is_empty() or not _matches(row,query.plan): return false
			for key in ["expense","step","from","effect","root","basis","hands","lease","part","station","team","signatures","debit"]:
				if row[key]!=query.get(key): return false
			return true
		"D1":
			if query.has("closed"): return _used.size()==query.closed.size() and _used.keys().all(func(k):return k in query.closed)
			var row: Dictionary = _used.get(query.expense,{})
			if row.is_empty() or row.finish!=query.effect or row.id!=query.id or row.step!=query.step or row.from!=query.start or row.end!=query.end or row.outcome!=query.result: return false
			if row.team.size()!=query.actual.size() or row.operator!=query.operator or not _matches(row,query.plan): return false
			var physical := []
			for actor in row.team:
				var station: Dictionary = row.station[actor]
				for name in [station.resource,station.part,station.host,JSON.stringify(station.group)]:
					if name not in physical: physical.append(name)
			if query.physical!=physical: return false
			for actor in row.team:
				var amount: Dictionary = query.actual.get(actor,{}).duplicate()
				if amount.get("us")!=row.end-row.from or row.signatures[actor]!=[query.signers.get(actor),query.revisions.get(actor)]: return false
				amount.erase("us")
				if amount!=(row.debit if actor==query.operator else {}): return false
			return true
	return false
