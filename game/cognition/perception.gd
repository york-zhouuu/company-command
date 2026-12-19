extends RefCounted
## B2. An unobserved cue never enters a personal fragment or its numbering.
const Sight = preload("res://cognition/sight.gd")
const Attention = preload("res://cognition/attention.gd")
var sight = Sight.new()
var attention = Attention.new()
var local := true
var _run: String
var _people := {}
var diagnostics := []
var candidates := 0

func _init(run: String, ids: Array) -> void:
	_run = run
	for who in ids:
		_people[who] = {"visible":{}, "last":-1, "until":0, "pending":[], "sequence":0,
			"tracks":{}, "observations":[], "misses":[], "interrupts":[]}

func interrupted(who: String, at: int) -> bool:
	return _people[who].until >= at and at > 0

func align(instance: String, at: int, frame: Dictionary, query: Callable) -> Dictionary:
	if instance != _run:
		return {}
	if frame.get("at") != at:
		frame = query.call(at)
	if frame.get("at") != at:
		diagnostics.append({"at":at,"reason":"缺少当时的空间记录"})
		return {}
	return frame

# cues carry a public proposition and (optionally) private geometry, never mixed.
func observe(who: String, frame: Dictionary, work: Dictionary, cues: Array) -> void:
	var state: Dictionary = _people[who]
	var at: int = frame.at
	if at <= state.last:
		return
	state.last = at
	var here: Vector2 = frame.poses[who].position
	var visible := {}
	var seen := {}
	for cue in cues:
		var field: String = cue.field
		var kind: String = cue.kind
		var key := kind+"/"+field
		var stimulus: String = cue.get("source",key)
		if seen.has(stimulus):
			continue
		seen[stimulus] = true
		if not cue.has("point") and cue.get("owner") != who:
			continue
		candidates += 1
		var value: String = cue.value
		if kind == "听觉":
			var strength: float = cue.strength / (1.0 + here.distance_to(cue.point)/300.0)
			var result = attention.sound(strength,work.focus,work.condition)
			if result == "miss":
				state.misses.append({"at":at,"why":"未留意响声"})
				continue
			if result == "interrupt" and not interrupted(who,at):
				state.interrupts.append(at)
				state.until = at + attention.break_time
		elif cue.has("point"):
			if local and not work.look and not cue.get("instant",false):
				continue
			var clear: bool = sight.visible(frame,who,cue.point,local)
			if not clear or not work.look:
				if cue.get("instant",false):
					state.misses.append({"at":at,"why":"没有抬头" if clear else "不在视线内"})
				continue
			if cue.has("object"):
				# Allocate the observer's reference only after actual perception.
				field = state.tracks.get_or_add(cue.object,"接触%d"%(state.tracks.size()+1))
				key = kind+"/"+field
			if cue.get("instant",false) and state.visible.has(key):
				value = cue.get("transition",value)
		visible[key] = cue.value
		if state.visible.get(key) == cue.value and not cue.get("instant",false) and not work.get("review",false):
			continue
		_record(state,who,at,kind,field,value,cue)
	state.visible = visible

# A confirmed injury follows this tick's sight and sound. Keep the sight
# frame intact. The victim receives no shooter identity or damage ledger.
func feel(who: String, at: int, source: String, value: String) -> void:
	var state: Dictionary = _people[who]
	if state.get("last_body")==source:
		return
	state.last_body = source
	_record(state,who,at,"身体","body",value,{})

# Only the executor calls this method. A remembered contact cannot be
# resolved to a target after the observer loses sight.
func resolve(who: String, field: String, at: int) -> String:
	var state: Dictionary = _people[who]
	if state.last!=at or not state.visible.has("视觉/"+field):
		return ""
	return state.tracks.find_key(field) if field in state.tracks.values() else ""

func _record(state: Dictionary, who: String, at: int, kind: String, field: String, value: String, cue: Dictionary) -> void:
	state.sequence += 1
	var piece := {"id":"%s/%d"%[who,state.sequence], "seen":at, "kind":kind,
		"field":field,"value":value, "precision":cue.get("precision","本人确认")}
	if cue.has("position"):
		piece.position = cue.position
	if cue.has("status"):
		piece.status = cue.status
	state.observations.append(piece)
	state.pending.append(piece)

func observed_fields(who: String, kind: String) -> Array:
	var prefix := kind+"/"
	var fields := []
	for key in _people[who].visible:
		if key.begins_with(prefix):
			fields.append(key.trim_prefix(prefix))
	return fields

func handover(who: String, receive: Callable) -> void:
	var q: Array = _people[who].pending
	while not q.is_empty() and receive.call(who,q.front().duplicate(true)):
		q.pop_front()

func review(who: String, at: int) -> Dictionary:
	var person: Dictionary = _people[who]
	var result := {}
	for key in ["observations","misses"]:
		result[key] = person[key].filter(func(x): return x.at <= at if x.has("at") else x.seen <= at).duplicate(true)
	result.interrupts = person.interrupts.filter(func(t): return t <= at)
	return result

func save() -> Dictionary:
	return _people.duplicate(true)

func restore(data: Dictionary, at: int) -> bool:
	for id in _people:
		var row: Dictionary = data.get(id,{})
		if not row.has("tracks"):
			row = row.merged({"tracks":{}})
		if not row.has_all(_people[id].keys()) or row.last > at:
			return false
	_people = data.duplicate(true)
	for row in _people.values():
		row.get_or_add("tracks",{})
	return true
