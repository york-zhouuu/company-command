extends RefCounted
## E5 resolves the specific function and physical carrier. The same device keeps
## its faults and operating costs when its custodian changes.
var owner
var directory

func available(actor: String, channel: String, rule: Dictionary, op: String, now: int) -> Dictionary:
	var grant: Dictionary = directory.active(actor,now)
	var name: String = rule.get("functions",{}).get(op,"")
	if name.is_empty():
		if rule.mode in ["shout","courier"] or op == "alert":
			return {"subject":actor,"duration":rule.duration,"device":false}
		return {}
	var endpoint = grant.get("devices",{}).get(channel)
	if not endpoint is Dictionary or not endpoint.has("item"):
		return {}
	var item: String = endpoint.item
	var row: Dictionary = owner.facts.read(item,["functions","placement","stock"]).get("facts",{})
	var host: String = endpoint.get("host",actor)
	if row.get("placement",{}).get("host") != host or not row.get("functions",{}).get(name,false):
		return {}
	if host != actor and not endpoint.get("remote",false):
		var operator: Dictionary = owner.facts.read(actor,["placement"]).get("facts",{})
		if operator.get("placement",{}).get("host") != host:
			return {}
	var use: Dictionary = owner.operation(item,name)
	if not use.has("duration") or use.get("cost",0) > row.get("stock",0):
		return {}
	return {"item":item,"subject":item,"host":host,"function":name,"device":true,
		"duration":maxi(rule.duration,use.duration),"resources":use.get("resources",[]).duplicate(),
		"storage":use.get("storage",rule.get("storage",0))}

func contribute(draft, operation: Dictionary, start: Dictionary, at: int) -> bool:
	if not operation.device:
		return true
	var parts = owner.complete({"id":operation.id,"data":operation},start,at)
	if parts == null:
		return false
	for part in parts:
		draft.include(part)
	draft.require("E5")
	return true
