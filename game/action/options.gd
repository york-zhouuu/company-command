extends RefCounted
## Only a route actually identified by this actor may appear by name.
static func options(geometry, observation:Dictionary, width:float, here:Vector2, goal:Vector2) -> Array:
	var methods:=[]
	if not observation.has("width"):
		methods.append({"id":"search"})
	else:
		var cost:Dictionary=geometry.estimate(here,[observation.via,goal],observation,width)
		if cost.state=="passable":
			methods.append({"id":"detour","cost":cost,"ref":observation.id})
	methods.append({"id":"report"})
	return methods

static func advance(geometry, here:Vector2, goal:Vector2, width:float, task:Dictionary) -> Array:
	if not task.limit.is_empty(): return []
	return [{"id":"go","lane":task.lane,"cost":geometry.estimate(here,[goal],{},width)}]
