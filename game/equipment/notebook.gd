extends RefCounted
## E5 stores only extent IDs and charged bytes on the physical item.
var equipment
var directory

func available(actor: String, channel: String, rule: Dictionary, now: int, op: String) -> Dictionary:
	var use = preload("communication_device.gd").new()
	use.owner = equipment
	use.directory = directory
	return use.available(actor,channel,rule,op,now)

func held(actor: String, channel: String, rule: Dictionary, piece: Dictionary, now: int) -> bool:
	var current := available(actor,channel,rule,now,"display")
	if current.get("item") != piece.get("carrier",""):
		return false
	var row: Dictionary = equipment.facts.read(current.item,["inscriptions"]).get("facts",{})
	return row.get("inscriptions",{}).has(piece.extent)

func contribute(group, action: Dictionary, count: int) -> bool:
	if not action.device:
		return false
	var parts = equipment.perform({"id":action.id,"data":action},group.point,action.due,"E3")
	if parts == null:
		return false
	if count > 0:
		var storage = parts.back()
		var row: Dictionary = storage.read(action.item,["inscriptions"])
		var remaining: int = equipment.operation(action.item,action.function).get("note_bytes",0)
		for size in row.get("inscriptions",{}).values():
			remaining -= size
		if remaining < count:
			return false
		storage.set_entry(action.item,"inscriptions",action.id,count)
	for part in parts:
		group.include(part)
	group.require("E5")
	return true
