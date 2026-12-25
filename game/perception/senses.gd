extends RefCounted
## Physical evidence is private. Resolved features are the only part exported.
const Measure = preload("sensitivity.gd")
var _actor: String
var _p: Dictionary
var _ports: Dictionary
var _probe
var _conditions := {}
var _effort := []
var cues := []
var omissions := []
var fault := ""

func _init(actor: String, profile: Dictionary, ports: Dictionary, probe) -> void:
	_actor = actor
	_p = profile
	_ports = ports
	_probe = probe

func _condition(cut: Dictionary) -> Dictionary:
	var key := str([cut.seq, cut.at])
	if not _conditions.has(key):
		var state: Dictionary = _ports.conditions.call(_actor, cut)
		if state.status != "ok":
			fault = "E2/" + state.status
			return {"awake": false}
		for item in _effort:
			if item.from <= cut.at and item.to >= cut.at:
				state.load += item.data.intensity
		_conditions[key] = state
	return _conditions[key]

func _omit(at: int, cause: String, proof: Array) -> void:
	omissions.append({"at": at, "reason": cause, "proof": proof})

func _cue(sense: String, first: int, last: int, level: float, state: Dictionary, proof: Array, delta := Vector3.ZERO, offset := Vector3.ZERO) -> Dictionary:
	var channel: Dictionary = _p.channels[sense]
	var strength := Measure.strength(_p,state,sense,level)
	if strength < 1:
		_omit(first, "below_threshold", proof)
		return {}
	var local := delta
	var coord := Measure.location(_p,sense,strength,local,offset)
	var heading: Vector3 = state.focus.get("direction", Vector3.FORWARD)
	var alignment := heading.dot(local.normalized())
	var region := str(local.normalized().snapped(Vector3.ONE * channel.resolution))
	return {"sense": sense, "from": first, "to": last, "level": strength, "features": [],
		"location": coord, "proof": proof, "cause": [], "region": region, "alignment": alignment,
		"load": state.load, "focus": state.focus, "source": "direct", "experience": ""}

static func _detail(cue: Dictionary, kind: String, value, accuracy: String, exposure := 0) -> void:
	var part := {"kind": kind, "value": value, "precision": accuracy, "exposure": exposure}
	if not cue.features.has(part):
		cue.features.append(part)

func feedback(items: Array, run: String, receipts: Dictionary) -> void:
	for item in items:
		if item.form == "effort":
			_effort.append(item)
	for item in items:
		if item.form == "receipt":
			receipts[JSON.stringify(item.data.ref)] = item
			continue
		var state := _condition({"at": item.to, "seq": item.seq, "run": run})
		var proof := [item.owner, item.branch, item.root, item.effect]
		if not state.awake:
			_omit(item.to, "unconscious", proof)
			continue
		var level: float = item.data.get("intensity", _p.channels.body.get("feedback", 1.0))
		var cue := _cue("body",item.from,item.to,level,state,proof)
		if cue.is_empty():
			continue
		cue.cause = [item.root, item.effect]
		cue.contact = [item.from, item.to]
		cue.experience = "assistance" if item.form == "assisted" else "action"
		cue.region = item.form
		if item.has("trace") and cue.level>=_p.channels.body.detail: cue.action_trace = item.trace
		if item.data.has("signal_cue") and cue.level>=_p.channels.body.detail:
			cue.signal_cue = item.data.signal_cue
			if cue.signal_cue.has("direction"): _detail(cue,"pointing",cue.signal_cue.direction,"resolved")
			_detail(cue,"gesture",cue.signal_cue.signal,"resolved")
		_detail(cue, "sensation", item.form, "felt")
		if item.form == "motion":
			_detail(cue, "travel", snappedf(item.data.distance, _p.precision), "approximate")
			if item.data.finished:
				_detail(cue, "movement_ended", true, "felt")
		cues.append(cue)

func _light(sample: Dictionary, cut: Dictionary, key: Array, state: Dictionary, complete: bool) -> Dictionary:
	if sample.has("medium"):
		key[0] = "medium"
		var smoke := _cue("light",cut.at,cut.at,sample.level,state,key,sample.direction*sample.bounds[0],sample.origin)
		if not smoke.is_empty():
			smoke.ticket = null
			_detail(smoke,"smoke",{"bearing":sample.direction,"range":sample.bounds},"approximate")
		return smoke
	if sample.get("obscured",false): return {}
	if sample.surface.is_empty():
		_probe.gaps.append({"at": cut.at, "reason": "missing_surface"})
		return {}
	var best := {}
	var valid_rays := []
	var climate: Dictionary = sample.climate
	for ray in sample.rays:
		if not ray.has("transmission"):
			_probe.gaps.append({"at": cut.at, "reason": "missing_medium"})
			complete = false
			continue
		var delta: Vector3 = ray.position - sample.origin
		var distance := maxf(_p.precision, delta.length())
		var light := Measure.reflected(_p,climate,ray.transmission,distance)
		var exposure := Measure.strength(_p,state,"light",light)
		if exposure < 1:
			continue
		valid_rays.append({"ray": ray, "distance": distance, "exposure": exposure})
		if best.is_empty() or exposure > best.level:
			best = _cue("light", cut.at, cut.at, light, state, key, delta, sample.origin)
	if best.is_empty():
		return {}
	var visible_points := []
	for hit in valid_rays: visible_points.append(hit.ray.position)
	best.exposed = visible_points
	best.ticket = sample.ticket
	var seen := []
	var names := []
	for feature in sample.surface.features:
		for hit in valid_rays:
			if feature.has("normal") and feature.normal.dot(hit.ray.normal) < feature.get("facing", 0.9):
				continue
			if feature.kind=="control" and feature.has("area") and not feature.area.grow(_p.precision).has_point(feature.local*hit.ray.position): continue
			if feature.has("center") and hit.ray.position.distance_to(feature.center) > feature.size * 0.5:
				continue
			var angular: float = feature.size / hit.distance
			var clarity: float = angular * sqrt(hit.exposure) * feature.get("contrast", 1.0)
			if clarity < feature.get("resolution", _p.channels.light.resolution):
				continue
			if feature.get("skill", "") != "" and not feature.skill in _p.get("literacy", []):
				continue
			if feature.kind=="control":
				if not feature.value is String or feature.value.is_empty(): continue
				var visible := Measure.location(_p,"light",hit.exposure,hit.ray.position-sample.origin,sample.origin)
				if visible.is_empty(): continue
				var surface: Dictionary = feature.duplicate()
				surface.value = {"label":feature.value,"location":visible}
				seen.append(surface)
				names.append(feature.value)
				break
			seen.append(feature)
			if feature.kind != "instrument":
				names.append(feature.value)
			break
	for feature in seen:
		var recognized := true
		for need in feature.get("requires", []):
			if not names.has(need):
				recognized = false
		if recognized:
			_detail(best, feature.kind, feature.value, "resolved", feature.get("exposure", 0))
	# Negative claims describe only a sampled, visible patch. No room or
	# connection is inferred from a clear path to that patch.
	if complete and sample.contact != "uncertain" and state.focus.get("scan", false) and not best.location.is_empty() and valid_rays.size() >= 2:
		best.patch = {"extent": _p.spacing, "samples": []}
		for hit in valid_rays:
			var spot: Vector3 = hit.ray.position.snapped(Vector3.ONE * best.location.error)
			if hit.ray.transmission == 1.0 and not best.patch.samples.has(spot):
				best.patch.samples.append(spot)
	return best

func vision(frames: Array) -> void:
	frames.sort_custom(func(a, b): return a.cut.at < b.cut.at or a.cut.at == b.cut.at and a.cut.seq < b.cut.seq)
	var tracking := {}
	for frame in frames:
		var state := _condition(frame.cut)
		var key := JSON.stringify(frame.surface)
		var proof := ["surface", frame.surface, frame.cut.seq, frame.cut.at]
		var cue := _light(frame.sample, frame.cut, proof, state, frame.complete) if state.awake else {}
		if cue.is_empty():
			tracking.erase(key)
			_omit(frame.cut.at, "obscured" if state.awake else "unconscious", proof)
			continue
		var previous: Dictionary = tracking.get(key, {})
		if not previous.is_empty() and previous.to >= frame.sample.enter and previous.focus == cue.focus and previous.load == cue.load:
			if not previous.location.is_empty() and not cue.location.is_empty():
				var shift: Vector3 = cue.location.relative - previous.location.relative
				var error: float = cue.location.error + previous.location.error
				if shift.length() > error and previous.to < cue.to:
					_detail(cue, "relative_shift", shift.snapped(Vector3.ONE * error), "approximate")
			# Newly visible fine features cannot inherit time from an earlier occluded sample.
			for feature in cue.features:
				if not previous.features.has(feature):
					feature.exposure = maxi(feature.exposure, cue.to - previous.to)
			cue.from = previous.to
			# Equal local features are one exposure. The observer's world
			# frame can still change between these samples.
			var same := true
			for property in ["features","location","level","alignment","region","patch","exposed"]:
				if cue.get(property)!=previous.get(property):
					same = false
					break
			if same:
				if previous.to < cue.to:
					previous.get_or_add("frames",[]).append({"to":previous.to,"proof":previous.proof,"ticket":previous.ticket})
				previous.to = cue.to
				previous.proof = proof
				previous.ticket = cue.ticket
				continue
		tracking[key] = cue
		cues.append(cue)

# Compare the actual observer and the intervening materials on either side
# of a publication. Continuous distance attenuation is sampled separately.
func _changed(reader,prior: Dictionary,part: Dictionary,run: String) -> bool:
	var a := {"at":prior.to,"seq":prior.seq,"run":run}
	var b := {"at":part.from,"seq":part.seq,"run":run}
	var left := _condition(a)
	var right := _condition(b)
	if left.awake!=right.awake: return true
	if not left.awake: return false
	for key in ["gain","focus","load","eye"]:
		if left[key]!=right[key]: return true
	var before: Dictionary = _probe.path(reader,prior.item,a)
	var after: Dictionary = _probe.path(reader,part.item,b)
	# Never integrate across an unavailable old propagation path.
	if before.has("closed_gap") or after.has("closed_gap"): return true
	var result: Dictionary = _ports.changed.call(reader,prior.item.ref,a,part.item.ref,b)
	if result.has("error"):
		fault = "E2/"+result.error
		return false
	return result.changed

# A stream can cross more than one attention period. Keep onset independent
# of effect ordinals. The active listener is the only owner of this progress.
static func _unpaid(parts: Array, floor_at: int, progress: Dictionary) -> Array:
	parts.sort_custom(func(a,b): return a.from<b.from)
	var item: Dictionary = parts.front().item
	var flow: String = item.get("flow","")
	var prior: Dictionary = progress.get(flow,{})
	var paid: int = maxi(floor_at,prior.get("to",floor_at)) if flow!="" else (-1 if item.data.has("sentence") or item.data.get("interrupted",false) else floor_at-1)
	var onset: int = prior.get("start",paid+1)
	for part in parts:
		part.first = maxi(part.from,paid+1)
		if part.first>part.to: continue
		if part.first>paid+1 or prior.get("to",-1)!=paid: onset = part.first
		part.start = onset
		paid = part.to
		prior = {"start":onset,"to":paid}
		if flow!="": progress[flow] = prior
	return parts

func _exposure(reader, parts: Array, run: String, receipts: Dictionary, floor_at: int, progress: Dictionary) -> void:
	var stretches := []
	var item: Dictionary = parts.front().item
	var flow: String = item.get("flow","")
	var moving := not flow.is_empty()
	for part in _unpaid(parts,floor_at,progress):
		if not part.has("start"):
			if not moving: _omit(part.to,"late",item.ref)
			continue
		var boundary: bool = stretches.is_empty() or stretches.back().start!=part.start or stretches.back().data!=part.item.data
		if not boundary and item.kind!="body":
			var preceding: Dictionary = stretches.back().slices.back()
			boundary = _changed(reader,preceding,part,run)
		if boundary: stretches.append({"from":part.first,"start":part.start,"data":part.item.data,"slices":[]})
		var span: Dictionary = stretches.back()
		span.slices.append(part)
		span.to = part.to
	for span in stretches:
		var left: int = span.from
		var i := 0
		while left<=span.to:
			var right := mini(span.to,left+_p.period-1)
			var mid := left+((right-left)>>1)
			# Include the middle of a pass, where the listener may be
			# closest. The three samples cover disjoint portions of time.
			var samples := [left]
			if moving and mid>left: samples.append(mid)
			if item.kind!="body" and right>left: samples.append(right)
			var begin := left
			for j in samples.size():
				var at: int = samples[j]
				while span.slices[i].to<at: i += 1
				var piece: Dictionary = span.slices[i]
				var end: int = right if j+1==samples.size() else at+((samples[j+1]-at)>>1)
				var count := cues.size()
				_signal(reader,piece.item,begin,end,{"at":at,"seq":piece.seq,"run":run},receipts)
				if moving and cues.size()>count:
					var cue: Dictionary = cues.back()
					cue.proof.append([piece.seq,at])
					cue.cause = ["passage",flow]
					cue.contact = [span.start]
					cue.stream = JSON.stringify([flow,span.start])
					cue.integral = true
				begin = end+1
			left = right+1

static func _streams(items: Array) -> Dictionary:
	var streams := {}
	for item in items:
		var parts: Array = streams.get_or_add(item.get("flow",JSON.stringify(item.ref)),[])
		for segment in item.contacts:
			parts.append({"from":segment.from,"to":segment.to,"seq":segment.seq,"item":item})
	return streams

# The original exposure is checked without judging direction, clarity,
# attention or memory for a second time.
static func paid_intervals(items: Array, floor_at: int, through: int, progress: Dictionary) -> void:
	for parts in _streams(items).values():
		if parts.front().item.has("flow"): _unpaid(parts,floor_at,progress)
	_expire(progress,through)

func signals(reader, items: Array, receipts: Dictionary, floor_at: int, attention: Dictionary, through: int) -> void:
	var run: String = reader.cursor.call().run
	var streams := _streams(items)
	var actual: Dictionary = attention.get_or_add("passages",{})
	for parts in streams.values(): _exposure(reader,parts,run,receipts,floor_at,actual)
	_expire(actual,through)

static func _expire(actual: Dictionary, through: int) -> void:
	for flow in actual.keys():
		if actual[flow].to<through: actual.erase(flow)

func _signal(reader, item: Dictionary, first: int, last: int, cut: Dictionary, receipts: Dictionary) -> void:
	var state := _condition(cut)
	var proof := ["pulse", item.ref, item.branch, item.root, item.effect]
	if not state.awake:
		_omit(first, "unconscious", proof)
		return
	var data: Dictionary = item.data
	var sense: String = item.kind
	var intensity = data.get("intensity", data.get("force"))
	if not (intensity is int or intensity is float):
		_probe.gaps.append({"at": first, "reason": "missing_intensity", "ref": item.ref})
		return
	var level: float = intensity
	var delta := Vector3.ZERO
	var ray := {}
	if sense != "body":
		if sense == "vibration" and not data.get("medium") in state.climate.media:
			_omit(first, "no_support", proof)
			return
		ray = _probe.path(reader, item, cut)
		if ray.is_empty() or ray.has("closed_gap"):
			_omit(first, "no_path", proof)
			return
		if ray.has("below_threshold"):
			_omit(first,"below_threshold",proof)
			return
		delta = ray.delta
		if sense == "light" and delta.length() > 0:
			var look: Vector3 = state.focus.get("direction", Vector3.FORWARD)
			if look.angle_to(delta) > _p.half_angle:
				return
		level = Measure.signal_level(sense,level,ray.transmission,delta.length(),state.climate)
	else:
		level *= state.gain.get(data.get("area", ""), 1.0)
		if item.get("touch",{}).get("actor")==_actor and item.touch.get("relative") is Vector3:
			delta = item.touch.relative
	var eye: Vector3 = state.eye if sense=="light" else Vector3.ZERO
	var cue := _cue(sense, first, last, level, state, proof, delta,eye)
	if cue.is_empty():
		return
	if not ray.is_empty(): cue.ticket = ray.ticket
	cue.cause = [item.root, item.effect]
	cue.contact = [item.segment[0], item.segment[1]]
	cue.experience = "shock" if cue.level >= _p.capture else ("contact" if sense == "body" else "")
	var audible := {"body": ["sensation", "area"], "sound": ["timbre", "rhythm"],
		"light": ["colour", "mark"], "vibration": ["rhythm"]}
	for field in audible[sense]:
		if data.get(field) is String and cue.level >= _p.channels[sense].detail:
			_detail(cue, field, data[field], "resolved")
	if sense=="body" and item.get("touch",{}).get("actor")==_actor:
		if cue.level>=_p.channels.body.detail and cue.location.has("relative") and item.touch.get("label","")!="":
			_detail(cue,"control",{"label":item.touch.label,"location":cue.location.duplicate()},"tactile")
			cue.touch_frame = {"seq":item.touch.seq,"at":item.touch.at}
		# Feedback was collected first. A matching effort proves the
		# effort alone. Fold it into the actually received contact.
		for prior in cues:
			if prior.get("region")!="effort" or prior.cause!=cue.cause or prior.proof.front()!="E3": continue
			if prior.to<first or prior.from>last: continue
			for feature in prior.features:
				if feature not in cue.features: cue.features.append(feature)
			if prior.has("action_trace"): cue.action_trace = prior.action_trace
			cues.erase(prior)
			break
	if sense=="body" and data.has("action_trace") and cue.level>=_p.channels.body.detail:
		cue.action_trace = data.action_trace
	if data.has("signal_cue") and cue.level>=_p.channels[sense].detail:
		cue.signal_cue = data.signal_cue
		if sense in ["light","body"] and cue.signal_cue.has("direction"):
			_detail(cue,"pointing",cue.signal_cue.direction,"resolved",data.get("exposure",0))
		_detail(cue,"gesture",data.signal_cue.signal,"resolved",data.get("exposure",0))
	if sense=="body" and data.has("examination") and cue.level>=_p.channels.body.detail:
		for sign in data.examination:
			var feature = data.examination[sign]
			if feature is Dictionary and feature.get("value") is String and cue.level>=feature.get("minimum",_p.channels.body.detail):
				_detail(cue,"finding",feature.value,"felt")
				if sign=="unresponsive" and data.has("examined") and cue.has("action_trace"):
					cue.action_trace.unresponsive = {"subject":data.examined,"finding":feature.value}
	if sense=="sound" and cue.level>=_p.channels.sound.detail and data.has("sentence"):
		var speech: Dictionary = data.sentence
		if speech.get("version")==1 and speech.from==item.segment[0] and speech.to==item.segment[1]:
			cue.features.append({"kind":"utterance","value":speech,"precision":"heard","exposure":0})
	# A display contributes a recognition marker, never the underlying text.
	# Attention can suppress it like any other feature before it reaches P11.
	if data.has("contact") and cue.level >= _p.channels[sense].detail:
		if data.get("skill","") == "" or data.skill in _p.get("literacy",[]):
			_detail(cue,"contact_marker",{"token":data.contact,"effect":item.effect,"precision":"resolved"},"resolved")
	var receipt: Dictionary = receipts.get(JSON.stringify(item.ref), {})
	if not receipt.is_empty() and receipt.from <= last and receipt.to >= first and cue.level >= _p.channels[sense].detail:
		_detail(cue, "receipt", receipt.data.medium, "observed")
	cues.append(cue)
