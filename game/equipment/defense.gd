extends RefCounted
## E5 owns the instrument and its physical costs. E3 alone requests
## personal authority and the original equipment lease.
const Rules = preload("capabilities.gd")
var permit: Callable
var measure: Callable
var _owner: WeakRef
var _work
var _channel
var _wake: Callable
var _live := {}
var _prepared := {}
var _bindings := {}
var _unpaid := {}
var gear:
	get: return _owner.get_ref()

func attach(service,work,queue) -> void:
	_owner = weakref(service)
	_work = work
	_channel = queue.bind("E5",self)
	_wake = queue.request_round

static func _automatic(mode: Dictionary,profiles: Dictionary) -> bool:
	var profile: String = mode.get("output",{}).get("profile","")
	return mode.get("automatic",false) and profiles.get(profile,{}).has("reaction")

# A function enabled for this battle cannot inherit the old watch.
# The state passed here is a departure or an imported campaign copy.
static func end_watches(state: Dictionary,model: Dictionary,profiles: Dictionary) -> void:
	for name in state.get("active",{}):
		if state.active[name] and _automatic(model.functions.get(name,{}),profiles):
			state.active[name] = false

func permits(plan: Dictionary,row: Dictionary,step: Dictionary) -> bool:
	if step.op not in ["enable","fire","intercept"] or not step.has("function"): return false
	var mode: Dictionary = gear.definition(row.model).functions[step.function]
	var profile: String = mode.get("output",{}).get("profile","")
	if not _automatic(mode,gear.propagation.profiles): return false
	if step.op!="enable" and (not row.service.active.get(step.function,false) or plan.protection.shots!=0 or gear.propagation.profiles[profile].get("support",{}).get("source")!="device"): return false
	var protect: String = plan.protection.protect
	return protect!="" and (protect==plan.item or protect==row.placement.get("host",""))

func open(action: Dictionary,watch: Dictionary,receipt: Dictionary,usage: Dictionary) -> bool:
	var cut: Dictionary = gear.facts.cursor()
	var row: Dictionary = gear.row(watch.item,cut)
	var step: Dictionary = action.rule.steps[action.index]
	if _live.has(watch.item) or row.is_empty() or not permits(action.plan,row,step): return false
	var mode: Dictionary = gear.definition(row.model).functions[step.function]
	var profile: String = mode.output.profile
	var rule: Dictionary = gear.propagation.profiles[profile]
	var at: int = receipt.at
	var anchor: Dictionary = gear.facts.position(action.plan.protection.protect,cut)
	if anchor.status!="ok": return false
	_live[watch.item] = {"watch":watch.duplicate(true),"function":step.function,"action":action.duplicate(true),
		"host":row.placement.get("host",""),"profile":profile,"cycle":0,"shots":usage.shots,"spent":usage.spent,
		"anchor":{"at":at,"point":anchor.pose.point},"start":at,"sample":at+rule.sensor.period,"target":{},"active":{}}
	if step.op!="enable":
		for slot in receipt.get("releases",{}):
			var output: Dictionary = receipt.releases[slot]
			if output.subject!=watch.item or output.ordinal!=watch.index: continue
			var key := JSON.stringify([receipt.effect,slot])
			_bindings[key] = {"item":watch.item,"signal":"","aim":output.direction,"last":{},"until":output.until}
			_live[watch.item].active[key] = true
	return true

func _basis(state: Dictionary,cut: Dictionary,standby := false,price := 0) -> Dictionary:
	var row: Dictionary = gear.operating_basis(state.watch.item,cut,state.function,price,standby)
	if row.is_empty() or row.service.epoch!=state.watch.epoch or row.placement.get("host","")!=state.host or not row.service.active.get(state.function,false): return {}
	return row if row.functions.get(state.function,false) else {}

func holding(watch: Dictionary,cut: Dictionary) -> bool:
	var state: Dictionary = _live.get(watch.item,{})
	return state.get("watch")==watch and not state.get("ended",false) and not _basis(state,cut,true).is_empty()

func order(watch: Dictionary,cut: Dictionary) -> Dictionary:
	if not holding(watch,cut): return {"error":"inactive"}
	var state: Dictionary = _live[watch.item]
	var rule: Dictionary = gear.propagation.profiles[state.profile]
	var grant: Dictionary = state.action.plan.protection
	var deadline: int = mini(watch.until,grant.until)
	var last_usable := deadline-1
	if state.shots>=grant.shots:
		var last := -1
		last_usable = -1
		for key in state.active:
			var binding: Dictionary = _bindings[key]
			var expiry: int = binding.last.get("until",binding.until)
			# A new reading may renew an old one at its exact expiry.
			# The actual lifetime and authorization still end there.
			last = maxi(last,mini(binding.until,expiry))
			last_usable = maxi(last_usable,mini(binding.until-1,expiry))
		last_usable = mini(last_usable,deadline-1)
		deadline = mini(deadline,last)
		if deadline<=cut.at: return {"error":"complete"}
	if state.has("processing"): return {"wait":mini(deadline,state.processing.at)}
	var cooldown: int = gear.row(watch.item,cut).service.cooldown.get(state.function,0)
	var ready := maxi(cut.at+1,cooldown)
	if state.sample<ready:
		var period: int = rule.sensor.period
		state.sample += (1+((ready-state.sample-1)/period))*period
	var trigger: int = state.target.get("due",-1)
	var launch: bool = trigger>=ready and trigger<state.target.get("until",-1) and state.shots<grant.shots
	var due: int = trigger if launch else state.sample
	var stage := "release" if launch else "measure"
	var cost: int = rule.reaction[stage]
	var usable: int = due+rule.sensor.get("latency",0)
	if not launch and usable>last_usable:
		state.expire = deadline
		return {"wait":state.expire}
	if (launch and due>=deadline) or cost>grant.budget-state.spent or _basis(state,cut,true,cost).is_empty(): return {"error":"expired"}
	return {"stage":stage,"due":due,"cost":cost,"serial":state.cycle+1}

func reserve(watch: Dictionary,step: Dictionary) -> bool:
	if order(watch,gear.facts.cursor())!=step: return false
	var state: Dictionary = _live[watch.item]
	var key := JSON.stringify(["autonomous",watch.item,watch.id,watch.revision,watch.index,watch.activation,step.serial])
	if step.stage=="release":
		state.ticket = _channel.plan(key,0,step.due,{"item":watch.item})
		if state.ticket.status!="scheduled": return false
	state.order = step.duplicate(true)
	state.key = key
	return true

func cease(watch: Dictionary) -> void:
	var state: Dictionary = _live.get(watch.item,{})
	if state.get("watch")!=watch: return
	if state.has("ticket"): _channel.cancel(state.ticket)
	for key in state.active:
		_bindings[key].ended = gear.facts.cursor().at
	_live.erase(watch.item)
	_wake.call(true)

# A receiver can still be powered after the last shot. Its lower
# standby price is private to the drain and wear calculation.
func standby(rows: Dictionary,models: Dictionary,links: Dictionary,at: int) -> Dictionary:
	var result := {}
	for item in _live:
		var state: Dictionary = _live[item]
		if state.get("ended",false) or state.watch.until<=at or not rows.has(item): continue
		var row: Dictionary = rows[item]
		var fn: String = state.function
		if row.service.epoch!=state.watch.epoch or not row.service.active.get(fn,false): continue
		if row.functions.get(fn,false): continue
		var projection := rows.duplicate()
		projection[item] = row.duplicate(true)
		projection[item].service.cooldown.erase(fn)
		if Rules.resolve(projection,models,at,links,{item:{fn:0}})[item].get(fn,false): result[item] = fn
	return result

func next_at() -> int:
	var next := -1
	for state in _live.values():
		if state.has("expire") and (next<0 or state.expire<next): next = state.expire
		if state.has("processing") and (next<0 or state.processing.at<next): next = state.processing.at
		if state.get("order",{}).get("stage")!="measure": continue
		if next<0 or state.order.due<next: next = state.order.due
	return next

func prepare(ticket: Dictionary,at: int) -> Dictionary:
	var state: Dictionary = _live[ticket.data.item]
	if state.key!=ticket.id or state.order.due!=at: return {"result":{"status":"obsolete"}}
	var result := _stage(state,gear.facts.cursor())
	if result.has("group"): return result
	return {"result":{"status":result.get("error","interrupted")}}

func settled(ticket: Dictionary,receipt: Dictionary) -> void:
	var state: Dictionary = _live[ticket.data.item]
	state.erase("ticket")
	_accept(state,receipt)

func collect_due(cut: Dictionary) -> Dictionary:
	for item in _unpaid.keys():
		if not _remit(_live[item],_unpaid[item]): return {"error":"unconfirmed_step"}
	var groups := []
	for item in _live:
		var state: Dictionary = _live[item]
		if state.get("expire",-1)==cut.at:
			state.erase("expire")
			state.ended = true
		if state.has("processing") and state.processing.at<=cut.at:
			if holding(state.watch,cut): _readings(state,state.processing.read,state.processing.receipt)
			state.erase("processing")
		if state.get("order",{}).get("stage")!="measure" or state.order.due!=cut.at: continue
		var entry: Dictionary = _prepared.get(state.key,{})
		if not entry.is_empty():
			var recovered: Dictionary = gear.facts.receipt(entry.group.key)
			if recovered.status=="applied":
				_accept(state,recovered)
				continue
		var result := _stage(state,cut)
		if result.has("error"): return result
		if result.has("waiting"): continue
		if result.has("group"): groups.append(result.group)
		else: _accept(state,{"status":"interrupted"})
	return {"groups":groups,"again":not groups.is_empty()}

func applied(receipts: Dictionary) -> String:
	var missing := false
	for state in _live.values():
		var entry: Dictionary = _prepared.get(state.get("key",""),{})
		if entry.is_empty(): continue
		var reply: Dictionary = receipts.get(entry.group,{})
		if reply.is_empty(): reply = gear.facts.receipt(entry.group.key)
		if reply.get("status") in [null,"unknown","obsolete"]:
			missing = true
			continue
		_accept(state,reply)
	if missing: return "missing_device_payment"
	return "" if _unpaid.is_empty() else "unconfirmed_step"

func _stage(state: Dictionary,cut: Dictionary) -> Dictionary:
	var watch: Dictionary = state.watch
	var step: Dictionary = state.order
	var mandate: Dictionary = permit.call({"watch":watch,"stage":step},cut)
	if mandate.is_empty() or mandate.maximum!=step.cost: return {}
	var basis := _basis(state,cut,false,step.cost)
	if basis.is_empty() or not basis.functions.get(state.function,false) or basis.stock<step.cost: return {}
	var before: Dictionary = gear.row(watch.item,cut)
	var row := before.duplicate(true)
	var mode: Dictionary = Rules.mode(basis,gear.definition(row.model),state.function,{})
	if mode.is_empty(): return {}
	var part = gear.facts.begin(state.key,watch.item,"defense",cut)
	part.record = {"authorization":watch.activation,"stage":step,"method":state.action.plan.method,
		"step":watch.index,"expense":mandate.expense,"lease":mandate.lease,"cost":step.cost}
	var entry := {"group":part}
	if step.stage=="measure":
		var pose: Dictionary = gear.facts.position(watch.item,cut)
		var protected_pose: Dictionary = gear.facts.position(mandate.scope.protect,cut)
		if pose.status!="ok" or protected_pose.status!="ok": return {"error":"missing_sensor_pose"}
		var read: Dictionary = measure.call(cut,watch.item,state.profile,pose.pose,protected_pose.pose.point,state.anchor,mandate.scope.kinds)
		if read.has("error") or read.has("waiting"): return read
		part.record.observations = read
		entry.read = read
		entry.anchor = {"at":cut.at,"point":protected_pose.pose.point}
		mode = {}
	else:
		var target: Dictionary = state.target
		if target.get("due")!=cut.at or target.until<=cut.at or target.usable>cut.at or target.kind not in mandate.scope.kinds: return {}
		var aim := {"direction":target.direction,"frame":"world","operation":mandate.expense}
		var emission: Dictionary = _work.output_record(state.action,row,aim,mode,state.key)
		if emission.is_empty(): return {"error":"missing_reaction_output"}
		emission.guidance = target.duplicate(true)
		part.record.projectile_output = emission
		part.derive(target.receipt)
		entry.emission = emission
	var lots := Rules.draw(basis,step.cost)
	_work._debit(part,row,{"id":watch.item,"mode":mode,"lots":lots,"at":cut.at})
	row.service.last_work = state.key
	gear.write(part,before,row)
	_prepared[state.key] = entry
	return {"group":part}

# Choose only from authorized estimates. An overlapping earliest window
# is indistinguishable and retains the stable measurement order.
func _readings(state: Dictionary,read: Dictionary,receipt: Dictionary) -> void:
	var rule: Dictionary = gear.propagation.profiles[state.profile]
	state.target = _target(rule,read,receipt)
	for key in state.active.keys():
		var binding: Dictionary = _bindings[key]
		var now: int = gear.facts.cursor().at
		if binding.until<=now or binding.last.get("until",now)<now:
			binding.ended = mini(binding.until,binding.last.get("until",binding.until))
			state.active.erase(key)
			continue
		var observed := _observation(binding,read,receipt,now)
		binding.signal = observed.signal
		binding.last = observed.last
		if observed.last.lost:
			binding.ended = now
			state.active.erase(key)

# A previously paid measurement can mature before the collecting worker
# runs at the same instant. Both consumers project it by the same rule.
static func _observation(binding: Dictionary,read: Dictionary,receipt: Dictionary,now: int) -> Dictionary:
	var signal_id: String = binding.signal
	var update := {"lost":true,"at":receipt.at,"usable":now,"until":now}
	if signal_id=="":
		var best := 0.0
		for sample in read.signals:
			var score: float = binding.aim.dot(sample.direction)
			if score>best:
				signal_id = sample.signal
				best = score
	for record in read.signals:
		if record.signal==signal_id:
			update = record.duplicate(true)
			break
	update.receipt = receipt.effect.duplicate()
	return {"signal":signal_id,"last":update}

func _accept(state: Dictionary,receipt: Dictionary) -> void:
	var entry: Dictionary = _prepared.get(state.key,{})
	_prepared.erase(state.key)
	var paid: bool = receipt.get("status") in ["applied","already_applied"]
	if paid:
		state.spent += state.order.cost
		state.cycle = state.order.serial
		if state.order.stage=="measure":
			state.anchor = entry.anchor
			var sensor: Dictionary = gear.propagation.profiles[state.profile].sensor
			var latency: int = sensor.get("latency",0)
			if latency>0:
				state.processing = {"at":receipt.at+latency,"read":entry.read,"receipt":{"at":receipt.at,"effect":receipt.effect.duplicate()}}
			else: _readings(state,entry.read,receipt)
			state.sample += sensor.period
		else:
			state.shots += 1
			_work.acknowledge(entry.emission,receipt)
			if gear.propagation.profiles[state.profile].get("support",{}).get("source")=="device":
				for slot in receipt.releases:
					var key := JSON.stringify([receipt.effect,slot])
					_bindings[key] = {"item":state.watch.item,"signal":state.target.signal,"last":state.target.duplicate(true),"until":receipt.releases[slot].until}
					state.active[key] = true
			state.target = {}
	else: state.ended = true
	var actual: Array = receipt.effect if paid else []
	if not _remit(state,actual): _unpaid[state.watch.item] = actual

func _remit(state: Dictionary,effect: Array) -> bool:
	var request := {"watch":state.watch,"stage":state.order,"effect":effect}
	if permit.call(request,gear.facts.cursor()).is_empty(): return false
	_unpaid.erase(state.watch.item)
	state.erase("order")
	return true

func window(source: Array,slot: String,cut: Dictionary) -> Dictionary:
	if gear==null or cut!=gear.facts.cursor(): return {"error":"expired_window"}
	var key := JSON.stringify([source,slot])
	var binding: Dictionary = _bindings.get(key,{})
	if binding.is_empty(): return {"error":"missing_support"}
	if binding.last.get("lost",false): return {"edge":binding.last.usable,"reading":binding.last.duplicate(true)}
	if binding.has("ended"): return _lost(binding.ended)
	if cut.at>=binding.until: return _lost(binding.until)
	if binding.last.get("until",cut.at)<cut.at: return _lost(binding.last.until)
	var state: Dictionary = _live.get(binding.item,{})
	if state.is_empty() or not state.active.has(key): return {"error":"missing_support"}
	if gear.row(binding.item,cut).is_empty():
		var last: Dictionary = gear.facts.last_present(binding.item,["kind"])
		if last.has("departure"): return _lost(last.departure.at)
		return {"error":"missing_device_basis"}
	var permission: Dictionary = permit.call({"watch":state.watch,"window":true},cut)
	if not permission.has("until"): return {"error":"missing_authorization"}
	if permission.until<=cut.at or state.get("expire",binding.until)<=cut.at: return _lost(cut.at)
	if not holding(state.watch,cut): return _lost(cut.at)
	var edge := mini(binding.until,permission.until)
	var next: int = gear._use_edge(binding.item,state.function,cut,{})
	if next>cut.at: edge = mini(edge,next)
	var reading: Dictionary = binding.last.duplicate(true)
	if state.has("processing"):
		var pending: Dictionary = state.processing
		if pending.at<=cut.at: reading = _observation(binding,pending.read,pending.receipt,pending.at).last
		else: edge = mini(edge,pending.at)
	return {"edge":edge,"reading":reading}

static func _lost(at: int) -> Dictionary:
	return {"edge":at,"reading":{"lost":true,"at":at,"usable":at,"until":at}}

func close() -> void:
	permit = Callable()
	measure = Callable()
	_wake = Callable()
	_channel = null
	_work = null
	_prepared.clear()
	_live.clear()
	_bindings.clear()

func capture() -> Dictionary:
	var live := _live.duplicate(true)
	for state in live.values():
		if state.has("ticket"): state.ticket = {"id":state.ticket.id,"generation":state.ticket.generation}
	return {"live":live,"bindings":_bindings.duplicate(true)}

func restore(saved: Dictionary) -> bool:
	if not saved.get("live") is Dictionary or not saved.get("bindings") is Dictionary: return false
	_live = saved.live.duplicate(true)
	_bindings = saved.bindings.duplicate(true)
	for state in _live.values():
		if not state.has("ticket"): continue
		var receipt: Dictionary = _channel.result(state.ticket.id)
		if receipt.status!="pending" or receipt.generation!=state.ticket.generation: return false
		state.ticket = receipt
	return true

func matches(watches: Dictionary, cut: Dictionary, evidence: Callable) -> bool:
	if not _prepared.is_empty() or not _unpaid.is_empty() or _live.size()!=watches.size(): return false
	var jobs: Dictionary = _channel.pending_work()
	for item in _live:
		var state: Dictionary = _live[item]
		var grant: Dictionary = watches.get(item,{})
		if grant.get("watch")!=state.watch or grant.action!=state.action or not holding(state.watch,cut): return false
		var rule: Dictionary = gear.propagation.profiles[state.profile]
		if state.has("processing"):
			var paid: Dictionary = evidence.call("measurement",{"item":item,"effect":state.processing.receipt.effect})
			if paid.get("activation")!=state.watch.activation or paid.at!=state.processing.receipt.at or paid.read!=state.processing.read: return false
			if paid.at+rule.sensor.get("latency",0)!=state.processing.at: return false
		if not state.target.is_empty():
			var original: Dictionary = evidence.call("measurement",{"item":item,"effect":state.target.receipt})
			if original.get("activation")!=state.watch.activation or _target(rule,original.read,{"effect":state.target.receipt})!=state.target: return false
		var order: Dictionary = state.get("order",{})
		if not order.is_empty():
			if order.stage not in ["measure","release"] or order.cost!=rule.reaction[order.stage] or order.cost>state.action.plan.protection.budget-state.spent: return false
			if order.stage=="measure" and order.due!=state.sample: return false
			if order.stage=="release" and (order.due!=state.target.get("due") or state.shots>=state.action.plan.protection.shots): return false
			if state.key!=JSON.stringify(["autonomous",item,state.watch.id,state.watch.revision,state.watch.index,state.watch.activation,order.serial]): return false
		if grant.order!=order or grant.shots!=state.shots or grant.spent!=state.spent: return false
		if state.watch.until<=cut.at or state.get("processing",{}).get("at",cut.at+1)<=cut.at: return false
		if not order.is_empty() and (order.due<=cut.at or order.serial!=state.cycle+1): return false
		if state.has("ticket")!=(order.get("stage")=="release"): return false
		if state.has("ticket"):
			var job: Dictionary = jobs.get(state.key,{})
			if job.get("id")!=state.ticket.id or job.generation!=state.ticket.generation or job.due!=order.due or job.data!={"item":item}: return false
			jobs.erase(state.key)
		for key in state.active:
			if _bindings.get(key,{}).get("item")!=item or _bindings[key].has("ended"): return false
	for key in _bindings:
		var binding: Dictionary = _bindings[key]
		var activation := []
		if not binding.has("ended"):
			if not _live.get(binding.item,{}).get("active",{}).has(key): return false
			activation = _live[binding.item].watch.activation
		if not binding.last.is_empty():
			if binding.last.get("signal",binding.signal)!=binding.signal or not _matched_reading(binding.item,binding.last,evidence,activation): return false
	return jobs.is_empty()

static func _matched_reading(item: String,reading: Dictionary,evidence: Callable,activation := []) -> bool:
	var paid: Dictionary = evidence.call("measurement",{"item":item,"effect":reading.get("receipt",[])})
	if paid.is_empty() or (not activation.is_empty() and activation!=paid.activation): return false
	if reading.get("lost",false) and not reading.has("signal"): return reading.at==paid.at
	var sample := reading.duplicate()
	sample.erase("receipt")
	sample.erase("due")
	return sample in paid.read.signals

static func _target(rule: Dictionary,read: Dictionary,receipt: Dictionary) -> Dictionary:
	var soon := INF
	var candidates := []
	for record in read.signals:
		var due: int = record.usable+rule.reaction.delay
		if not record.approaching or record.distance>rule.reaction.range or due>=record.until: continue
		if record.has("latest"): soon = minf(soon,record.latest)
		candidates.append(record)
	var target := {}
	for record in candidates:
		if record.earliest>soon: continue
		target = record.duplicate(true)
		target.due = record.usable+rule.reaction.delay
		target.receipt = receipt.effect.duplicate()
		break
	return target
