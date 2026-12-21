extends RefCounted
## A segment owns a state BEFORE its first record. Closed segments can leave RAM.
## Queries pin their upper sequence, not a live array of records.
const FORMAT := "company-command/world/3"
var entities := {}
var head := 0
var pending := {}
var _latest := {}
var _events := {}
var _stimuli := {}
var _keys := {}
var _effects_by_entry := {}
var _base := {}
var _checkpoint := {}
var _tail := []
var _directory := []
var _cache := {}
var _store
var _battle: String
var _limit: int
var fault := ""

func _init(store, identity: String, segment_size: int = 512) -> void:
	_store = store
	_battle = identity
	_limit = maxi(segment_size, 1)

func version(id: String, field: String) -> int:
	return _latest.get(id, {}).get(field, 0)

func entry_version(id: String, field: String, name: String) -> int:
	return _effects_by_entry.get(JSON.stringify([id, field, name]), 0)

func lookup(key: String) -> Dictionary:
	var address: Array = _keys.get(key, [])
	if address.is_empty():
		return {}
	var seq: int = address[0]
	var entry := record(seq)
	if entry.is_empty():
		return {}
	return {"seq": seq, "at": entry.at, "result": entry.effects[address[1]]}

static func _merge(table: Dictionary, changes: Dictionary) -> void:
	for id in changes:
		if not table.has(id):
			table[id] = {}
		table[id].merge(changes[id], true)

func _index(event: Dictionary) -> void:
	head += 1
	_merge(entities, event.patch)
	for pulse in event.pulses:
		if not _stimuli.has(pulse.kind):
			_stimuli[pulse.kind] = []
		var extent := Vector3.ONE * pulse.radius
		_stimuli[pulse.kind].append([head, AABB(pulse.point - extent, 2.0 * extent), pulse.start, pulse.end, pulse.get("recipient", "")])
	for id in event.patch:
		if not _events.has(id):
			_events[id] = []
		_events[id].append(head)
		if not _latest.has(id):
			_latest[id] = {}
		for field in event.patch[id]:
			_latest[id][field] = head
	for key in event.effects:
		for part in event.effects[key].intent:
			_keys[part.key] = [head, key]
			for id in part.entries:
				for field in part.entries[id]:
					for name in part.entries[id][field]:
						_effects_by_entry[JSON.stringify([id, field, name])] = head
	for delivery in event.mail:
		pending[delivery.id] = delivery
	for taken in event.ack:
		pending.erase(taken)

func append(event: Dictionary) -> void:
	_index(event)
	_tail.append(event)
	if _tail.size() >= _limit and fault.is_empty():
		flush()

func flush() -> bool:
	if _tail.is_empty():
		return true
	var start := head - _tail.size() + 1
	var section := {"first": start, "base": _base, "records": _tail}
	var key: String = _store.put_chunk.call(_battle, section)
	if key.is_empty():
		fault = "storage_unavailable"
		return false
	_directory.append({"key": key, "first": start, "last": head,
		"begin": _tail.front().at, "end": _tail.back().at})
	_tail = []
	_base = entities.duplicate(true)
	fault = ""
	return true

func _segment(seq: int) -> Dictionary:
	if seq > head - _tail.size():
		return {"first": head - _tail.size() + 1, "base": _base, "records": _tail}
	var lo := 0
	var hi := _directory.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if _directory[mid].last < seq:
			lo = mid + 1
		else:
			hi = mid
	if lo >= _directory.size():
		return {}
	var meta: Dictionary = _directory[lo]
	if _cache.get("first") != meta.first:
		_cache = _store.chunk.call(_battle, meta.key)
		if not _valid_section(_cache, meta):
			_cache = {}
			fault = "missing_history"
	return _cache

static func _valid_section(section: Dictionary, meta: Dictionary) -> bool:
	return section.get("first") == meta.first and section.get("base") is Dictionary \
		and section.get("records") is Array and section.records.size() == meta.last - meta.first + 1

func record(seq: int) -> Dictionary:
	if seq < 1 or seq > head:
		return {}
	var section := _segment(seq)
	if section.is_empty():
		return {}
	return section.records[seq - section.first]

# References are local to the saved branch. A sequence alone may identify
# several independent groups and is never enough to choose between them.
func effect(reference: Array) -> Dictionary:
	if reference.size() != 2 or not reference[0] is int or not reference[1] is int:
		return {}
	var entry := record(reference[0])
	if entry.is_empty() or reference[1] < 0 or reference[1] >= entry.effects.size():
		return {}
	var group: Dictionary = entry.effects.values()[reference[1]]
	return group if group.get("ref") == reference else {}

func at_time(at: int) -> int:
	var lo := 0
	var hi := head
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		var entry := record(mid)
		if entry.is_empty():
			return -1
		if entry.at <= at:
			lo = mid
		else:
			hi = mid - 1
	return lo

func snapshot(seq: int) -> Dictionary:
	if seq == head:
		return entities.duplicate(true)
	if seq == 0:
		return {}
	var section := _segment(seq)
	if section.is_empty():
		return {}
	var result: Dictionary = section.base.duplicate(true)
	for i in range(seq - section.first + 1):
		_merge(result, section.records[i].patch)
	return result

func row(id: String, seq: int) -> Dictionary:
	if seq == head:
		return entities.get(id, {})
	if seq <= 0:
		return {}
	var section := _segment(seq)
	if section.is_empty():
		return {}
	var data: Dictionary = section.base.get(id, {}).duplicate()
	for i in range(seq - section.first + 1):
		data.merge(section.records[i].patch.get(id, {}), true)
	return data

func _seal_base() -> Dictionary:
	var key: String = _store.put_chunk.call(_battle, {"at_seq": head, "rows": entities,
		"objects": _events, "signals": _stimuli, "members": _effects_by_entry, "versions": _latest, "effects": _keys, "pending": pending})
	return {} if key.is_empty() else {"key": key, "seq": head}

func checkpoint() -> Dictionary:
	if fault == "missing_history" or not flush():
		return {}
	if _checkpoint.is_empty() or head - _checkpoint.seq >= _limit:
		_checkpoint = _seal_base()
	if _checkpoint.is_empty():
		return {}
	return {"format": FORMAT, "base": _checkpoint.duplicate(), "count": head, "segments": _directory.duplicate(true)}

func resume(saved: Dictionary, through: int) -> String:
	if saved.get("format") != FORMAT or not saved.get("segments") is Array:
		return "unsupported_history"
	var prior := 0
	var last_at := 0
	for part in saved.segments:
		if not part is Dictionary or part.get("first") != prior + 1 or not part.get("last") is int:
			return "history_gap"
		if part.last < part.first or part.begin < last_at or part.end > through or part.end < part.begin:
			return "history_order"
		if not _store.has_chunk.call(part.key):
			return "missing_history"
		prior = part.last
		last_at = part.end
	if prior == 0 or prior != saved.get("count"):
		return "incomplete_history"
	if not saved.get("base") is Dictionary or not saved.base.get("seq") is int or saved.base.seq > prior or saved.base.seq < 1:
		return "invalid_checkpoint"
	_checkpoint = saved.base.duplicate()
	var checkpoint_data: Dictionary = _store.chunk.call(_battle, _checkpoint.get("key", ""))
	if checkpoint_data.get("at_seq") != _checkpoint.seq:
		return "invalid_checkpoint"
	for name in ["rows", "versions", "effects", "pending", "objects", "signals", "members"]:
		if not checkpoint_data.get(name) is Dictionary:
			return "invalid_checkpoint"
	head = prior
	_directory = saved.segments.duplicate(true)
	entities = checkpoint_data.rows
	_latest = checkpoint_data.versions
	_events = checkpoint_data.objects
	_stimuli = checkpoint_data.signals
	_effects_by_entry = checkpoint_data.members
	_keys = checkpoint_data.effects
	pending = checkpoint_data.pending
	var tail := []
	for seq in range(_checkpoint.seq + 1, prior + 1):
		var event := record(seq)
		if event.is_empty():
			return "missing_history"
		tail.append(event)
	head = _checkpoint.seq
	for event in tail:
		_index(event)
	_base = entities.duplicate(true)
	if record(head).get("at") != last_at:
		return "invalid_boundary"
	return ""

## Select by publication order. Only the contact reader knows the observer's
## movement during a pulse. A location taken at either endpoint can miss it.
func signal_commits(senses: Array, after: int, through: int, observer: String, since: int) -> Array:
	var sequences := {}
	for sense in senses:
		var rows: Array = _stimuli.get(sense, [])
		var start := rows.bsearch_custom(after + 1, func(row, seq): return row[0] < seq)
		for i in range(start, rows.size()):
			var row: Array = rows[i]
			if row[0] > through:
				break
			if row[3] >= since and (row[4] == "" or row[4] == observer):
				sequences[row[0]] = true
	var ordered := sequences.keys()
	ordered.sort()
	return ordered

func changes(id: String, after: int, through: int) -> Array:
	var refs: Array = _events.get(id, [])
	return refs.slice(refs.bsearch(after, false), refs.bsearch(through, false))
