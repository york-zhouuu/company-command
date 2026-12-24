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

func bind_movement(notify: Callable) -> void:
	_affected = notify

func retire() -> void:
	_sealed = true

func _interests(handle: String, keys: Array, id: String) -> void:
	_blocked_keys[handle] = {"id":id,"keys":keys}

func listen(id: String, keys: Array, callback: Callable, owner: String) -> void:
	_blocked_keys[_key([owner,id])] = {"id":id,"keys":units(keys).keys(),"callback":callback}

func observe_media(action: Dictionary, rule: Dictionary, callback: Callable, owner: String) -> void:
	var id: String = action.id
	_blocked_keys[_key([owner,id])] = {"id":id,"keys":units(media_keys(action,rule)).keys(),"callback":callback}

func watch(id: String, keys: Array) -> void:
	_interests(_key(["movement",id]),units(keys).keys(),id)


static func _key(key: Array) -> String:
	return JSON.stringify(key)

static func units(keys: Array) -> Dictionary:
	var result := {}
	for key in keys:
		var item: Dictionary = key if key is Dictionary else {"key":key}
		var tag := _key(item.key)
		var value := {"size":item.get("size",1),"capacity":item.get("capacity",1)}
		if item.has("group"): value.group = item.group
		result[tag] = value
	return result

static func media_keys(action: Dictionary, rule: Dictionary) -> Array:
	var keys := []
	if action.device: keys.append(["device",action.item])
	for name in rule.get("resources",{}).get(action.op,[])+action.get("resources",[]):
		keys.append([action.actor,name])
	return preload("../resources/action_methods.gd").demands(keys,rule)

func media(action: Dictionary, rule: Dictionary, eligible: Callable, receive: Callable, owner: String) -> String:
	return request(action.id,media_keys(action,rule),eligible,receive,{},owner)

func request(id: String, keys: Array, eligible: Callable, receive: Callable, cost: Dictionary, owner: String) -> String:
	var handle := _key([owner,id])
	if _retired: return "obsolete"
	if _waiting.has(handle) or _disputes.has(handle): return "pending"
	_blocked_keys.erase(handle)
	var incoming := units(keys)
	for contender in _disputes.keys():
		var prior: Dictionary = _disputes[contender]
		if prior.units.keys().any(func(k):return incoming.has(k)):
			_waiting[contender] = prior
			_disputes.erase(contender)
	_generation += 1
	_waiting[handle] = {"handle":handle,"id":id,"owner":owner,"generation":_generation,
		"units":incoming,"eligible":eligible,"receive":receive,"cost":cost}
	if not _collecting: request_round.call()
	return "pending"

func restore_dispute(id: String, keys: Array, eligible: Callable, receive: Callable, owner: String, cost: Dictionary) -> bool:
	var handle := _key([owner,id])
	if _sealed or _retired or _disputes.has(handle): return false
	_generation += 1
	_disputes[handle] = {"handle":handle,"id":id,"owner":owner,"generation":_generation,
		"units":units(keys),"eligible":eligible,"receive":receive,"cost":cost}
	return true

func _available(handle: String, units_needed: Dictionary) -> bool:
	for key in units_needed:
		var amount: int = units_needed[key].size
		var capacity: int = units_needed[key].capacity
		for other in _leases:
			if other==handle: continue
			var held: Dictionary = _leases[other].units.get(key,{})
			if not held.is_empty():
				if held.get("group")!=units_needed[key].get("group"): return false
				amount += held.size
				capacity = mini(capacity,held.capacity)
		if amount<=0 or amount>capacity: return false
	return true

func _select() -> void:
	var qualified := {}
	var refs := {}
	for row in _waiting.values():
		if not row.eligible.call() or not _available(row.handle,row.units): continue
		if not row.cost.is_empty(): refs[row.handle] = row.cost
		qualified[row.handle] = row
	# Nobody may bypass an existing unresolved contender just by arriving
	# later. Recollect its live decision and costs in the next closed batch.
	var awaken := []
	for watch_row in _blocked_keys.values():
		for handle in qualified.keys():
			var units_used: Dictionary = qualified[handle].units
			var held: Dictionary = _leases.get(handle,{}).get("units",{})
			if not watch_row["keys"].any(func(k): return units_used.has(k) and units_used[k].size>held.get(k,{}).get("size",0)): continue
			qualified.erase(handle)
			refs.erase(handle)
			_waiting[handle].recollect = true
			awaken.append_array(watch_row["keys"])
	var excluded: Dictionary = budgets.call(refs) if not refs.is_empty() else {}
	var totals := {}
	for handle in qualified.keys():
		if excluded.has(handle):
			qualified.erase(handle)
			continue
		var row: Dictionary = qualified[handle]
		for key in row.units:
			var qty: Dictionary = row.units[key]
			var count: Dictionary = totals.get_or_add(key,{"size":0,"capacity":qty.capacity,"group":qty.get("group")})
			if count.group!=qty.get("group"): count.capacity = 0
			# A continuing holder competes only for the additional quantity.
			var prior: int = _leases.get(handle,{}).get("units",{}).get(key,{}).get("size",0)
			count.size += maxi(0,qty.size-prior)
			count.capacity = mini(count.capacity,qty.capacity)
	for lease in _leases.values():
		for key in lease.units:
			if not totals.has(key): continue
			totals[key].size += lease.units[key].size
			totals[key].capacity = mini(totals[key].capacity,lease.units[key].capacity)
	for row in _waiting.values():
		row.granted = qualified.has(row.handle)
		if row.granted:
			for key in row.units:
				var value: Dictionary = totals[key]
				if value.size>value.capacity:
					row.granted = false
					break
		_delivery.append(row)
	_waiting.clear()
	if not awaken.is_empty(): _wake(awaken)

func settle(_point: Dictionary, _serial: int) -> String:
	_collecting = true
	if _delivery.is_empty(): _select()
	while not _delivery.is_empty():
		var row: Dictionary = _delivery.front()
		var handle: String = row.handle
		if row.granted and not row.has("previous"):
			row.previous = _leases.get(handle,{})
			_leases[handle] = {"owner":row.owner,"id":row.id,"generation":row.generation,"units":row.units}
		var receipt: String = row.receive.call(row.granted,row.generation)
		if receipt not in ["accepted","returned","waiting"]:
			_collecting = false
			return "D2/receipt/"+receipt
		if receipt=="accepted" and not row.get("previous",{}).is_empty():
			var prior_units: Dictionary = row.previous.units
			_wake(prior_units.keys().filter(func(k):return not row.units.has(k)))
		if receipt!="accepted" and row.granted:
			if row.previous.is_empty(): _leases.erase(handle)
			else: _leases[handle] = row.previous
			_wake(row.units.keys())
		if not row.granted and row.owner=="movement": _interests(handle,row.units.keys(),row.id)
		if receipt=="waiting": _disputes[handle] = row
		else: _disputes.erase(handle)
		_delivery.pop_front()
		if row.has("recollect"): _wake(row.units.keys())
	_collecting = false
	if not _waiting.is_empty(): request_round.call()
	return ""

func _wake(keys: Array) -> void:
	for handle in _blocked_keys.keys():
		var watch_row: Dictionary = _blocked_keys[handle]
		if keys.any(func(k):return k in watch_row["keys"]):
			_blocked_keys.erase(handle)
			if watch_row.has("callback"): watch_row.callback.call()
			elif _affected.is_valid(): _affected.call(watch_row.id)
			request_round.call(true)
	for handle in _disputes.keys():
		var row: Dictionary = _disputes[handle]
		if not keys.any(func(k):return row.units.has(k)): continue
		_disputes.erase(handle)
		_waiting[handle] = row
	if not _waiting.is_empty(): request_round.call()

func release(id: String, generation: int, owner: String) -> void:
	var handle := _key([owner,id])
	var lease: Dictionary = _leases.get(handle,{})
	if lease.get("generation")!=generation: return
	_leases.erase(handle)
	_relinquish(lease.units.keys())

func _relinquish(keys: Array) -> void:
	_wake(keys)
	var freed := []
	for encoded in keys:
		var key: Array = JSON.parse_string(encoded)
		if key.size()==2 and key[1]=="move": freed.append(key[0])
	if not freed.is_empty() and movement_released.is_valid(): movement_released.call(freed)

func cancel(id: String, owner: String) -> void:
	var handle := _key([owner,id])
	var watch_row: Dictionary = _blocked_keys.get(handle,{})
	_blocked_keys.erase(handle)
	if not watch_row.is_empty(): _wake(watch_row["keys"])
	for table in [_waiting,_disputes]:
		if table.has(handle):
			var keys: Array = table[handle].units.keys()
			table.erase(handle)
			_wake(keys)

func busy(actor: String, name: String, except := "") -> bool:
	var key := _key([actor,name])
	for row in _leases.values():
		if (row.id!=except or row.owner!="movement") and row.units.has(key): return true
	return false

func recover(id: String, keys: Array, generation: int, owner: String) -> bool:
	var handle := _key([owner,id])
	var demands := units(keys)
	if _sealed or _retired or generation<=0 or _leases.has(handle) or not _available(handle,demands): return false
	_generation = maxi(_generation,generation)
	_leases[handle] = {"owner":owner,"id":id,"generation":generation,"units":demands}
	return true

func capture(owner: String) -> Dictionary:
	var selected := {}
	for row in _leases.values():
		if row.owner==owner: selected[row.id] = {"generation":row.generation,"units":row.units.duplicate(true)}
	return selected

func restore(saved: Dictionary, actions: Dictionary, channels: Dictionary, owner: String) -> bool:
	if saved.size()!=actions.size(): return false
	for action in actions.values():
		var keys := media_keys(action,channels[action.channel])
		var lease: Dictionary = saved.get(action.id,{})
		if lease.get("units")!=units(keys) or lease.get("generation")!=action.get("lease"): return false
		if not recover(action.id,keys,action.lease,owner): return false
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
	for key in retained:
		if lease.units.get(key)!=retained[key]: return false
	var freed := lease.units.keys().filter(func(k):return not retained.has(k))
	lease.units = retained
	if not freed.is_empty(): _relinquish(freed)
	return true

func retained(id: String,generation: int,keys: Array,owner: String) -> bool:
	var lease: Dictionary = _leases.get(_key([owner,id]),{})
	return not _retired and lease.get("generation") == generation and lease.units==units(keys)
