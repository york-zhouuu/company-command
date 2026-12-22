extends RefCounted
## Physical evidence is private. Resolved features are the only part exported.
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

func _cue(sense: String, first: int, last: int, level: float, state: Dictionary, proof: Array, delta := Vector3.ZERO) -> Dictionary:
	var channel: Dictionary = _p.channels[sense]
	var strength: float = level * state.gain.get(sense, 1.0) / channel.threshold
	if strength < 1:
		_omit(first, "below_threshold", proof)
		return {}
	var local: Vector3 = state.frame.inverse() * delta
	var precision: float = _p.precision * maxf(1.0, ceilf(local.length() * channel.resolution / (sqrt(strength) * _p.precision)))
	var coord := {}
	if local.length() > precision:
		coord = {"relative": local.snapped(Vector3.ONE * precision), "error": precision, "frame": "self"}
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
		var cue := _cue("body", item.from, item.to, level, state, proof)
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
	if sample.surface.is_empty():
		_probe.gaps.append({"at": cut.at, "reason": "missing_surface"})
		return {}
	var best := {}
	var valid_rays := []
	var climate: Dictionary = state.climate
	for ray in sample.rays:
		if not ray.has("transmission"):
			_probe.gaps.append({"at": cut.at, "reason": "missing_medium"})
			complete = false
			continue
		var delta: Vector3 = ray.position - sample.origin
		var distance := maxf(_p.precision, delta.length())
		var light: float = climate.brightness * ray.transmission * exp(-climate.extinction * distance)
		var exposure: float = light * state.gain.get("light", 1.0) / _p.channels.light.threshold
		if exposure < 1:
			continue
		valid_rays.append({"ray": ray, "distance": distance, "exposure": exposure})
		if best.is_empty() or exposure > best.level:
			best = _cue("light", cut.at, cut.at, light, state, key, delta)
	if best.is_empty():
		return {}
	var visible_points := []
	for hit in valid_rays: visible_points.append(hit.ray.position)
	best.exposed = visible_points
	var seen := []
	var names := []
	for feature in sample.surface.features:
		for hit in valid_rays:
			if feature.has("normal") and feature.normal.dot(hit.ray.normal) < feature.get("facing", 0.9):
				continue
			if feature.has("center") and hit.ray.position.distance_to(feature.center) > feature.size * 0.5:
				continue
			var angular: float = feature.size / hit.distance
			var clarity: float = angular * sqrt(hit.exposure) * feature.get("contrast", 1.0)
			if clarity < feature.get("resolution", _p.channels.light.resolution):
				continue
			if feature.get("skill", "") != "" and not feature.skill in _p.get("literacy", []):
				continue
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
			var delta: Vector3 = state.frame.inverse() * (hit.ray.position - sample.origin)
			var spot := delta.snapped(Vector3.ONE * best.location.error)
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
			if previous.to == cue.to and previous.features == cue.features:
				continue
		tracking[key] = cue
		cues.append(cue)

func signals(reader, items: Array, receipts: Dictionary, floor_at: int) -> void:
	var run: String = reader.cursor().run
	for item in items:
		for segment in item.contacts:
			var begin: int = segment.from if item.data.has("sentence") else maxi(floor_at, segment.from)
			if begin > segment.to:
				_omit(segment.to, "late", item.ref)
				continue
			while begin <= segment.to:
				var finish := mini(segment.to, begin + _p.period - 1)
				if item.kind != "body" and begin < finish:
					# Use a separate authorized path at either end of a moving contact.
					var middle: int = begin + ((finish - begin) >> 1)
					_signal(reader, item, begin, middle, {"at": begin, "seq": segment.seq, "run": run}, receipts)
					_signal(reader, item, middle + 1, finish, {"at": finish, "seq": segment.seq, "run": run}, receipts)
					begin = finish + 1
					continue
				_signal(reader, item, begin, finish, {"at": begin, "seq": segment.seq, "run": run}, receipts)
				begin = finish + 1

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
	if sense != "body":
		if sense == "vibration" and not data.get("medium") in state.climate.media:
			_omit(first, "no_support", proof)
			return
		var ray: Dictionary = _probe.path(reader, item, cut)
		if ray.is_empty():
			_omit(first, "no_path", proof)
			return
		delta = item.position - ray.origin
		if sense == "light" and delta.length() > 0:
			var look: Vector3 = state.frame * state.focus.get("direction", Vector3.FORWARD)
			if look.angle_to(delta) > _p.half_angle:
				return
		level *= ray.transmission / (1.0 + delta.length_squared())
		if sense == "sound":
			level /= 1.0 + state.climate.noise
		if sense == "light":
			level *= exp(-state.climate.extinction * delta.length())
	else:
		level *= state.gain.get(data.get("area", ""), 1.0)
	var cue := _cue(sense, first, last, level, state, proof, delta)
	if cue.is_empty():
		return
	cue.cause = [item.root, item.effect]
	cue.contact = [item.segment[0], item.segment[1]]
	cue.experience = "shock" if cue.level >= _p.capture else ("contact" if sense == "body" else "")
	var audible := {"body": ["sensation", "area"], "sound": ["timbre", "rhythm"],
		"light": ["colour", "mark"], "vibration": ["rhythm"]}
	for field in audible[sense]:
		if data.get(field) is String and cue.level >= _p.channels[sense].detail:
			_detail(cue, field, data[field], "resolved")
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
