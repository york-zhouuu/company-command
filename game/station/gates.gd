extends RefCounted
## Optional station content. Only the powered door refers to this unit.
const Site = preload("res://station/site.gd")

static func with_supply() -> Dictionary:
	var entities := Site.initial()
	entities.door.supply = "supply"
	entities.supply = {"working":true,"failure_at":3*Site.SECOND}
	return entities

static func power_loss(world, unit: String, id: String, source: String) -> void:
	if world.read(id,["supply"]).get("supply") != unit:
		return
	world.commit(world.run,world.now,source,"supply/"+unit,{unit:{"working":false}},
		{},Site.note("门禁供电件失效"))
	world.commit(world.run,world.now,source,"drop/"+id,{id:{"open":false}},
		{},Site.note("防护门失电落下"))

static func update(world, id: String) -> void:
	var unit: String = world.read(id,["supply"]).get("supply","")
	if unit.is_empty():
		return
	var state = world.read(unit,["working","failure_at","restored"])
	if state.working and not state.get("restored",false) and state.failure_at <= world.now:
		power_loss(world,unit,id,"outage/%d" % state.failure_at)

static func operate(world, id: String, opened: bool, action: String) -> void:
	var gate = world.read(id,["jam","supply"])
	if gate.jam:
		world.commit(world.run,world.now,action,"refused",{}, {}, Site.note("门体卡住，操作未生效"))
	elif gate.has("supply") and not world.read(gate.supply,["working"]).working:
		world.commit(world.run,world.now,action,"refused",{}, {}, Site.note("门禁缺电，操作未生效"))
	else:
		var name := "防护门" if id=="door" else "手动侧门"
		world.commit(world.run,world.now,action,"gate",{id:{"open":opened}},
			{},Site.note(name + ("已开启" if opened else "已关闭")))
