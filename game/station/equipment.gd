extends RefCounted
## E5. An installation and a radio are separate identities.
static func replace_radio(world, slot: String, spare: String, recipient: String, event: String) -> String:
	var original: String = world.read(slot, ["unit"]).unit
	var mounted = world.read(spare, ["mount"])
	if mounted.is_empty() or not mounted.mount.is_empty() or original.is_empty():
		return "recheck"
	return world.commit(world.run, world.now, event, "swap/" + slot, {
		slot: {"unit":spare}, original: {"holder": recipient, "mount":""},
		spare: {"holder":"", "mount":slot}
	})

static func plan_repair(world, slot: String, kit: String) -> Dictionary:
	var unit: String = world.read(slot, ["unit"]).unit
	return {"unit": unit, "kit":kit, "run": world.run,
		"requires":world.basis({slot:["unit"],unit:["mount","send"],kit:["count"]})}

static func repair(world, plan: Dictionary, event: String) -> String:
	var count: int = world.read(plan.kit, ["count"]).count
	if count <= 0:
		return "recheck"
	return world.commit(plan.run, world.now, event, "repair/" + plan.unit,
		{plan.unit:{"send":true}, plan.kit:{"count":count-1}}, plan.requires)

static func restrict(world, actor: String, source: String, ability: String, active: bool, event: String) -> String:
	var limits: Dictionary = world.read(actor, ["limits"]).limits
	if active:
		limits[source] = ability
	else:
		limits.erase(source)
	return world.commit(world.run, world.now, event, actor + "/" + source, {actor: {"limits":limits}})
