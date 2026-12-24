extends RefCounted
## P7. Enabling a sensor creates a clock, never a live surveillance grant.
## Records stay with the original until B1 completes a physical acquisition.
const Rules = preload("capabilities.gd")
var _owner: WeakRef
var _sample: Callable
var _clocks := {}
var _buffers := {}
var _binding: Callable
var _delivery: Callable

func install(gear, geometry: Callable) -> void:
	_owner = weakref(gear)
	_sample = geometry

# Binding makes historical checks available before the first restore.
# No subscription is required for the instrument to measure or retain.
func connect_receiver(receiver: Callable) -> bool:
	if not receiver.is_valid() or not _binding.is_null():
		return false
	var source: Dictionary = receiver.call(take,recognizes)
	var offer: Callable = source.get("offer",Callable())
	var status: Callable = source.get("binding",Callable())
	if not offer.is_valid() or not status.is_valid():
		return false
	_delivery = offer
	_binding = status
	return true

func close() -> void:
	_delivery = Callable()
	_binding = Callable()
	_sample = Callable()
	_owner = null

func start(id: String, row: Dictionary, at: int) -> void:
	var rule: Dictionary = _owner.get_ref().definition(row.model)
	for name in rule.get("sensors",{}):
		var spec: Dictionary = rule.sensors[name]
		var key := JSON.stringify([id,name])
		_clocks[key] = {"id":id,"name":name,"next":at+spec.period,"serial":0,"period":spec.period}
		_buffers[key] = {"items":[],"bytes":0,"missed":0}

func stop_absent(rows: Dictionary) -> void:
	for key in _clocks:
		if rows.has(_clocks[key].id): continue
		_clocks[key].next = -1
		var buffer: Dictionary = _buffers[key]
		while not buffer.items.is_empty(): _drop(buffer,true)

func next_at() -> int:
	var at := -1
	for clock in _clocks.values():
		if clock.next<0: continue
		at = clock.next if at<0 else mini(at,clock.next)
	return at

func _read(id: String, row: Dictionary, spec: Dictionary, point: Dictionary):
	var service = _owner.get_ref()
	match spec.measure:
		"position":
			var position: Dictionary = service.facts.position(id,point)
			if position.status=="ok":
				return position.pose.point.snapped(Vector3.ONE*spec.precision)
		"stock":
			return snappedf(row.stock,spec.precision)
		"load":
			var total := 0.0
			for force in row.service.pressure.values():
				if force.get("medium","pressure")=="pressure": total += force.load
			return snappedf(total,spec.precision)
		"function":
			return row.functions.get(spec.get("observed",""))
		"count":
			var from: Dictionary = service.facts.position(id,point)
			if from.status=="ok":
				var sample: Dictionary = _sample.call(id,point,from.pose,spec)
				if sample.has("value"):
					return maxi(0,roundi(snappedf(sample.value,spec.precision)))
	return null

func measure(rows: Dictionary, cut: Dictionary) -> Dictionary:
	var result := {}
	for key in _clocks:
		var clock: Dictionary = _clocks[key]
		if clock.next<0 or clock.next>cut.at:
			continue
		if clock.next!=cut.at or not rows.has(clock.id):
			return {"error":"sensor_boundary"}
		var item: Dictionary = rows[clock.id]
		var rule: Dictionary = _owner.get_ref().definition(item.model)
		var spec: Dictionary = rule.sensors[clock.name]
		var fn: Dictionary = rule.functions[spec.function]
		var input := {"key":key,"at":cut.at,"version":clock.serial+1}
		if Rules.active(item,spec.function,fn) and item.stock>=fn.get("cost",0):
			var value = _read(clock.id,item,spec,cut)
			if value==null:
				return {"error":"missing_sensor_basis"}
			Rules.draw(item,fn.get("cost",0))
			var sub: Dictionary = item.service.get("subscriptions",{}).get(clock.name,{})
			input.merge({"item":clock.id,"epoch":item.service.epoch,"subscription":sub.get("id",""),
				"actor":sub.get("actor",""),"term":sub.get("term",0),"field":spec.field,
				"unit":spec.unit,"precision":spec.precision,"range":spec.get("range",0),"error":spec.get("error",spec.precision*0.5),"until":cut.at+spec.ttl,
				"bytes":spec.bytes,"value":value,"retained":spec.get("retain",false)})
		item.service.get_or_add("sampled",{})[clock.name] = input.version
		result.get_or_add(clock.id,[]).append(input)
	return result

func _drop(buffer: Dictionary, missed: bool) -> void:
	var sample: Dictionary = buffer.items.pop_front()
	buffer.bytes -= sample.bytes
	if missed:
		buffer.missed += 1

func confirm(id: String, items: Array, result: Dictionary) -> void:
	for sample in items:
		var clock: Dictionary = _clocks[sample.key]
		clock.next += clock.period
		clock.serial = sample.version
		var buffer: Dictionary = _buffers[sample.key]
		if not sample.has("value"):
			buffer.missed += 1
			continue
		var service = _owner.get_ref()
		var row: Dictionary = service.row(id,service.facts.cursor())
		var rule: Dictionary = service.definition(row.model)
		var capacity: int = rule.sensors[clock.name].get("buffer_bytes",0)
		var entry: Dictionary = sample.duplicate(true)
		entry.effect = result.effect
		entry.retained = entry.retained and capacity>=entry.bytes
		while not buffer.items.is_empty() and (not entry.retained or buffer.bytes+entry.bytes>capacity):
			_drop(buffer,true)
		entry.gap = buffer.missed
		buffer.items.append(entry)
		buffer.bytes += entry.bytes

func publish() -> String:
	var owner = _owner.get_ref()
	var cut: Dictionary = owner.facts.cursor()
	for key in _buffers:
		var buffer: Dictionary = _buffers[key]
		while not buffer.items.is_empty():
			var sample: Dictionary = buffer.items.front()
			var row: Dictionary = owner.row(sample.item,cut)
			if sample.until<=cut.at or (not sample.retained and sample.at!=cut.at) or row.is_empty() or row.service.scrap:
				_drop(buffer,true)
				continue
			if sample.epoch!=row.service.epoch:
				_drop(buffer,true)
				continue
			if sample.subscription=="" or _binding.is_null():
				break
			var status: String = _binding.call(sample)
			if status=="revoked":
				_drop(buffer,true)
				continue
			if status=="ready" and _delivery.call(sample.duplicate(true))=="invalid":
				return "E5/invalid_sensor_delivery"
			break
	return ""

func take(key: String, serial: int, item: String, at: int, endpoint: Dictionary) -> Dictionary:
	if _binding.is_null(): return {}
	var buffer: Dictionary = _buffers.get(key,{})
	if buffer.get("items",[]).is_empty():
		return {}
	var entry: Dictionary = buffer.items.front()
	var owner = _owner.get_ref()
	var actual: Dictionary = owner.row(item,owner.facts.cursor())
	if actual.is_empty() or actual.service.epoch!=entry.epoch or actual.service.scrap or (not entry.retained and entry.at!=at):
		return {}
	if entry.version!=serial or entry.item!=item or entry.until<=at:
		return {}
	# A reservation proves origin, not delivery. Leave the buffer intact on refusal.
	if _binding.call(entry,endpoint)!="ready":
		return {}
	var sample := entry.duplicate(true)
	sample.gap = buffer.missed
	buffer.missed = 0
	_drop(buffer,false)
	return sample

# A retained reading may already have expired or been displaced from the
# buffer. Check its origin without consuming it or measuring the world again.
func recognizes(ticket: Dictionary, row: Dictionary, field: String, action: Dictionary) -> bool:
	if _binding.is_null(): return false
	var gear = _owner.get_ref()
	var effect = ticket.get("effect")
	if gear == null or not effect is Array or effect.size()!=2 or not effect[0] is int or effect[0] > action.seq:
		return false
	var clock: Dictionary = _clocks.get(ticket.get("key"),{})
	if clock.is_empty() or ticket.get("item") != clock.id:
		return false
	var sample: Dictionary = gear.facts.measurement(clock.id,effect,ticket.key)
	if sample.is_empty() or sample.version != ticket.get("version") or sample.field != field or sample.subscription != row.id or sample.actor != row.actor or sample.term != row.term:
		return false
	if sample.at > action.start or sample.until <= action.start or sample.at < row.get("since",0):
		return false
	var cut := {"run":gear.facts.cursor().run,"at":action.start,"seq":action.seq}
	var device: Dictionary = gear.row(clock.id,cut)
	if device.is_empty() or sample.epoch != device.service.epoch:
		return false
	var source: Dictionary = row.get("instruments",{}).get(field,{})
	if source.is_empty():
		source = action
	if source.get("item") != sample.item or source.get("epoch") != sample.epoch:
		return false
	var spec: Dictionary = gear.definition(device.model).sensors[clock.name]
	var retained: bool = sample.retained and spec.get("buffer_bytes",0)>=sample.bytes
	if ticket.get("retained") != retained:
		return false
	if retained:
		return not ticket.has("instant")
	var instant = ticket.get("instant")
	if sample.at != action.start or not instant is Dictionary or instant.size() != 8 or not instant.get("gap") is int or instant.gap < 0:
		return false
	for name in ["at","value","unit","precision","error","version"]:
		if instant.get(name) != sample[name]:
			return false
	return instant.get("expires") == sample.until

func capture() -> Dictionary:
	return {"clocks":_clocks.duplicate(true),"buffers":_buffers.duplicate(true)}

func restore(data: Dictionary) -> bool:
	if data.get("clocks",{}).size()!=_clocks.size() or data.get("buffers",{}).size()!=_buffers.size():
		return false
	var gear = _owner.get_ref()
	var cut: Dictionary = gear.facts.cursor()
	for key in _clocks:
		var row: Dictionary = data.clocks.get(key,{})
		var buffer: Dictionary = data.buffers.get(key,{})
		if row.get("name")!=_clocks[key].name or row.get("id")!=_clocks[key].id or row.get("period")!=_clocks[key].period or not buffer.get("items") is Array:
			return false
		var last: Dictionary = gear.facts.last_present(row.id,["service","model"])
		if last.status!="present": return false
		if last.has("departure"):
			if row.get("next")!=-1 or not buffer.items.is_empty(): return false
		elif row.get("next",-1)<cut.at: return false
		var current: Dictionary = last.facts
		if row.serial!=current.service.get("sampled",{}).get(row.name,0):
			return false
		var used := 0
		var prior := 0
		for sample in buffer.items:
			if not sample is Dictionary or not sample.get("effect") is Array or sample.get("key")!=key or sample.get("item")!=row.id:
				return false
			var measured: Dictionary = gear.facts.measurement(row.id,sample.effect,key)
			if measured.is_empty() or measured.version<=prior or measured.version>row.serial or measured.at>cut.at:
				return false
			var spec: Dictionary = gear.definition(current.model).sensors[row.name]
			measured.retained = measured.retained and spec.get("buffer_bytes",0)>=measured.bytes
			for name in measured:
				if sample.get(name)!=measured[name]:
					return false
			prior = sample.version
			used += sample.bytes
		if used!=buffer.bytes:
			return false
	_clocks = data.clocks.duplicate(true)
	_buffers = data.buffers.duplicate(true)
	return true
