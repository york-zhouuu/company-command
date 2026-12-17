extends RefCounted
## Materialized state, with reverse deltas for historical reads.
var _current := {}
var _revisions := {}
var _changes: Array = []

func _init(initial: Dictionary) -> void:
	_current = initial.duplicate(true)

func apply(change: Dictionary) -> void:
	_changes.append(change)
	for id in change.write:
		for field in change.write[id]:
			_current[id][field] = change.write[id][field]
			_revisions.get_or_add(id, {})[field] = _changes.size()

func revision(id: String, field: String) -> int:
	return _revisions.get(id, {}).get(field, 0)

func row(id: String, at: int) -> Dictionary:
	var data: Dictionary = _current[id].duplicate(true)
	for i in range(_changes.size() - 1, -1, -1):
		var entry: Dictionary = _changes[i]
		if entry.at <= at:
			break
		if entry.before.has(id):
			data.merge(entry.before[id], true)
	return data.duplicate(true)
