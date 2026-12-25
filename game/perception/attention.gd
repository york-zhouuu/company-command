extends RefCounted
## Time and resources here are personal. There is no input for allegiance,
## mission value, AI preferences or arrival order.
var _p: Dictionary
var _state: Dictionary
var noticed := []
var missed := []
var _heard := {}

# Only uninterrupted, intelligible exposure to this very utterance qualifies.
# The receipt stays internal. No placeholder reveals a missing sentence.
func _listen(cue: Dictionary, speech: Dictionary, details: Array) -> void:
	if cue.source!="direct" or not cue.get("related",[]).is_empty(): return
	var id := JSON.stringify([cue.proof,speech.receipt])
	var next: int = _heard.get(id,speech.from)
	if cue.from>next or cue.to<next: return
	_heard[id] = cue.to+1
	if cue.to>=speech.to:
		details.append({"kind":"sentence","precision":"heard","value":speech.text,
			"medium":"recording" if speech.recording else "live","from":speech.from,"to":speech.to})
		cue.heard = speech.receipt

func _init(profile: Dictionary, state: Dictionary) -> void:
	_p = profile
	_state = state

func _drop(cue: Dictionary, reason: String) -> void:
	missed.append({"at": cue.to, "proof": cue.proof, "reason": reason})

func _mask(cues: Array) -> Array:
	var result := []
	for cue in cues:
		if not cue.sense in ["sound", "vibration"]:
			result.append(cue)
			continue
		var noise := 0.0
		var indistinct := false
		for other in cues:
			if is_same(other, cue) or other.sense != cue.sense or other.to < cue.from or other.from > cue.to:
				continue
			noise += other.level
			if cue.region == other.region and other.level * _p.mask_ratio >= cue.level:
				indistinct = true
		if noise > cue.level * _p.mask_ratio:
			_drop(cue, "masked")
			continue
		var audible: Dictionary = cue.duplicate(true)
		if noise >= cue.level / _p.mask_ratio:
			audible.features.clear()
		if indistinct:
			audible.features.clear()
			audible.source = "mixed"
			audible.cause = []
			audible.location = {}
		result.append(audible)
	return result

func _pool(cues: Array) -> Array:
	var groups := {}
	for cue in _mask(cues):
		# Keep simultaneous visual evidence within B2. Merging a flash and the
		# visible operator into one impression must not erase their attribution.
		if cue.sense=="light" and cue.source=="direct" and cue.proof[0] in ["pulse","surface"]:
			cue.visual = [{"ticket":cue.ticket,"proof":cue.proof,"place":cue.location,"features":cue.features.duplicate()}]
		# A visual sample closes its exposure. Tactile coordinates refer
		# to the instant of actual contact, before its publication.
		if cue.source=="direct":
			for feature in cue.features:
				if feature.kind!="control": continue
				var frame: Dictionary = cue.get("touch_frame",{})
				if cue.proof[0]=="surface": frame = {"at":cue.proof[3],"seq":cue.proof[2]}
				if frame.is_empty(): continue
				cue.get_or_add("control_samples",[]).append({"value":feature.value,"seq":frame.seq,"at":frame.at,"exposure":feature.exposure})
		if cue.has("stream") and cue.experience=="shock": cue.shocks = [cue.stream]
		# A layer and a surface cannot lend one another a location ticket.
		var key := JSON.stringify([cue.sense, cue.region,"medium"]) if cue.proof[0]=="medium" else JSON.stringify([cue.sense, cue.region])
		# Samples at the same resolution are one impression. Never reveal
		# object counts from pieces or traces that cannot be separated.
		var prior: Dictionary = groups.get(key, {})
		if prior.is_empty():
			cue.track = cue.get("stream",key)
			cue.duration = cue.to - cue.from + int(cue.get("integral",false))
			groups[key] = cue
			continue
		for field in ["action_trace","signal_cue"]:
			if prior.get(field)!=cue.get(field): prior.erase(field)
		if cue.has("shocks"): prior.get_or_add("shocks",[]).append_array(cue.shocks)
		if cue.has("stream") and not prior.has("stream") and not prior.has("multiple_streams"):
			prior.stream = cue.stream
			prior.track = cue.stream
		elif cue.has("stream") and prior.get("stream")!=cue.stream:
			prior.erase("stream")
			prior.multiple_streams = true
			prior.track = key
		# All cues in this competition have the same slice endpoints.
		prior.duration = maxi(prior.duration,cue.to-cue.from+int(cue.get("integral",false)))
		prior.from = mini(prior.from, cue.from)
		prior.to = maxi(prior.to, cue.to)
		prior.level = maxf(prior.level, cue.level)
		prior.load = maxf(prior.load, cue.load)
		if cue.source == "mixed" or prior.source == "mixed":
			prior.source = "mixed"
			prior.cause = []
			prior.location = {}
			prior.features.clear()
		else:
			for part in cue.features:
				if not prior.features.has(part):
					prior.features.append(part)
		if cue.source == "direct" and prior.source == "direct" and prior.proof[0] == "surface" and cue.proof[0] == "surface" and prior.proof[1] != cue.proof[1]:
			prior.features = prior.features.filter(func(detail): return cue.features.has(detail))
			prior.erase("patch")
			prior.erase("exposed")
			prior.source = "mixed"
		if prior.cause != cue.cause and not prior.cause.is_empty():
			prior.cause = []
		if prior.experience.is_empty() or cue.experience == "shock":
			prior.experience = cue.experience
		if prior.source == "direct" and cue.has("patch"):
			prior.patch = cue.patch
		if cue.has("control_samples"): prior.get_or_add("control_samples",[]).append_array(cue.control_samples)
		if cue.has("visual"): prior.get_or_add("visual",[]).append_array(cue.visual)
		prior.get_or_add("related", []).append(cue.proof)
	return groups.values()

func _rank(cue: Dictionary) -> void:
	var held: Dictionary = _state.held.get(cue.track, {})
	var duration: int = held.get("duration", 0) if held.get("until", -1) >= cue.from else 0
	cue.invested = duration + cue.duration
	cue.cost = _p.channels[cue.sense].cost
	cue.sudden = cue.original[0] == cue.from and cue.level >= _p.capture and held.get("level", 0) < _p.capture
	if cue.has("stream"):
		var levels: Dictionary = _state.get_or_add("stream_levels",{})
		var level: Dictionary = levels.get(cue.track,{})
		cue.sudden = cue.level>=_p.capture and (level.get("to",-1)+1!=cue.from or level.get("level",0)<_p.capture)
		levels[cue.track] = {"level":cue.level,"to":cue.to}
	cue.priority = 3 if cue.sudden else (2 if duration > 0 else (1 if cue.focus.get("sense") == cue.sense else 0))
	cue.score = [cue.priority, cue.level, duration, cue.alignment]

static func _before(a: Dictionary, b: Dictionary) -> bool:
	for i in a.score.size():
		if a.score[i] != b.score[i]:
			return a.score[i] > b.score[i]
	return false

# A time slice uses the sample that closed its portion of the exposure.
# Sample boundaries themselves do not create new attention opportunities.
static func _portion(cue: Dictionary, right: int) -> Dictionary:
	if not cue.has("frames"): return cue.duplicate(true)
	var part := cue.duplicate()
	part.erase("frames")
	var frames: Array = cue.frames
	var index := frames.bsearch_custom(right,func(frame, at): return frame.to < at)
	if index < frames.size():
		part.ticket = frames[index].ticket
		part.proof = frames[index].proof
	return part.duplicate(true)

func resolve(cues: Array, now: int, awake: bool) -> void:
	# A sudden sound may take the rest of an utterance, never its past.
	# Split at physical onsets, offsets and recovery, independent of paging.
	var events := {}
	for cue in cues:
		events.get_or_add(cue.from, []).append(cue)
		events.get_or_add(cue.to + 1, [])
		if cue.level >= _p.capture:
			events.get_or_add(cue.to + _p.hold + _p.recovery, [])
	if _state.recover > 0:
		events.get_or_add(_state.recover, [])
	var edges := events.keys()
	edges.sort()
	var active := []
	for i in range(1, edges.size()):
		var left: int = edges[i - 1]
		var right: int = edges[i] - 1
		active = active.filter(func(c): return c.to >= left)
		active.append_array(events[left])
		if active.is_empty():
			continue
		var portion := []
		for cue in active:
			var slice := _portion(cue,right)
			slice.from = left
			slice.to = right
			slice.original = [cue.from, cue.to]
			if slice.features.any(func(f): return f.has("end")):
				slice.features = slice.features.filter(func(f): return not f.has("end") or f.end >= left and f.end <= right)
			portion.append(slice)
		_compete(portion, now)
	for stream in _state.get("stream_levels",{}).keys():
		if _state.stream_levels[stream].to<now or not awake: _state.stream_levels.erase(stream)
	if not awake:
		_state.held.clear()
		_state.recover = 0
	else:
		for track in _state.held.keys():
			if _state.held[track].until < now:
				_state.held.erase(track)

func _compete(cues: Array, now: int) -> void:
	var contenders := []
	for cue in _pool(cues):
		_rank(cue)
		if cue.sense in cue.focus.get("ignore", []) and not cue.sudden:
			_drop(cue, "ignored")
			continue
		contenders.append(cue)
	contenders.sort_custom(_before)
	var available: float = _p.capacity
	var held := {}
	var i := 0
	while i < contenders.size():
		var j := i + 1
		var first: Dictionary = contenders[i]
		var cost: float = first.cost
		while j < contenders.size() and contenders[j].score == first.score:
			cost += contenders[j].cost
			j += 1
		var burden: float = first.load
		for index in range(i + 1, j):
			burden = maxf(burden, contenders[index].load)
		var budget: float = available if first.sudden else available / (1.0 + burden)
		if first.sudden:
			_state.recover = maxi(_state.recover, first.original[1] + _p.hold + _p.recovery)
		for n in range(i, j):
			var cue: Dictionary = contenders[n]
			if cue.level < _p.capture and cue.from < _state.recover:
				_drop(cue, "attention_shift")
				continue
			if budget < cost:
				_drop(cue, "competition")
				continue
			held[cue.track] = {"duration": cue.invested, "until": cue.to + _p.hold, "level": cue.level}
			var integration: int = _p.channels[cue.sense].integration
			for detail in cue.features:
				if detail.kind=="utterance" and cue.invested<integration and cue.to<detail.value.to:
					_listen(cue,detail.value,[])
			if cue.level < _p.capture and cue.invested < integration:
				_drop(cue, "short_exposure")
				continue
			var details := []
			var contacts := []
			for feature in cue.features:
				if feature.exposure <= cue.invested and (not feature.has("start") or cue.to - cue.invested <= feature.start):
					if feature.kind=="utterance":
						_listen(cue,feature.value,details)
						continue
					if feature.kind == "contact_marker":
						contacts.append(feature.value)
						continue
					var resolved: Dictionary = feature.duplicate(true)
					resolved.erase("exposure")
					resolved.erase("end")
					resolved.erase("start")
					details.append(resolved)
			if cue.has("patch") and cue.patch.samples.size() >= 2 and cue.invested >= integration:
				details.append({"kind": "clear_sightlines", "value": cue.patch.samples, "precision": "sampled_only"})
			var material := {"from": cue.from, "to": cue.to, "formed": cue.to, "available": now, "sense": cue.sense, "source": cue.source,
				"location": cue.location, "features": details, "limits": ["sampled_only"] if not details.is_empty() else ["unresolved"], "resolution": "impression" if details.is_empty() else "partial"}
			# Keep the observer frame with the recognised control, not the
			# end of the window. The surface address never leaves perception.
			if cue.source=="direct":
				for detail in details:
					if detail.kind!="control": continue
					for sample in cue.get("control_samples",[]):
						if sample.exposure<=cue.invested and sample.value==detail.value:
							material.get_or_add("control_samples",[]).append({"value":detail.value.duplicate(true),"seq":sample.seq,"at":sample.at})
							break
			var visual := []
			if cue.source=="direct" and cue.has("visual") and not cue.get("related",[]).is_empty():
				for sample in cue.visual:
					for f in sample.features:
						if f.exposure>cue.invested or f.kind in ["instrument","contact_marker","travel","relative_shift"]: continue
						if details.any(func(detail): return detail.kind==f.kind and detail.value==f.value):
							visual.append({"ticket":sample.ticket,"proof":sample.proof,"place":sample.place})
							break
			if cue.has("action_trace") and details.any(func(d):return d.kind in ["sensation","finding","travel","movement_ended"]):
				material.action_trace = cue.action_trace.duplicate(true)
				if not details.any(func(d):return d.kind=="finding" and d.value==cue.action_trace.get("unresponsive",{}).get("finding")):
					material.action_trace.erase("unresponsive")
			if cue.has("signal_cue") and cue.source=="direct" and cue.get("related",[]).is_empty() and details.any(func(d):return d.kind=="gesture" and d.value==cue.signal_cue.signal):
				if not cue.signal_cue.has("slot") or details.any(func(d):return d.kind=="pointing" and d.value==cue.signal_cue.get("direction")):
					material.signal_cue = cue.signal_cue.duplicate(true)
			noticed.append({"ticket":cue.get("ticket"),"visual":visual,"exposed":cue.get("exposed",[]),"heard":cue.get("heard",[]),"contacts":contacts,"contact": cue.get("contact", cue.original), "material": material, "proof": cue.proof, "related": cue.get("related", []),
				"cause": cue.cause, "shocks":cue.get("shocks",[]), "experience": cue.experience, "degree": "strong" if cue.level >= _p.capture else "felt"})
			available -= cue.cost
		i = j
	for key in _state.held:
		if not held.has(key) and _state.held[key].until >= now:
			held[key] = _state.held[key]
	_state.held = held
