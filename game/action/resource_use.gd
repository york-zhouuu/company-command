extends RefCounted
## D2. A claim is local to its issuer and operation. The batch has no
## ordering preference. Only acknowledged uses survive a closed boundary.
var movement_released: Callable
var request_round: Callable
var budgets: Callable
var _waiting := {}
var _leases := {}
var _disputes := {}
var _delivery := []
var _generation := 0
var _collecting := false
var _blocked_keys := {}
var _affected: Callable
var _sealed := false
var _retired := false
const Batch = preload("claim_batch.gd")
var anatomy: Callable
var conflict: Callable
var ticket: Callable
var _pending_interest := {}
var _cut := {}
var restored := {}
var _prior_wait := {}
var _prior_disputes := {}
var _legacy := false
var _expected_generation := 0
var _originals := {}

func prior(data: Dictionary,legacy: bool,point: Dictionary) -> void:
	_legacy = legacy
	_cut = point
	restored = data.get("selections",{}).duplicate(true)
	_prior_wait = data.get("waiting",{}).duplicate(true)
	_prior_disputes = data.get("disputes",{}).duplicate(true)
	_expected_generation = data.get("generation",0)
	_generation = _expected_generation

func disputes() -> Dictionary:
	var rows := {}
	for handle in _disputes:
		var row: Dictionary = _disputes[handle]
		rows[handle] = {"generation":row.generation,"interest":row.get("interest",{}).duplicate(true)}
	return rows

func subscriptions() -> Dictionary:
	var rows := {}
	for handle in _blocked_keys:
		var watch: Dictionary = _blocked_keys[handle].duplicate(true)
		watch.erase("callback")
		rows[handle] = watch
	return rows

func sequence() -> int:
	return _generation

func _conflicts(a: Dictionary, b: Dictionary, watch := {}) -> bool:
	if a.is_empty() or b.is_empty(): return false
	if mini(Batch.span_of(a)[1],Batch.span_of(b)[1])<=maxi(maxi(a.from,b.from),_cut.at): return false
	var request := a.duplicate()
	request.peer = b
	var measure: Dictionary = conflict.call(_cut,request)
	var overlap: bool = not measure.get("covered",false) or not measure.intervals.is_empty()
	if overlap and measure.get("next",-1)>_cut.at: watch.at = mini(watch.get("at",measure.next),measure.next)
	return overlap

func _active(handle: String, window: Dictionary) -> bool:
	var tags: Array = _waiting[handle].interest["keys"]
	for other in _leases:
		if other!=handle and _conflicts(window,_leases[other].get("window",{}),_waiting[handle].interest):
			tags.append(_key(["window",other,_leases[other].generation]))
	return not tags.any(func(tag):return tag.begins_with('["window",'))

func assigned(id: String, generation: int, owner: String) -> Dictionary:
	var row: Dictionary = _leases.get(_key([owner,id]),{})
	if row.get("generation")!=generation: return {}
	return row.get("hands",{}).duplicate(true)

func selections() -> Dictionary:
	var result := {}
	for handle in _leases:
		var row: Dictionary = _leases[handle]
		var saved: Dictionary = row.duplicate(true)
		saved.erase("units")
		saved.erase("owner")
		saved.erase("id")
		result[handle] = saved
	return result

func bind_movement(notify: Callable) -> void:
	_affected = notify

func retire() -> void:
	_sealed = true

func _interest(tags: Array, rule: Dictionary, previous := {}) -> Dictionary:
	var names := {}
	for k in tags:
		names[k] = true
		if _cut.is_empty(): continue
		var choices := Batch.combinations({k:{}},previous,rule,anatomy,_cut)
		for variant in choices: names.merge(variant.units)
	return {"keys":names.keys(),"window":rule.get("window",{})}

var _invalid_interest := false

func _observe(handle: String, id: String, tags: Array, callback := Callable()) -> void:
	var watch: Dictionary = _pending_interest.get(handle,_interest(tags,{})).duplicate()
	if _prior_wait.has(handle):
		watch = _prior_wait[handle]
		if watch.get("id")!=id or not watch.get("keys") is Array or not watch.get("window") is Dictionary or watch.has("at") and watch.at<=_cut.at:
			_invalid_interest = true
		elif not tags.all(func(tag):return tag in watch["keys"]): _invalid_interest = true
		_prior_wait.erase(handle)
	elif not _sealed and not _legacy and _expected_generation>0:
		_invalid_interest = true
	watch.id = id
	if callback.is_valid(): watch.callback = callback
	_blocked_keys[handle] = watch

func _interests(handle: String, keys: Array, id: String) -> void:
	_observe(handle,id,keys)

func listen_field(id: String, keys: Array, window: Dictionary, callback: Callable) -> bool:
	var handle := _key(["E3.interact",id])
	if not _sealed:
		if _prior_wait.get(handle,{}).get("window")!=window: return false
	elif not _pending_interest.has(handle):
		return false
	_observe(handle,id,units(keys).keys(),callback)
	return true

func listen(id: String, keys: Array, callback: Callable, owner: String) -> void:
	_observe(_key([owner,id]),id,units(keys).keys(),callback)

func observe_media(action: Dictionary, rule: Dictionary, callback: Callable, owner: String) -> void:
	var id: String = action.id
	listen(id,media_keys(action,rule),callback,owner)

func watch(id: String, keys: Array) -> void:
	_interests(_key(["movement",id]),units(keys).keys(),id)


static func _key(key: Array) -> String:
	return JSON.stringify(key)

static func units(keys: Array) -> Dictionary:
	return Batch.collect(keys)

static func media_keys(action: Dictionary, rule: Dictionary) -> Array:
	var keys := []
	if action.device: keys.append(["device",action.item])
	for name in rule.get("resources",{}).get(action.op,[])+action.get("resources",[]):
		keys.append([action.actor,name])
	return preload("../resources/action_methods.gd").demands(keys,rule)

func media(action: Dictionary, rule: Dictionary, eligible: Callable, receive: Callable, owner: String) -> String:
	return request(action.id,media_keys(action,rule),eligible,receive,{},owner)

func request(id: String, keys: Array, eligible: Callable, receive: Callable, cost: Dictionary, owner: String) -> String:
	return apply_for(id,keys,eligible,receive,cost,{},owner)

func apply_for(id: String, keys: Array, eligible: Callable, receive: Callable, cost: Dictionary, rule: Dictionary, owner: String) -> String:
	var handle := _key([owner,id])
	if _retired: return "obsolete"
	if _waiting.has(handle) or _disputes.has(handle): return "pending"
	_blocked_keys.erase(handle)
	var incoming := units(keys)
	var interest := _interest(incoming.keys(),rule,_leases.get(handle,{}))
	for contender in _disputes.keys():
		var prior: Dictionary = _disputes[contender]
		var existing: Dictionary = prior.get("interest",{"keys":prior.units.keys(),"window":{}})
		if existing["keys"].any(func(k):return k in interest["keys"]) or _conflicts(existing.window,interest.window):
			_waiting[contender] = prior
			_disputes.erase(contender)
	_generation += 1
	_waiting[handle] = {"handle":handle,"id":id,"owner":owner,"generation":_generation,
		"units":incoming,"rule":rule,"eligible":eligible,"receive":receive,"cost":cost}
	if not _collecting: request_round.call()
	return "pending"

func restore_dispute(id: String, keys: Array, eligible: Callable, receive: Callable, owner: String, cost: Dictionary) -> bool:
	var handle := _key([owner,id])
	if _sealed or _retired or _disputes.has(handle): return false
	var source: Dictionary = _prior_disputes.get(handle,{})
	if not _legacy and (source.get("generation",0)<=0 or source.generation>_expected_generation): return false
	if not _legacy:
		var interest: Dictionary = source.get("interest",{})
		if not interest.get("keys") is Array or interest.get("window")!={}: return false
		if interest.has("at") and interest.at<=_cut.at: return false
		if not units(keys).keys().all(func(tag):return tag in interest["keys"]): return false
	_prior_disputes.erase(handle)
	_disputes[handle] = {"handle":handle,"id":id,"owner":owner,"generation":source.get("generation",0),
		"units":units(keys),"eligible":eligible,"receive":receive,"cost":cost,"interest":source.get("interest",_interest(units(keys).keys(),{}))}
	return true

func _available(handle: String, units_needed: Dictionary, window := {}) -> bool:
	var ledger := {}
	for other in _leases:
		for tag in _leases[other].units:
			if units_needed.has(tag) and not Batch.account(ledger,tag,other,_leases[other].units[tag],Batch.span_of(_leases[other].window)): return false
	for tag in units_needed:
		if not Batch.account(ledger,tag,handle,units_needed[tag],Batch.span_of(window)): return false
	return true

func _select() -> void:
	var batch = Batch.new()
	batch.held = _leases
	var refs := {}
	var awaken := []
	for row in _waiting.values():
		row.erase("recollect")
		row.erase("previous")
		row.erase("choice")
		if not row.eligible.call() or not ticket.call(row): continue
		var handle: String = row.handle
		var rule: Dictionary = row.get("rule",{})
		row.window = rule.get("window",{})
		var held: Dictionary = _leases.get(handle,{})
		row.units = row.units.duplicate()
		for key in row.units.keys():
			if row.units[key].has("uses"): row.units.erase(key)
		if not row.window.is_empty() and not row.window.get("paths",{}).is_empty():
			var motion: Dictionary = row.window.duplicate()
			motion.allocation = true
			var plan: Dictionary = conflict.call(_cut,motion)
			if not plan.has("capacity"):
				row.interest = _interest(row.units.keys(),rule,held)
				if plan.get("next",-1)>_cut.at: row.interest.at = plan.next
				continue
			row.units.merge(plan.capacity)
		row.interest = _interest(row.units.keys(),rule,held)
		if not _active(handle,row.window): continue
		if row.units.values().any(func(unit):return unit.size<=0 or unit.size>unit.capacity): continue
		var possible := Batch.combinations(row.units,held,rule,anatomy,_cut)
		possible = possible.filter(func(way):return _available(handle,way.units,row.window))
		if possible.is_empty(): continue
		for way in possible: way.period = Batch.span_of(row.window)
		for watch_row in _blocked_keys.values():
			if not watch_row["keys"].any(func(k):return k in row.interest["keys"] and not held.get("units",{}).has(k)) and not _conflicts(row.window,watch_row.window): continue
			row.recollect = true
			awaken.append_array(watch_row["keys"])
		if row.has("recollect"): continue
		if not row.cost.is_empty(): refs[handle] = row.cost
		batch.options[handle] = possible
	var excluded: Dictionary = budgets.call(refs) if not refs.is_empty() else {}
	for handle in excluded: batch.options.erase(handle)
	var measured := []
	for handle in batch.options:
		for other in measured:
			var pair := {}
			if _conflicts(_waiting[handle].window,_waiting[other].window,pair):
				if pair.has("at"):
					for id in [handle,other]:
						var interest: Dictionary = _waiting[id].interest
						interest.at = mini(interest.get("at",pair.at),pair.at)
				batch.edges.get_or_add(handle,{})[other] = true
				batch.edges.get_or_add(other,{})[handle] = true
				var edge := _key(["contested",_waiting[handle].generation,_waiting[other].generation])
				_waiting[handle].interest["keys"].append(edge)
				_waiting[other].interest["keys"].append(edge)
		measured.append(handle)
	for handle in batch.options.keys():
		var adopt: Callable = _waiting[handle].get("rule",{}).get("adopt",Callable())
		if adopt.is_valid() and not adopt.call(): batch.options.erase(handle)
	var chosen: Dictionary = batch.select()
	for handle in _waiting:
		var row: Dictionary = _waiting[handle]
		if chosen.has(handle) or not row.has("interest"): continue
		for other in _leases.keys()+_waiting.keys():
			if other==handle: continue
			var peer: Dictionary = _waiting.get(other,_leases.get(other,{}))
			for tag in peer.units:
				if tag not in row.interest["keys"]: continue
				var deadline: int = peer.get("window",{}).get("to",-1)
				var sequence: Array = peer.units[tag].get("uses",[])
				if sequence.is_empty(): sequence = [["",0,deadline]]
				for interval in sequence:
					if interval[2]>_cut.at: row.interest.at = mini(row.interest.get("at",interval[2]),interval[2])
	for row in _waiting.values():
		row.granted = chosen.has(row.handle)
		if row.granted: row.choice = chosen[row.handle]
		_delivery.append(row)
	_waiting.clear()
	if not awaken.is_empty(): _wake(awaken)

func next_at() -> int:
	var first := -1
	for watch in _blocked_keys.values()+_disputes.values().map(func(row):return row.get("interest",{})):
		if watch.get("at",-1)>=0: first = watch.at if first<0 else mini(first,watch.at)
	return first

func collect_due(point: Dictionary) -> Dictionary:
	_cut = point
	_wake_window(point)
	return {}

func _wake_window(point: Dictionary) -> void:
	var tags := []
	for key in _disputes.keys():
		var pending: Dictionary = _disputes[key]
		var edge: int = pending.get("interest",{}).get("at",-1)
		if edge<0 or edge>point.at: continue
		_disputes.erase(key)
		_waiting[key] = pending
		request_round.call()
	for key in _blocked_keys:
		var row: Dictionary = _blocked_keys[key]
		if row.get("at",-1)<0 or row.at>point.at: continue
		tags.append(_key(["recheck",key]))
		row["keys"].append(tags.back())
	if not tags.is_empty(): _wake(tags)

func settle(_point: Dictionary, _serial: int) -> String:
	_cut = _point
	_wake_window(_point)
	_collecting = true
	if _delivery.is_empty(): _select()
	while not _delivery.is_empty():
		var row: Dictionary = _delivery.front()
		var handle: String = row.handle
		if row.granted and not row.has("previous"):
			row.previous = _leases.get(handle,{})
			_leases[handle] = {"owner":row.owner,"id":row.id,"generation":row.generation,"at":[_cut.seq,_cut.at],"passive":row.get("rule",{}).get("passive",""),
				"tickets":row.get("tickets",{}),"pickups":row.get("pickups",{}),"work":row.get("rule",{}).get("work",""),"step":row.get("rule",{}).get("step",-1),
				"units":row.choice.units,"hands":row.choice.hands,"window":row.window,"declared":row.units}
		if row.has("interest"): _pending_interest[handle] = row.interest
		var receipt: String = row.receive.call(row.granted,row.generation)
		if receipt not in ["accepted","returned","waiting"]:
			_collecting = false
			return "D2/receipt/"+receipt
		if receipt=="accepted" and row.owner=="E3.interact" and not row.get("previous",{}).is_empty():
			var next: Dictionary = _leases[handle]
			next.exchange = {"prior":row.previous,"acquired":next.units.duplicate(true)}
			next.units.merge(row.previous.units)
		elif receipt=="accepted" and not row.get("previous",{}).is_empty():
			var prior_units: Array = row.previous.declared.keys()+row.previous.units.keys()
			prior_units.append(_key(["window",handle,row.previous.generation]))
			_wake(prior_units.filter(func(k):return not row.units.has(k) and not row.choice.units.has(k)),row.previous.window)
		if receipt!="accepted" and row.granted:
			if row.previous.is_empty(): _leases.erase(handle)
			else: _leases[handle] = row.previous
			_wake(row.interest["keys"],row.window)
		if not row.granted and row.owner=="movement": _interests(handle,row.units.keys(),row.id)
		_pending_interest.erase(handle)
		if receipt=="waiting": _disputes[handle] = row
		else: _disputes.erase(handle)
		_delivery.pop_front()
		if row.has("recollect"): _wake(row.units.keys())
	_collecting = false
	if not _waiting.is_empty(): request_round.call()
	return ""

func _wake(keys: Array, window := {}) -> void:
	for handle in _blocked_keys.keys():
		var watch_row: Dictionary = _blocked_keys[handle]
		if keys.any(func(k):return k in watch_row["keys"]) or _conflicts(window,watch_row.window):
			_blocked_keys.erase(handle)
			if watch_row.has("callback"): watch_row.callback.call()
			elif _affected.is_valid(): _affected.call(watch_row.id)
			request_round.call(true)
	for handle in _disputes.keys():
		var row: Dictionary = _disputes[handle]
		var watch: Dictionary = row.get("interest",{"keys":row.units.keys(),"window":{}})
		if not keys.any(func(k):return k in watch["keys"]) and not _conflicts(window,watch.window): continue
		_disputes.erase(handle)
		_waiting[handle] = row
	if not _waiting.is_empty(): request_round.call()

func resolve_exchange(id: String, generation: int, accepted: bool, owner: String) -> void:
	var key := _key([owner,id])
	var held: Dictionary = _leases.get(key,{})
	if held.get("generation")!=generation or not held.has("exchange"): return
	var earlier: Dictionary = held.exchange.prior
	var total: Array = held.units.keys()
	if accepted:
		held.units = held.exchange.acquired
		held.erase("exchange")
	else: _leases[key] = earlier
	_wake(total.filter(func(k):return not _leases[key].units.has(k)),earlier.window if accepted else held.window)

func release(id: String, generation: int, owner: String) -> void:
	var handle := _key([owner,id])
	var lease: Dictionary = _leases.get(handle,{})
	if lease.get("generation")!=generation: return
	_leases.erase(handle)
	_relinquish(lease.units.keys()+lease.declared.keys()+[_key(["window",handle,generation])],lease.window)

func _relinquish(keys: Array, window := {}) -> void:
	_wake(keys,window)
	var freed := []
	for encoded in keys:
		if encoded=="space": continue
		var key: Array = JSON.parse_string(encoded)
		if key.size()==2 and key[1]=="move": freed.append(key[0])
	if not freed.is_empty() and movement_released.is_valid(): movement_released.call(freed)

func current_generation(id: String, owner: String, previous: int) -> bool:
	return _leases.get(_key([owner,id]),{}).get("generation",0)==previous

func lease_ticket(id: String, generation: int, owner: String, tool: String) -> Dictionary:
	var h := _key([owner,id])
	var row: Dictionary = _leases.get(h,{})
	if row.get("generation")!=generation or not row.declared.has(_key(["device",tool])): return {}
	return {"token":row.tickets.get(tool,""),"work":row.work,"step":row.step,"pickup":row.get("pickups",{}).get(tool)}

func cancel_attempt(id: String, attempt: String, owner: String) -> void:
	var h := _key([owner,id])
	for rows in [_waiting,_disputes]:
		if rows.get(h,{}).get("cost",{}).get("attempt")==attempt: cancel(id,owner)

func cancel(id: String, owner: String) -> void:
	var handle := _key([owner,id])
	var watch_row: Dictionary = _blocked_keys.get(handle,{})
	_blocked_keys.erase(handle)
	if not watch_row.is_empty(): _wake(watch_row["keys"],watch_row.window)
	for table in [_waiting,_disputes]:
		if table.has(handle):
			var row: Dictionary = table[handle]
			table.erase(handle)
			_wake(row.get("interest",{}).get("keys",row.units.keys()),row.get("window",{}))

func busy(actor: String, name: String, except := "") -> bool:
	var key := _key([actor,name])
	for row in _leases.values():
		if (row.id!=except or row.owner!="movement") and row.declared.has(key): return true
	return false

static func _resolve(demands: Dictionary, hands: Dictionary) -> Dictionary:
	var result := demands.duplicate(true)
	for tag in hands:
		if not demands.has(tag): continue
		var key: Array = JSON.parse_string(tag)
		if key[1]!="move": result.erase(tag)
		for zone in hands[tag]: result[_key(["part",key[0],zone])] = {"capacity":1,"size":1}
	return result

func recover(id: String, keys: Array, generation: int, owner: String, envelope := {}) -> bool:
	return _recover(id,units(keys),generation,owner,envelope)

func subscribed(id: String, owner: String) -> bool:
	return _prior_wait.has(_key([owner,id]))

var original_ticket: Callable

func recover_window(id: String, keys: Array, generation: int, rule: Dictionary, owner: String) -> bool:
	var handle := _key([owner,id])
	if not _recover(id,units(keys),generation,owner,rule.window): return false
	var lease: Dictionary = _originals[handle]
	if _legacy:
		lease.passive = rule.get("passive","")
		lease.work = rule.get("work","")
		lease.step = rule.get("step",-1)
		if rule.has("origin"): lease.at = [rule.origin.seq,rule.origin.at]
	elif rule.has("origin") and lease.at[1]!=rule.origin.at: return false
	elif lease.passive!=rule.get("passive",""): return false
	elif lease.work!=rule.get("work","") or lease.step!=rule.get("step",-1): return false
	elif lease.window!=rule.window: return false
	elif rule.has("operator") and not original_ticket.call(lease,rule): return false
	return true

func recover_field(id: String, row: Dictionary, keys: Array, window: Dictionary) -> bool:
	var spec: Dictionary = restored.get(_key(["E3.interact",id]),{})
	if spec.get("hands")!=row.hands or spec.get("work")!=id or spec.step!=row.index: return false
	if spec.window!=window or spec.at[1]!=row.at or spec.at[0]>row.basis[0]: return false
	return _recover(id,units(keys),row.lease,"E3.interact",{})

func _recover(id: String, demands: Dictionary, generation: int, owner: String, envelope: Dictionary) -> bool:
	var handle := _key([owner,id])
	if _sealed or _retired or generation<=0 or _originals.has(handle): return false
	var record: Dictionary = restored.get(handle,{})
	if _legacy:
		record = {"generation":generation,"window":envelope,"at":[_cut.seq,_cut.at],"work":"","step":-1,"passive":"",
			"hands":{},"declared":demands,"tickets":{},"pickups":{}}
	elif record.get("generation")!=generation or not record.has_all(["window","hands","at","declared","tickets","work","step"]) or record.has("exchange"): return false
	elif generation>_expected_generation or record.at[0]>_cut.seq or record.at[1]>_cut.at: return false
	var original: Dictionary = record.declared.duplicate(true)
	for k in original.keys():
		if original[k].has("uses"): original.erase(k)
	if demands!=record.declared and demands!=original: return false
	record.id = id
	record.owner = owner
	_originals[handle] = record
	restored.erase(handle)
	return true

# Rebuild a single set of already held claims. No grant, receipt callback,
# tool redemption or turn of the live allocator occurs on a candidate.
func _restore_space(row: Dictionary, instant: Dictionary, peers: Array, original: Callable) -> bool:
	var saved := {}
	for tag in row.declared:
		if row.declared[tag].has("uses"): saved[tag] = row.declared[tag]
	var span: Dictionary = row.window
	if span.is_empty(): return saved.is_empty()
	var required := {}
	if not span.get("paths",{}).is_empty():
		var request := span.duplicate()
		request.allocation = true
		var answer: Dictionary = original.call(instant,request)
		if not answer.has("capacity"): return false
		required = answer.capacity
	if _legacy: row.declared.merge(required)
	elif saved!=required: return false
	for other in peers:
		var overlap: int = maxi(instant.at,other.at[1])
		if mini(Batch.span_of(span)[1],Batch.span_of(other.window)[1])<=maxi(overlap,maxi(span.from,other.window.from)): continue
		var later := {"run":instant.run,"seq":maxi(instant.seq,other.at[0]),"at":overlap}
		var pair := span.duplicate()
		pair.peer = other.window
		if not original.call(later,pair).get("clear",false): return false
	peers.append(row)
	return true

func finish_recovery(original: Callable) -> String:
	if _invalid_interest: return "invalid_subscription"
	var peers := []
	if not restored.is_empty(): return "orphan_lease"
	if not _prior_wait.is_empty() or not _prior_disputes.is_empty(): return "orphan_subscription"
	if _legacy:
		for held in _originals.values(): _generation = maxi(_generation,held.generation)
		for pending in _disputes.values():
			_generation += 1
			pending.generation = _generation
	var batch = Batch.new()
	var seen := {}
	for pending in _disputes.values():
		if seen.has(pending.generation): return "duplicate_dispute"
		seen[pending.generation] = true
	for handle in _originals:
		var row: Dictionary = _originals[handle]
		if seen.has(row.generation): return "duplicate_generation"
		seen[row.generation] = true
		var instant := {"run":_cut.run,"at":row.at[1],"seq":row.at[0]}
		if not _restore_space(row,instant,peers,original): return "unproven_window/"+row.owner
		var possible := Batch.combinations(row.declared,row,{"passive":row.get("passive","")},anatomy,instant)
		if not _legacy: possible = possible.filter(func(way):return way.hands==row.hands)
		if possible.is_empty(): return "unproven_parts/"+row.owner
		for way in possible: way.period = Batch.span_of(row.window)
		batch.options[handle] = possible
		_generation = maxi(_generation,row.generation)
	var chosen: Dictionary = batch.select()
	if chosen.size()!=_originals.size(): return "conflicting_claims"
	for handle in _originals:
		var row: Dictionary = _originals[handle]
		if _legacy and batch.options[handle].size()>1:
			var variant = Batch.new()
			var options: Dictionary = batch.options.duplicate()
			options[handle] = options[handle].filter(func(way):return way.hands!=chosen[handle].hands)
			variant.options = options
			if variant.select().size()==options.size(): return "ambiguous_parts/"+row.owner
		row.hands = chosen[handle].hands
		row.units = chosen[handle].units
		_leases[handle] = row
	_originals.clear()
	return ""

func capture(owner: String) -> Dictionary:
	var selected := {}
	for row in _leases.values():
		if row.owner==owner: selected[row.id] = {"generation":row.generation,"units":row.declared.duplicate(true)}
	return selected

func restore(saved: Dictionary, actions: Dictionary, channels: Dictionary, owner: String) -> bool:
	if saved.size()!=actions.size(): return false
	for action in actions.values():
		var keys := media_keys(action,channels[action.channel])
		var lease: Dictionary = saved.get(action.id,{})
		if lease.get("units")!=units(keys) or lease.get("generation")!=action.get("lease"): return false
		var origin := {"seq":action.seq,"at":action.start}
		if not recover_window(action.id,keys,action.lease,{"origin":origin,"window":{}},owner): return false
		var actual: Array = _originals[_key([owner,action.id])].at
		if actual[1]!=action.start or actual[0]<action.seq or action.due<=_cut.at: return false
	return true

func close() -> void:
	_retired = true
	_blocked_keys.clear()
	_affected = Callable()
	_leases.clear()
	_waiting.clear()
	_disputes.clear()
	_delivery.clear()
	request_round = Callable()
	budgets = Callable()
	movement_released = Callable()

# A completed exchange can relinquish part of a lease. Acquiring any new
# resource always requires an ordinary batch, including when an actor changes.
func narrow(id: String, generation: int, keys: Array, owner: String) -> bool:
	var handle := _key([owner,id])
	var lease: Dictionary = _leases.get(handle,{})
	if lease.get("generation")!=generation: return false
	var retained := units(keys)
	for tag in lease.declared:
		if lease.declared[tag].has("uses"): retained[tag] = lease.declared[tag]
	for key in retained:
		if lease.declared.get(key)!=retained[key]: return false
	var actual := _resolve(retained,lease.hands)
	var freed: Array = lease.units.keys().filter(func(k):return not actual.has(k))
	freed.append_array(lease.declared.keys().filter(func(k):return not retained.has(k)))
	for tag in lease.hands.keys():
		if not retained.has(tag): lease.hands.erase(tag)
	for tool in lease.tickets.keys():
		if not retained.has(_key(["device",tool])):
			lease.tickets.erase(tool)
			lease.pickups.erase(tool)
	lease.declared = retained
	lease.units = actual
	if not freed.is_empty(): _relinquish(freed)
	return true

func freed(id: String) -> void:
	_wake([_key(["device",id]),_key(["reservation",id])])

func stationary(id: String, generation: int, owner: String) -> void:
	var lease: Dictionary = _leases.get(_key([owner,id]),{})
	if lease.get("generation")!=generation: return
	var old: Dictionary = lease.window
	var tags := [_key(["window",_key([owner,id]),generation])]
	for tag in lease.units.keys():
		if not lease.units[tag].has("uses"): continue
		lease.units.erase(tag)
		lease.declared.erase(tag)
		tags.append(tag)
	lease.window = {}
	_wake(tags,old)

func retained(id: String,generation: int,keys: Array,owner: String) -> bool:
	var lease: Dictionary = _leases.get(_key([owner,id]),{})
	return not _retired and lease.get("generation") == generation and lease.declared==units(keys)
