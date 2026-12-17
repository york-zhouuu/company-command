extends RefCounted
## Alternative E2 store. Index each field's sequence of effective values.
## There is no materialized current row, and queries never undo a mutation.
var _streams := {}
var _revision := 0

func _init(initial: Dictionary) -> void:
	for id in initial:
		_streams[id] = {}
		for field in initial[id]:
			_streams[id][field] = [[0,0,initial[id][field]]]

func apply(change: Dictionary) -> void:
	_revision += 1
	for id in change.write:
		for field in change.write[id]:
			_streams[id][field].append([change.at,_revision,change.write[id][field]])

func revision(id: String, field: String) -> int:
	var stream: Array = _streams.get(id,{}).get(field,[])
	return 0 if stream.is_empty() else stream.back()[1]

func row(id: String, at: int) -> Dictionary:
	var result := {}
	for field in _streams[id]:
		var versions: Array = _streams[id][field]
		var low := 0
		var high := versions.size()
		while low+1 < high:
			var middle: int = (low+high) >> 1
			if versions[middle][0] <= at:
				low = middle
			else:
				high = middle
		result[field] = versions[low][2]
	return result.duplicate(true)
