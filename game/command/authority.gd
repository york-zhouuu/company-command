extends RefCounted
## D1. Check the actor, term, scope and original version at each boundary.
## No access to terrain, damage, unpublished field reports or policy.
static func appoint(vacancy:Dictionary,notice:Dictionary,actor:String) -> bool:
	return vacancy==notice and actor==vacancy.get("candidate","") and actor!=""

static func direct(reserve:Array,rights:Dictionary) -> Array:
	return reserve.filter(func(w):return w not in rights.get("hidden",[]))

static func assignment(term:Dictionary,actor:String,stamp:int,task:Dictionary,member:String,now:int) -> bool:
	return not task.is_empty() and term.get("who")==actor and term.get("number")==stamp and task.post==term.post and now<task.deadline and member in task.grant and member!=actor

static func contact(order:Dictionary,who:String,rights:Dictionary) -> bool:
	return not order.has("post") and who in order.targets and who not in rights.get("hidden",[])

static func enact(order:Dictionary,actor:String,active:int) -> bool:
	return order.version==active and actor in order.targets and order.limit=="" and order.lane>=0
