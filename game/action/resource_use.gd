extends RefCounted
## D2. One physical claimant for each requested tool or body resource.
var movement_released: Callable
var _held := {}

# Build a complete claim before writing any keys, including during restore.
func _include(selected: Dictionary, action: Dictionary, rule: Dictionary) -> bool:
	var keys := []
	if action.device:
		keys.append(["device",action.item])
	for name in rule.get("resources",{}).get(action.op,[]) + action.get("resources",[]):
		keys.append([action.actor,name])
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
	var freed := []
	for key in _held.keys():
		if _held[key] != [owner,id]:
			continue
		_held.erase(key)
		if key.size() == 2 and key[1] == "move":
			freed.append(key[0])
	if not freed.is_empty() and movement_released.is_valid():
		movement_released.call(freed)

func capture(owner: String) -> Dictionary:
	var selected := {}
	for key in _held:
		if _held[key][0] == owner:
			selected[JSON.stringify(key)] = _held[key][1]
	return selected

func restore(saved: Dictionary, actions: Dictionary, channels: Dictionary, owner: String) -> bool:
	var required := {}
	for action in actions.values():
		if not _include(required,action,channels[action.channel]):
			return false
	if required.size() != saved.size():
		return false
	for key in required:
		if saved.get(JSON.stringify(key)) != required[key]:
			return false
	_acquire(required,owner)
	return true

# Reserve the proposed set as a whole. Medical activity, message handling
# and reading use exactly the same actor and device keys.
func claim(id: String, items: Array) -> bool:
	for resource in items:
		var holder: Array = _held.get(resource,[])
		if not holder.is_empty() and holder != ["",id]:
			return false
	for resource in items:
		_held[resource] = ["",id]
	return true

func busy(actor: String, name: String) -> bool:
	return _held.has([actor,name])
