extends RefCounted
## D2. One physical claimant for each requested tool or body resource.
var _held := {}

# Build a complete claim before writing any keys, including during restore.
func _include(selected: Dictionary, action: Dictionary, rule: Dictionary) -> bool:
	var keys := []
	if action.device:
		keys.append(JSON.stringify(["device",action.item]))
	for name in rule.get("resources",{}).get(action.op,[]) + action.get("resources",[]):
		keys.append(JSON.stringify([action.actor,name]))
	for key in keys:
		if _held.has(key) or selected.get(key,action.id) != action.id:
			return false
		selected[key] = action.id
	return true

func _acquire(selected: Dictionary, owner: String) -> void:
	for key in selected:
		_held[key] = [owner,selected[key]]

func reserve(action: Dictionary, rule: Dictionary, owner: String) -> bool:
	var selected := {}
	if not _include(selected,action,rule):
		return false
	_acquire(selected,owner)
	return true

func release(id: String, owner: String) -> void:
	for key in _held.keys():
		if _held[key] == [owner,id]:
			_held.erase(key)

func capture(owner: String) -> Dictionary:
	var selected := {}
	for key in _held:
		if _held[key][0] == owner:
			selected[key] = _held[key][1]
	return selected

func restore(saved: Dictionary, actions: Dictionary, channels: Dictionary, owner: String) -> bool:
	var required := {}
	for action in actions.values():
		if not _include(required,action,channels[action.channel]):
			return false
	if required != saved:
		return false
	_acquire(required,owner)
	return true

# Reserve the proposed set as a whole. Medical activity, message handling
# and reading use exactly the same actor and device keys.
func claim(id: String, items: Array) -> bool:
	for resource in items:
		var holder: Array = _held.get(JSON.stringify(resource),[])
		if not holder.is_empty() and holder != ["",id]:
			return false
	for resource in items:
		_held[JSON.stringify(resource)] = ["",id]
	return true

func busy(actor: String, name: String) -> bool:
	return _held.has(JSON.stringify([actor,name]))
