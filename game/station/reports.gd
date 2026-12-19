extends RefCounted
## B1 / B2 / B4 sample. Local observations become player knowledge only
## after a successful transmission. No world reference enters the view.
const Progress = preload("res://core/progress.gd")
const Site = preload("res://station/site.gd")
var _mail
var _received := []
var _known := {"exit":Site.EXIT_X, "route":"主入口", "blocked":false}
var _sent_status := ""
var _last_attempt := -1

func _init(instance: String, legacy := true) -> void:
	_mail = Progress.new(instance)
	if legacy:
		_mail.schedule("platform",0,3*Site.SECOND,{"from":"二班","text":"站台已清空，接应点在东侧。"})

func submit(world, key: String, message: Dictionary) -> bool:
	if not _can_send(world):
		return false
	_mail.schedule(key,world.now,Site.SECOND,message)
	return true

func ask(key: String, now: int, request: Dictionary) -> void:
	_mail.schedule(key,now,Site.SECOND,request)

func route() -> Dictionary:
	return _known.duplicate(true)

func observe(world) -> void:
	var local = world.read("team",["blocked"])
	_known.blocked = local.blocked

func _can_send(world) -> bool:
	var unit: String = world.read("rack",["unit"]).unit
	if unit.is_empty() or not world.read(unit, ["send"]).send:
		return false
	return "operate" not in world.read("team",["limits"]).limits.values()

func check_in(world, dispatched: bool) -> void:
	observe(world)
	if not dispatched:
		return
	var team = world.read("team", ["x","y"])
	var status := "途中"
	if _known.blocked:
		status = "入口受阻，原地待命。"
	elif team.x >= Site.EXIT_X:
		status = "已抵达接应点，人员接到。"
	elif team.x > Site.DOOR_RIGHT:
		status = "已穿过主入口。"
	if status == _sent_status or world.now - _last_attempt < Site.SECOND and _last_attempt >= 0:
		return
	_last_attempt = world.now
	if not _can_send(world):
		return
	_sent_status = status
	_mail.schedule("team/%d" % world.now,world.now,Site.SECOND,
		{"from":"一班","text":status,"x":team.x,"y":team.y,"seen":world.now})

func deliver(world) -> Array:
	var arrivals := []
	for envelope in _mail.take_through(world.now):
		if envelope.data.has("to"):
			var unit: String = world.read("rack",["unit"]).unit
			if world.read(unit,["receive"]).get("receive",false):
				arrivals.append(envelope.data.merged({"at":envelope.due}))
			continue
		if envelope.key != "platform" and not _can_send(world):
			_sent_status = ""
			continue
		var item: Dictionary = envelope.data.merged({"at":envelope.due})
		_received.append(item)
		arrivals.append(item.duplicate(true))
	return arrivals

func inbox(at: int) -> Array:
	var seen := []
	for message in _received:
		if message.at <= at:
			seen.append(message.duplicate(true))
	return seen

func save() -> Dictionary:
	return {"mail":_mail.save(),"known":route(),"received":_received.duplicate(true),
		"sent":_sent_status,"attempt":_last_attempt}

func restore(data: Dictionary) -> bool:
	if not data.has_all(["mail","known","received","sent","attempt"]):
		return false
	_mail.restore(data.mail)
	_received = data.received.duplicate(true)
	_known = data.known.duplicate(true)
	_sent_status = data.sent
	_last_attempt = data.attempt
	return true
