extends RefCounted
## A segment owns a state BEFORE its first record. Closed segments can leave RAM.
## Queries pin their upper sequence, not a live array of records.
const FORMAT := "company-command/world/4"
const FIXED := "company-command/world/3"
const SignalPath = preload("../spatial/signal_path.gd")
var _prior_format := FORMAT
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

func _signals(event: Dictionary, seq: int) -> void:
	for pulse in event.pulses:
		_stimuli.get_or_add(pulse.kind,[]).append([seq,pulse.start,pulse.end,pulse.get("recipient","")])

func _index(event: Dictionary, restoring := false) -> void:
	head += 1
	_merge(entities, event.patch)
	if not restoring: _signals(event,head)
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
		"objects": _events, "members": _effects_by_entry, "versions": _latest, "effects": _keys, "pending": pending})
	return {} if key.is_empty() else {"key": key, "seq": head}

func checkpoint() -> Dictionary:
	if fault == "missing_history" or not flush():
		return {}
	if _checkpoint.is_empty() or head - _checkpoint.seq >= _limit:
		_checkpoint = _seal_base()
	if _checkpoint.is_empty():
		return {}
	return {"format": FORMAT, "base": _checkpoint.duplicate(), "count": head, "segments": _directory.duplicate(true)}

# One directory interpretation for resume, informed exit and retention.
static func references(saved, through) -> Dictionary:
	if not saved is Dictionary or not through is int or saved.get("format") not in [FORMAT,FIXED] or not saved.get("segments") is Array:
		return {"error":"unsupported_history"}
	var prior := 0
	var last_at := 0
	var keys := []
	for part in saved.segments:
		if not part is Dictionary or part.get("first")!=prior+1 or not part.get("last") is int or not part.get("key") is String:
			return {"error":"history_gap"}
		if not part.get("begin") is int or not part.get("end") is int or part.last<part.first or part.begin<last_at or part.end>through or part.end<part.begin:
			return {"error":"history_order"}
		keys.append(part.key)
		prior = part.last
		last_at = part.end
	if prior==0 or prior!=saved.get("count"): return {"error":"incomplete_history"}
	if not saved.get("base") is Dictionary or not saved.base.get("key") is String or not saved.base.get("seq") is int or saved.base.seq>prior or saved.base.seq<1:
		return {"error":"invalid_checkpoint"}
	keys.append(saved.base.key)
	return {"keys_used":keys,"last_at":last_at}

static func _valid_base(data: Dictionary, seq: int) -> bool:
	if data.get("at_seq")!=seq: return false
	for name in ["rows","versions","effects","pending","objects","members"]:
		if not data.get(name) is Dictionary: return false
	return true

static func readable(saved, through, read: Callable) -> bool:
	if references(saved,through).has("error"): return false
	if not _valid_base(read.call(saved.base.key),saved.base.seq): return false
	for part in saved.segments:
		if not _valid_section(read.call(part.key),part): return false
	return true

func resume(saved: Dictionary, through: int) -> String:
	var refs := references(saved,through)
	if refs.has("error"): return refs.error
	for part in saved.segments:
		if not _store.has_chunk.call(part.key): return "missing_history"
	_checkpoint = saved.base.duplicate()
	var checkpoint_data: Dictionary = _store.chunk.call(_battle,_checkpoint.key)
	if not _valid_base(checkpoint_data,_checkpoint.seq): return "invalid_checkpoint"
	var prior: int = saved.count
	head = prior
	_directory = saved.segments.duplicate(true)
	entities = checkpoint_data.rows
	_latest = checkpoint_data.versions
	_events = checkpoint_data.objects
	_prior_format = saved.format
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
		_index(event,true)
	_base = entities.duplicate(true)
	if record(head).get("at") != refs.last_at:
		return "invalid_boundary"
	return ""

# Only published pulses count. A cancelled action can still have an intent
# with no corresponding pulse. A flight passage, by contrast, is itself a
# measured effect and must have every one of its published signal channels.
func reopen_sources(world, at: int) -> String:
	_stimuli.clear()
	var direct_mail := {}
	var prior := 0
	for meta in _directory:
		var section := _segment(meta.first)
		if section.is_empty(): return "missing_history"
		var seq: int = meta.first
		for event in section.records:
			if event.at<prior or event.at>at: return "unordered_source"
			if seq>1:
				var exit_issue := preload("departure.gd").recover(event,seq,self,world)
				if exit_issue!="": return exit_issue
				for id in event.patch:
					if event.patch[id].get("present")==false and (version(id,"present")!=seq or entities.get(id,{}).get("present")!=false):
						return "inconsistent_exit_version"
			var offset := 0
			var index := 0
			for group in event.effects.values():
				if group.get("ref")!=[seq,index]: return "misplaced_source"
				index += 1
				var stopped: bool = group.get("physical",{}).has("stopped")
				var item: Dictionary = group.intent.front()
				if not stopped and item.record.has("extraction") and not world.fields.withdraw(group.intent,event.at):
					return "unsettled_intake"
				if not stopped and item.owner=="H5":
					if item.record.has("passage"):
						if _prior_format==FIXED or not _passage(world,group,seq): return "invalid_passage"
					else:
						var issue: String = world.fields.reopen(group,event)
						if issue!="": return issue
				for i in group.intent.size():
					var part: Dictionary = group.intent[i]
					for n in part.pulses.size():
						var raw: Dictionary = part.pulses[n]
						if stopped and (group.physical.has("effect") or not preload("physical_cut.gd").retained_signal(group.physical.stopped,raw,event.at)): continue
						if offset>=event.pulses.size(): return "missing_signal"
						var pulse: Dictionary = event.pulses[offset]
						if not _published(group,part,i,n,raw,pulse,event.at): return "unbound_signal"
						offset += 1
			var heat_issue: String = world.fields.reopen_heat(event)
			if heat_issue!="": return heat_issue
			if not _exposure_mail(event,direct_mail): return "unproven_exposure_delivery"
			if offset!=event.pulses.size(): return "extra_signal"
			_signals(event,seq)
			prior = event.at
			seq += 1
	if not direct_mail.is_empty(): return "unsettled_exposure_delivery"
	for id in pending:
		if _direct_id(id): return "pending_exposure_delivery"
	return world.fields.recovered(at)

# A checkpoint's pending mail omits completed deliveries. Reconcile each
# direct envelope with its receiver's actual contribution in this pass.
static func _direct_id(id: String) -> bool:
	# Envelope id -> original contribution key -> operation.
	if not id.contains('"H5"'): return false
	var envelope = JSON.parse_string(id)
	if not envelope is Array or envelope.size()!=4 or envelope[1]!="H5": return false
	var key = JSON.parse_string(envelope[0])
	return key is Array and key.size()==4 and key[2]=="field_change"

static func _exposure_mail(event: Dictionary,trace: Dictionary) -> bool:
	var receipts := {}
	var origins := {}
	for group in event.effects.values():
		if group.get("physical",{}).has("stopped"): continue
		var first: Dictionary = group.intent.front()
		if first.owner=="H5" and first.record.has("distribution"): origins[group.ref[1]] = group.ref
		for part in group.intent:
			for id in part.ack:
				if not trace.has(id):
					if _direct_id(id): return false
					continue
				if trace[id]!=[part.owner,part.subject,event.at] or receipts.has(id): return false
				receipts[id] = true
	for id in event.ack:
		if not trace.has(id):
			if _direct_id(id): return false
			continue
		if not receipts.erase(id): return false
		trace.erase(id)
	for letter in event.mail:
		if letter.from!="H5" or letter.data.get("type")!="pressure": continue
		if not letter.get("effect") is Array or letter.effect.size()!=2 or origins.get(letter.effect[1])!=letter.effect or trace.has(letter.id): return false
		trace[letter.id] = [letter.recipient,letter.subject,event.at]
	return receipts.is_empty()

func _passage(world, group: Dictionary, seq: int) -> bool:
	var part: Dictionary = group.intent.front()
	var start: Dictionary = part.record.passage
	if not start.get("seq") is int or start.seq<1 or start.seq>=seq or not start.get("at") is int: return false
	if record(start.seq).get("at",start.at+1)>start.at or record(start.seq+1).get("at",-1)<start.at: return false
	if part.pulses.is_empty() or part.origin!=part.record.get("parent") or part.origin.size()!=2 or part.origin[0]>start.seq: return false
	var key := SignalPath.passage_key(part.origin,part.record.slot,start)
	if part.key!=preload("proposal.gd").identifier(key,part.subject,"passage",""): return false
	for pulse in part.pulses:
		if pulse.id!=key+"/"+pulse.kind: return false
	var parent := effect(part.origin)
	if parent.get("root")!=group.root: return false
	var lot: Dictionary = world.entitlement(part.origin,part.record.get("slot",""),"H5")
	return lot.get("subject")==part.subject

func _published(group: Dictionary, part: Dictionary, i: int, n: int, raw: Dictionary, pulse: Dictionary, at: int) -> bool:
	var expected := raw.duplicate()
	expected.merge({"effect":group.ref,"root":group.root,"branch":raw.get("stream",group.ref)+[i,n]})
	if part.owner=="H5" and part.record.has("passage"):
		if not _measured(raw,part.record.passage,at): return false
	elif raw.has("motion") or raw.has("flow"): return false
	if raw.has("stream") and effect(raw.stream).get("root")!=group.root: return false
	if raw.has("anchor"):
		if part.owner=="E5" and part.record.has("projectile_output"):
			var slot := JSON.stringify(["emission",part.key,part.record.projectile_output.ordinal])
			var token: Dictionary = group.get("releases",{}).get(slot,{})
			if not token.has("exit"): return false
			expected.erase("anchor")
			expected.point = token.exit
		else:
			var placed := {}
			var id: String = raw.anchor
			while id!="":
				if placed.has(id): return false
				placed[id] = row(id,group.ref[0])
				if not placed[id].has("placement"): return false
				id = placed[id].placement.get("host","")
			expected.point = preload("releases.gd").pose(placed,{},raw.anchor).origin
	return expected==pulse

static func _measured(pulse: Dictionary, start: Dictionary, at: int) -> bool:
	var curve: Dictionary = pulse.get("motion",{})
	if curve.get("version")!=1 or curve.get("basis")!=start or not curve.get("at") is int or curve.at>start.at: return false
	if pulse.get("start")!=start.at+1 or pulse.get("end")!=at or at<=start.at: return false
	if not pulse.get("flow") is String or pulse.flow.is_empty(): return false
	for key in ["point","velocity","acceleration"]:
		if not curve.get(key) is Vector3 or not curve[key].is_finite(): return false
	return curve.get("seconds") is float and curve.seconds>0 and curve.seconds<=(at-start.at)*0.000001 \
		and pulse.point==SignalPath.position(curve,pulse.start)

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
			if row[2] >= since and (row[3] == "" or row[3] == observer):
				sequences[row[0]] = true
	var ordered := sequences.keys()
	ordered.sort()
	return ordered

func changes(id: String, after: int, through: int) -> Array:
	var refs: Array = _events.get(id, [])
	return refs.slice(refs.bsearch(after, false), refs.bsearch(through, false))
