extends RefCounted
const Site = preload("res://station/site.gd")

# The passage rule, not the store, orders simultaneous structure and entry
# callbacks. A door hitting someone is resolved separately from transit.
static func passage(world, intents: Array) -> void:
	if "collapse" in intents:
		world.commit(world.run, world.now, "collapse", "door", {"door":{"jam":true,"open":false}},
			{}, Site.note("入口结构失效"))
		var x: int = world.read("team", ["x"]).x
		if x >= Site.DOOR_LEFT and x <= Site.DOOR_RIGHT:
			var limits: Dictionary = world.read("team", ["limits"]).limits
			limits["impact"] = "move"
			world.commit(world.run, world.now, "collapse","team/impact",
				{"team":{"limits":limits}}, {}, Site.note("门槛内有人受到作用", {"x":x}))
	if "walk" not in intents:
		return
	var team = world.read("team",["x","y","limits","blocked"])
	if team.x >= Site.EXIT_X:
		return
	var next: int = mini(Site.EXIT_X, team.x + 3)
	var door = world.read("door",["open","top","bottom"])
	var stopped: bool = "move" in team.limits.values() or (not door.open and
		team.y >= door.top and team.y <= door.bottom and next >= Site.DOOR_LEFT and team.x <= Site.DOOR_RIGHT)
	var origin := "walk/%d" % world.now
	if stopped:
		if not team.blocked:
			world.commit(world.run, world.now, origin, "team/stop", {"team":{"blocked":true}},
				{}, Site.note("一班在入口停下"))
		return
	var detail := {}
	if team.blocked:
		detail = Site.note("一班恢复行进")
	if next == Site.EXIT_X:
		detail = Site.note("一班抵达接应点")
	world.commit(world.run, world.now, origin, "team/step", {"team":{"x":next,"blocked":false}}, {}, detail)

static func move_truck(world) -> void:
	var truck = world.read("truck",["y","power"])
	if not truck.power or truck.y <= 82:
		return
	var y: int = truck.y - 2
	world.commit(world.run, world.now, "drive/%d" % world.now, "truck/move",
		{"truck":{"y":y}, "seat":{"y":y}, "driver":{"y":y}})

# Sweep the segment actually traveled this interval. A moved vehicle or
# closed gate changes the first contact without changing the launch.
static func flight(world) -> void:
	var shot = world.read("round",["x","y","state"])
	if shot.state == "waiting":
		if world.now >= 2 * Site.SECOND:
			world.commit(world.run, world.now, "flight","launch",{"round":{"state":"moving"}},
				{}, Site.note("西侧有来袭物进入站区"))
		return
	if shot.state != "moving":
		return
	var end: int = shot.x + 4
	var door = world.read("door",["x","open","top","bottom"])
	var truck = world.read("truck",["x","y"])
	var targets := []
	if not door.open and shot.y >= door.top and shot.y <= door.bottom:
		targets.append({"x":door.x,"id":"door"})
	if absi(truck.y - shot.y) <= 14:
		targets.append({"x":truck.x,"id":"truck"})
	targets.sort_custom(func(a, b): return a.x < b.x)
	for target in targets:
		if shot.x < target.x and target.x <= end:
			_contact(world, target.id, target.x)
			return
	if end >= 744:
		world.commit(world.run, world.now, "flight","miss",{"round":{"x":end,"state":"miss"}},
			{}, Site.note("来袭物离开站区，未接触设施"))
	else:
		world.commit(world.run, world.now, "flight","travel/%d" % world.now, {"round":{"x":end}})

static func _contact(world, target: String, x: int) -> void:
	var gate := target == "door"
	world.commit(world.run, world.now, "flight", "contact",
		{"round":{"x":x,"state":"contact"}}, {},
		Site.note("来袭物接触" + ("防护门" if gate else "通信车"), {"object":target}))
	if gate:
		world.commit(world.run, world.now, "flight","door/jam",{"door":{"jam":true}},
			{}, Site.note("门体卡住，站内设备未受波及"))
	else:
		var unit: String = world.read("rack",["unit"]).unit
		if not unit.is_empty():
			world.commit(world.run, world.now, "flight",unit+"/transmitter",
				{unit:{"send":false}}, {}, Site.note("车载电台发信功能中断，仍可收信"))
