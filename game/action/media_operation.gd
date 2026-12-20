extends RefCounted
## E3. Timed actions and physical handoff. D2 owns access to body and tool slots.
var resources
var device = preload("../equipment/communication_device.gd").new()
var view = preload("../world/communication_view.gd").new()
var active := {}
var reading := {}
var completed := {}

func _init(reader, slots, equipment, appointments, register: Callable) -> void:
	view.reader = reader
	resources = slots
	device.owner = equipment
	device.directory = appointments
	register.call(recognition)

func close() -> void:
	view.reader = null
	device.owner = null
	device.directory = null
	resources = null

func begin(id: String, actor: String, channel: String, rule: Dictionary, op: String, cut: Dictionary, manual: bool) -> Dictionary:
	if resources == null:
		return {"status":"obsolete"}
	if manual and not view.operating(actor,op):
		return {"status":"interrupted"}
	var action: Dictionary = device.available(actor,channel,rule,op,cut.at)
	if action.is_empty():
		return {"status":"unavailable"}
	action.merge({"id":id,"actor":actor,"term":device.directory.active(actor,cut.at).term,
		"channel":channel,"op":op,"start":cut.at,"seq":cut.seq,"due":cut.at + action.duration,"manual":manual})
	if not resources.reserve(action,rule):
		return {"status":"busy"}
	active[id] = action
	return {"status":"started","action":action}

func eligible(action: Dictionary, rule: Dictionary, now: int) -> bool:
	if device.directory.active(action.actor,now).get("term") != action.term:
		return false
	if action.manual and not view.operating(action.actor,action.op):
		return false
	var current: Dictionary = device.available(action.actor,action.channel,rule,action.op,now)
	return current.get("subject") == action.subject and current.get("host") == action.get("host")

func contribute(draft, action: Dictionary, rule: Dictionary, at: int) -> bool:
	if at != action.due or not eligible(action,rule,at):
		return false
	if action.has("handover"):
		var reach: Dictionary = view.link(rule,action.actor,action.handover)
		if reach.is_empty() or not view.operating(action.handover,"receive"):
			return false
	if not device.contribute(draft,action,draft.point,at):
		return false
	if action.has("effect"):
		view.stimulus(draft,rule.effects[action.effect],action,at)
	return true

func finish(id: String) -> void:
	resources.release(id)
	active.erase(id)

func display(token: String, action: Dictionary, span: Dictionary, effect: Array) -> void:
	var ticket := {"id":token,"actor":action.actor,"term":action.term,"op":action.id,
		"from":action.start,"to":action.due,"effect":effect,"span":span.duplicate(true)}
	reading[token] = ticket
	recognition.register(ticket)

var recognition = preload("../perception/recognition.gd").new()

func collect() -> Array:
	for id in reading.keys():
		var page: Dictionary = recognition.take(reading[id])
		if page.is_empty():
			continue
		completed[id] = page.duplicate(true)
		recognition.confirm(reading[id])
		reading.erase(id)
	return completed.values()

func capture() -> Dictionary:
	return {"actions":active,"resources":resources.capture(active),"reading":reading,
		"completed":completed,"recognition":recognition.capture()}

func restore(saved: Dictionary) -> bool:
	for field in ["actions","resources","reading","completed","recognition"]:
		if not saved.get(field) is Dictionary:
			return false
	active = saved.actions
	reading = saved.reading
	completed = saved.completed
	if not resources.restore(saved.resources,active):
		return false
	return recognition.restore(saved.recognition,reading)
