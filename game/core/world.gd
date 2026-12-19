extends RefCounted
## E2. Only data values cross the boundary. Domain modules own the meaning
## of fields. A commit may atomically affect several objects, or record contact.
var run: String
var now := 0
var _store
var _initial: Dictionary
var _history: Array = []
var _seen := {}

func _init(instance: String, initial: Dictionary, implementation) -> void:
	run = instance
	_initial = initial.duplicate(true)
	_store = implementation.new(_initial)

func advance(instance: String, at: int) -> bool:
	if instance != run or at < now:
		return false
	now = at
	return true

func read(id: String, fields: Array, at: int = -1) -> Dictionary:
	if not _initial.has(id) or at > now:
		return {}
	var row: Dictionary = _store.row(id, now if at < 0 else at)
	var result := {}
	for field in fields:
		if row.has(field):
			result[field] = row[field]
	return result

# Capture only the conditions the action truly depends on.
func basis(selection: Dictionary) -> Dictionary:
	var result := {}
	for id in selection:
		result[id] = {}
		for field in selection[id]:
			result[id][field] = _store.revision(id, field)
	return result

func commit(instance: String, at: int, source: String, effect: String,
		write: Dictionary, requires: Dictionary = {}, detail: Dictionary = {}) -> String:
	if instance != run:
		return "old_run"
	if _seen.get(source, {}).has(effect):
		return "duplicate"
	if at != now or source.is_empty() or effect.is_empty():
		return "stale"
	for id in requires:
		for field in requires[id]:
			if not _initial.get(id,{}).has(field) or _store.revision(id, field) != requires[id][field]:
				return "recheck"
	var before := {}
	for id in write:
		if not _initial.has(id):
			return "unknown"
		before[id] = read(id, write[id].keys())
		if before[id].size() != write[id].size():
			return "unknown"
	var entry := {"at": at, "source": source, "effect": effect,
		"before": before, "write": write, "requires": requires, "detail": detail}
	_store.apply(entry.duplicate(true))
	_history.append(entry.duplicate(true))
	_seen.get_or_add(source, {})[effect] = true
	return "applied"

func history(effect := "") -> Array:
	if effect.is_empty():
		return _history.duplicate(true)
	return _history.filter(func(e): return e.effect==effect).duplicate(true)

func save() -> Dictionary:
	return {"initial":_initial.duplicate(true),"changes":history(),"now":now}

# Restore into an unpublished, fresh instance. Rebuild the selected store
# and duplicate ledger using only accepted effects, never new domain rules.
func recover(data: Dictionary) -> bool:
	if not data.has_all(["initial","changes","now"]) or data.initial != _initial:
		return false
	if not _history.is_empty() or not data.changes is Array or not data.now is int:
		return false
	for item in data.changes:
		if not item is Dictionary or not item.has_all(["at","source","effect","before","write","requires","detail"]):
			return false
		if not advance(run,item.at):
			return false
		if commit(run,now,item.source,item.effect,item.write,item.requires,item.detail) != "applied":
			return false
		if _history.back() != item:
			return false
	return advance(run,data.now)
