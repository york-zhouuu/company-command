extends RefCounted
## E3. Timed actions and physical handoff. D2 owns access to body and tool slots.
var resources
var device
var view = preload("../world/communication_view.gd").new()
var active := {}
var reading := {}

func _init(owner: String, reader, slots, equipment, register: Callable) -> void:
	view.reader = reader
	resources = slots
	device = equipment
	register.call(recognition,owner)

func close() -> void:
	for id in active.keys():
		finish(id)
	view.reader = null
	device = null
	resources = null

func begin(receive: Callable, check: Callable, id: String, actor: String, channel: String, rule: Dictionary, op: String, cut: Dictionary, manual: bool, target := {}, extra := {}) -> Dictionary:
	if resources == null or resources.is_empty() or id == "" or active.has(id):
		return {"status":"obsolete"}
	var grant: Dictionary = device.term(actor,cut.at)
	if grant.is_empty():
		return {"status":"unavailable"}
	if manual and not view.operating(actor,op):
		return {"status":"interrupted"}
	var action: Dictionary = device.available(actor,channel,rule,op,cut.at,target,extra.get("record_bytes",0))
	if action.has("status"):
		return action
	if action.is_empty():
		return {"status":"unavailable"}
	action.merge({"id":id,"actor":actor,"term":grant.term,
		"channel":channel,"op":op,"through":device.frontier(),"start":cut.at,"seq":cut.seq,"due":cut.at + action.duration,"manual":manual})
	action.merge(extra)
	var eligible_now := func(): return eligible(action,rule,cut.at) and check.call(action)
	var receipt := func(granted: bool, generation: int):
		if not granted or not eligible_now.call():
			receive.call("busy" if eligible_now.call() else "interrupted",action)
			return "returned"
		action.lease = generation
		active[id] = action
		if receive.call("started",action): return "accepted"
		active.erase(id)
		return "returned"
	return {"status":resources.reserve.call(action,rule,eligible_now,receipt)}

func eligible(action: Dictionary, rule: Dictionary, now: int) -> bool:
	if device.term(action.actor,now).get("term") != action.term:
		return false
	if action.manual and not view.operating(action.actor,action.op):
		return false
	var current: Dictionary = device.available(action.actor,action.channel,rule,action.op,now,action.get("recipient",{}))
	return current.get("subject")==action.subject and current.get("host")==action.get("host") and current.get("epoch")==action.get("epoch") and current.get("function")==action.get("function")

func contribute(draft, action: Dictionary, rule: Dictionary, at: int) -> bool:
	if at != action.due or not eligible(action,rule,at):
		return false
	if action.has("handover"):
		var reach: Dictionary = view.link(rule,action.actor,action.handover)
		if reach.is_empty() or not view.operating(action.handover,"receive"):
			return false
	if not device.contribute(draft,action,action.get("record_bytes",0)):
		return false
	if action.has("effect"):
		view.stimulus(draft,rule.effects[action.effect],action,at)
	return true

func interrupted_sound(action: Dictionary, until: int, rule: Dictionary):
	if not action.has("speech") or until<=action.start: return null
	var cut := {"run":view.reader.cursor().run,"at":action.start,"seq":action.seq}
	var fragment: Dictionary = action.duplicate(true)
	fragment.erase("speech")
	fragment.erase("utterance")
	var group = view.reader.begin(action.id,action.subject,"interrupted_speech",cut)
	var profile: Dictionary = rule.effects.speech.duplicate(true)
	profile.data = profile.get("data",{}).duplicate(true)
	profile.data.interrupted = true
	view.stimulus(group,profile,fragment,until)
	return group

func finish(id: String) -> void:
	if active.has(id):
		var generation: int = active[id].lease
		active.erase(id)
		resources.release.call(id,generation)
	else: resources.cancel.call(id)

func display(token: String, action: Dictionary, span: Dictionary, effect: Array) -> void:
	var ticket := {"id":token,"actor":action.actor,"term":action.term,"op":action.id,
		"from":action.start,"to":action.due,"effect":effect,"span":span.duplicate(true)}
	reading[token] = ticket
	recognition.register(ticket)

var recognition = preload("../perception/recognition.gd").new()

func collect() -> Array:
	var pages := []
	for id in reading.keys():
		var page: Dictionary = recognition.take(reading[id])
		if page.is_empty():
			continue
		pages.append(page)
		recognition.confirm(reading[id])
		reading.erase(id)
	return pages

func capture() -> Dictionary:
	return {"actions":active,"resources":resources.capture.call(),"reading":reading,
		"recognition":recognition.capture()}

func restore(saved: Dictionary, channels: Dictionary) -> bool:
	for field in ["actions","resources","reading","recognition"]:
		if not saved.get(field) is Dictionary:
			return false
	for id in saved.actions:
		var action = saved.actions[id]
		if not id is String or id.is_empty() or not action is Dictionary or action.get("id") != id or not action.get("actor") is String or not action.get("op") is String:
			return false
		for name in ["actor","subject"]:
			if not action.get(name) is String or view.reader.read(action[name],[]).status=="retired": return false
		if not channels.has(action.get("channel")) or not device.recognizes(action,channels[action.channel]):
			return false
	if saved.get("completed",{}) != {} or not recognition.restore(saved.recognition,saved.reading):
		return false
	if not resources.restore.call(saved.resources,saved.actions,channels):
		return false
	active = saved.actions
	reading = saved.reading
	return true
