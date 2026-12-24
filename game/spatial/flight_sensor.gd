extends RefCounted
## G3 measures a discrete sample on the closed physical cut. The displayed
## estimate comes from the instrument resolution, never the contact solver.
var _query
var _catalog := {}
var _contours: Callable

func install(query,profiles: Dictionary,contours: Callable) -> void:
	_query = query
	_catalog = profiles
	_contours = contours

func device(cut: Dictionary,item: String,profile: String,pose: Dictionary,protected_point: Vector3,prior: Dictionary,kinds: Array) -> Dictionary:
	var sensor: Dictionary = _catalog[profile].sensor
	var origin: Vector3 = pose.point+pose.basis*sensor.get("offset",Vector3.ZERO)
	if prior.at>=cut.at: return {"error":"missing_observation_span"}
	var relative: Vector3 = (protected_point-prior.point)/(float(cut.at-prior.at)*0.000001)
	return _observe(cut,item,profile,origin,-pose.basis.z,protected_point,kinds,"",relative)

func onboard(cut: Dictionary,branch: String,authorized := {}) -> Dictionary:
	var current: Dictionary = _contours.call(cut,branch)
	if not current.has("point"): return {"error":"missing_carrier"}
	if not current.has("seed"): return {"error":"unbound_instrument"}
	if authorized.is_empty(): return {"seed":current.seed}
	if authorized!=current.seed: return {"error":"changed_instrument"}
	return _follow(cut,branch,current)

func _follow(cut: Dictionary,branch: String,current: Dictionary) -> Dictionary:
	var signal_key: String = current.signal_lock
	var rule: Dictionary = _catalog[current.profile]
	var ahead: Vector3 = current.velocity.normalized()
	if ahead==Vector3.ZERO: return {"lost":true,"at":cut.at,"usable":cut.at,"until":cut.at}
	var read := _observe(cut,"",current.profile,current.point,ahead,current.point,rule.sensor.get("kinds",[]),branch)
	if read.has("error"): return read
	var selected := {}
	var best := -INF
	for row in read.signals:
		if signal_key!="" and signal_key!=row.signal: continue
		var score := ahead.dot(row.direction)
		if score>best:
			selected = row
			best = score
	if not selected.is_empty(): return selected
	return {"lost":true,"at":cut.at,"usable":cut.at+rule.sensor.get("latency",0),"until":cut.at+rule.sensor.get("validity",rule.sensor.period)}

func _observe(cut: Dictionary,item: String,profile: String,origin: Vector3,forward: Vector3,protect: Vector3,kinds: Array,own: String,drift := Vector3.ZERO) -> Dictionary:
	if _query.synchronize()!="" or _query.context().timeline.current.point!=cut: return {"error":"stale_sample"}
	var subjects: Dictionary = _contours.call(cut,"")
	if subjects.has("waiting"): return subjects
	if not subjects.has("tracks"): return {"error":"missing_contours"}
	var spec: Dictionary = _catalog[profile].sensor
	var size: float = spec.precision
	var tick: int = spec.period
	var step: float = spec.get("velocity_precision",size)
	var samples := []
	for body in subjects.tracks:
		var kind: String = _catalog[body.profile].kind
		if not spec.get("kinds",[]).is_empty() and kind not in spec.kinds: continue
		if body.id==own or (not kinds.is_empty() and kind not in kinds): continue
		var displacement: Vector3 = body.point-origin
		if displacement.length()>spec.range or displacement.normalized().dot(forward.normalized())<spec.get("cosine",-1.0): continue
		if not _query.reachable(item,"",origin,body.point,spec.range): continue
		var sensed := displacement.snapped(Vector3.ONE*size)
		if sensed==Vector3.ZERO: continue
		var relative := origin+sensed-protect
		var velocity: Vector3 = (body.velocity-drift).snapped(Vector3.ONE*step)
		var closure := -relative.normalized().dot(velocity)
		var distance := relative.length()
		var approaching := closure>0 and relative.dot(velocity)<0
		var early := 0.0
		var late := 0.0
		if approaching:
			early = maxf(0,distance-size)/(closure+step)
			if closure>step: late = (distance+size)/(closure-step)
		samples.append({"lost":false,"signal":body.signal,"direction":sensed.normalized(),
			"kind":kind,"distance":distance,"error":size,"at":cut.at,"usable":cut.at+spec.get("latency",0),
			"until":cut.at+spec.get("validity",tick),"approaching":approaching,"earliest":early})
		if closure>step: samples.back().latest = late
	samples.sort_custom(func(a,b):return a.signal<b.signal)
	return {"at":cut.at,"next":cut.at+tick,"signals":samples}
