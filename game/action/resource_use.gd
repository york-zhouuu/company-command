extends RefCounted
## D2. One physical claimant for each requested tool or body resource.
var _held := {}

func reserve(action: Dictionary, rule: Dictionary) -> bool:
	var resources := []
	if action.device:
		resources.append(["device",action.item])
	for name in rule.get("resources",{}).get(action.op,[]) + action.get("resources",[]):
		resources.append([action.actor,name])
	for resource in resources:
		if _held.has(JSON.stringify(resource)):
			return false
	for resource in resources:
		_held[JSON.stringify(resource)] = action.id
	return true

func release(id: String) -> void:
	for key in _held.keys():
		if _held[key] == id:
			_held.erase(key)

func capture(actions: Dictionary) -> Dictionary:
	var selected := {}
	for key in _held:
		if actions.has(_held[key]):
			selected[key] = _held[key]
	return selected

func restore(saved: Dictionary, actions: Dictionary) -> bool:
	for key in saved:
		if _held.has(key) or not actions.has(saved[key]):
			return false
	_held.merge(saved)
	return true

# Reserve the proposed set as a whole. Medical activity, message handling
# and reading use exactly the same actor and device keys.
func claim(id: String, items: Array) -> bool:
	for resource in items:
		var owner: String = _held.get(JSON.stringify(resource),"")
		if owner!="" and owner!=id:
			return false
	for resource in items:
		_held[JSON.stringify(resource)] = id
	return true

func busy(actor: String, name: String) -> bool:
	return _held.has(JSON.stringify([actor,name]))
