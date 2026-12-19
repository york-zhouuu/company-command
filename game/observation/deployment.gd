extends RefCounted
## Scene content. Identity is local to the battle, independent of assignment.
const Gates = preload("res://station/gates.gd")
const Site = preload("res://station/site.gd")
const PEOPLE = ["west", "room", "platform"]
const NAMES = {"west":"甲", "room":"乙", "platform":"丙"}
const CHECKLIST = ["林", "方", "陈", "李", "江", "何"]
const DESK = Vector2(470, 198)
const GATE = Vector2(360, 220)
const NOTICE = "旧通告 · 昨日主门停用"
const S = Site.SECOND

static func options() -> Dictionary:
	return {"priority":"watch", "screen":true, "interrupt":false, "outage":true}

static func initial(config: Dictionary) -> Dictionary:
	var data = Gates.with_supply() if config.outage else Site.initial()
	if config.outage:
		data.supply.restored = false
		data.supply.back_at = 4*S
	data.room = {"position":Vector2(552,110), "face":Vector2.LEFT}
	data.platform = {"position":DESK, "face":Vector2.LEFT}
	data.screen = {"closed":config.screen}
	if config.get("lamp",false):
		data.lamp = {"position":Vector2(410,178),"on":false}
	if config.get("swap",false):
		var holder = data.platform
		data.platform = data.room
		data.room = holder
	return data

static func crew() -> Dictionary:
	return {
		"west":{"post":"一班随队", "job":"接应", "accepts":["dispatch"], "condition":1.0},
		"room":{"post":"二班侧室", "job":"听候联络", "accepts":["listen"], "condition":1.0},
		"platform":{"post":"二班观察", "job":"接应核对", "accepts":["watch","list","query"], "condition":1.0}
	}

static func scene(world, at: int) -> Dictionary:
	var team = world.read("team", ["x","y","blocked","limits"], at)
	var door = world.read("door", ["open"], at)
	var room = world.read("room", ["position","face"], at)
	var desk = world.read("platform", ["position","face"], at)
	var cover = world.read("screen", ["closed"], at)
	if team.is_empty() or door.is_empty() or room.is_empty() or desk.is_empty() or cover.is_empty():
		return {}
	var walls := [[Vector2(490,65),Vector2(490,151)],[Vector2(490,151),Vector2(632,151)]]
	if cover.closed:
		walls.append([Vector2(334,185),Vector2(334,222)])
	var poses := {"room":room, "platform":desk,
		"west":{"position":Vector2(team.x-48,team.y-28),"face":Vector2.RIGHT}}
	return {"at":at, "walls":walls, "poses":poses, "open":door.open, "team":team}

static func restore_power(world) -> void:
	var power = world.read("supply", ["working","back_at","restored"])
	if power.has("back_at") and not power.restored and world.now >= power.back_at:
		world.commit(world.run,world.now,"backup","switch",
			{"supply":{"working":true,"restored":true}}, {}, Site.note("备用供电接通，门需重新开启"))

static func signal_light(world) -> Array:
	var lamp: Dictionary = world.read("lamp",["position","on"])
	if lamp.is_empty():
		return []
	var lit: bool = world.now >= S and world.now < S+S/2
	if lit != lamp.on:
		world.commit(world.run,world.now,"indicator",str(world.now),{"lamp":{"on":lit}},
			{},Site.note("提示灯亮起" if lit else "提示灯熄灭"))
	if not lit:
		return []
	return [{"kind":"视觉","field":"lamp","point":lamp.position,"value":"走廊提示灯亮起"}]
