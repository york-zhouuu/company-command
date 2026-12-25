extends RefCounted
## A candidate receives a lease, never a second working set or a dispatch permit.
const Lane = preload("lane.gd")
static var _lanes := {}
static var _bundle := {}
static var _holders := {}
static var _retiring := []
static var _gate := Mutex.new()
static var _order := [0]
static var _sealed := false
static var _selected := ""
static var _aux := "unconfigured"
static var _deadline := 0
static var _reserved := 0
static var _cap := 0
static var pressure
static var _shed := false
var _run := ""

static func _open(path: String, bytes: int) -> void:
	var lane = Lane.new()
	_lanes[path] = lane
	lane.launch(path,_bundle,bytes,_gate,_order)
	for h in _holders.values():
		if path=="gpu" or h.permit: lane.control(h,"acquire")

static func _stop(path: String, reason: String) -> void:
	if not _lanes.has(path): return
	var lane = _lanes[path]
	lane.stop(reason)
	if path=="ane":
		pressure.reset()
		_aux = "insufficient" if reason=="resource" else "fault"
		for h in _holders.values(): h.ane = false
	elif _lanes.has("ane"): _stop("ane","required_lost")

func acquire(instance: String, bundle: Dictionary) -> String:
	if instance.is_empty() or _run!="" or _holders.has(instance): return "duplicate_instance"
	var now := Time.get_ticks_usec()
	var until := now+int(bundle.limits.load_seconds)*1000000
	if _holders.is_empty():
		for lane in _retiring.duplicate():
			if lane.alive(): return "combination_retiring"
			_retiring.erase(lane)
		_bundle = bundle
		_deadline = until
		_reserved = 0
		_aux = "unconfigured" if bundle.auxiliary.is_empty() else "pending"
		_cap = int(bundle.limits.bytes)
		pressure=preload("pressure.gd").new(bundle.limits)
		_shed=false
		_open("gpu",_cap)
	else:
		if _bundle.version != bundle.version: return "combination_in_use"
		if _lanes.gpu.fault != "": return "required_models_unavailable"
		if _lanes.gpu.ready and _lanes.gpu.spare() < int(bundle.limits.lease): return "memory_shortfall/"+str(int(bundle.limits.lease)-_lanes.gpu.spare())
	_run = instance
	var holder := {"run":instance,"lease":preload("../runtime/vault.gd").identity(),
		"until":until,"permit":not bundle.auxiliary.is_empty(),"gpu":false,"ane":false,"failure":"","events":[],"ignored":0}
	_holders[instance] = holder
	for path in _lanes:
		if path=="gpu" or holder.permit: _lanes[path].control(holder,"acquire")
	return ""

static func _provision() -> void:
	var gpu = _lanes.gpu
	if gpu.fault != "": return
	var owner: Dictionary = _holders.values()[0]
	var now := Time.get_ticks_usec()
	if not gpu.ready:
		if now >= _deadline: _stop("gpu","loading_timeout")
		return
	if not owner.gpu: return
	if _aux in ["pending","budget","loading"] and now>=_deadline-100000:
		_aux = "insufficient"
		_stop("ane","resource")
	if _aux=="pending":
		var need := int(_bundle.auxiliary.peak+_bundle.limits.extra_transfer)
		if OS.get_processor_count() < int(_bundle.limits.min_cores) or gpu.spare()<need:
			_aux = "insufficient"
			return
		_aux = "budget"
		gpu.control(owner,"budget",{"reserve":need})
	elif _reserved>0 and _aux in ["fault","insufficient"] and (not _lanes.has("ane") or not _lanes.ane.alive()):
		if gpu.pending.is_empty() and gpu.controls.is_empty():
			gpu.control(owner,"budget",{"reserve":0})

func activate() -> void:
	_selected = _run
	pressure.reset()

func progress() -> String:
	if not _holders.has(_run): return "no_instance"
	_pump(_selected!="" and _selected!=_run)
	var h: Dictionary = _holders[_run]
	if _lanes.gpu.fault!="": return _lanes.gpu.fault
	if h.failure!="": return h.failure
	if h.gpu and _aux not in ["pending","budget","loading"]: return ""
	if not _lanes.gpu.alive(): return "required_models_unavailable"
	if Time.get_ticks_usec() >= h.until: return "lease_timeout"
	return "preparing"

func available() -> bool:
	return _holders.has(_run) and _holders[_run].gpu and _lanes.gpu.fault=="" and _lanes.gpu.alive()

func awaiting_auxiliary() -> bool:
	return available() and _holders[_run].permit and _aux=="ready" and not _holders[_run].ane and _lanes.ane.alive()

func auxiliary() -> bool:
	return available() and _aux=="ready" and _holders[_run].ane and _lanes.ane.alive()

func describe(id: String, extra: bool) -> Dictionary:
	var state := _aux if _holders.has(_run) and _holders[_run].permit else "unconfigured"
	if state=="ready" and not _lanes.ane.alive(): state="fault"
	if state=="ready" and (not extra or not auxiliary()): state="deferred"
	if not available(): state="fault"
	return {"id":id,"required":available(),"auxiliary":state,"reason":"required_lost" if not available() else state}

func seal() -> void:
	if _holders.has(_run):
		pressure.ingress()
		_gate.lock()
		_sealed = true

static func _pump(control_only := false) -> void:
	if not _sealed: _gate.lock()
	var captured := {}
	for path in _lanes: captured[path] = _lanes[path].inbox.drain(control_only)
	_gate.unlock()
	_sealed = false
	for path in captured:
		var lane = _lanes[path]
		var snap: Dictionary = captured[path]
		snap.frames.append_array(snap.controls)
		snap.frames.sort_custom(func(a,b): return a.order<b.order)
		for frame in snap.frames:
			if lane.fault!="": break
			var msg = JSON.parse_string(frame.bytes.get_string_from_utf8())
			if not msg is Dictionary or not lane.header_ok(msg):
				lane.fault = "invalid_packet"
				break
			_receive(lane,msg,frame)
		for frame in snap.samples:
			var msg = JSON.parse_string(frame.bytes.get_string_from_utf8())
			if path!="gpu" or not msg is Dictionary or not lane.header_ok(msg) or _aux!="ready" or msg.get("peer")!=_lanes.ane.generation: continue
			msg.arrival = frame.arrival
			if not pressure.sample(msg,_cap,int(_bundle.auxiliary.peak)): _shed=true
		if snap.error!="" and lane.fault=="": lane.fault = snap.error
		lane.tick(_holders,control_only)
	if control_only: return
	if _shed and _lanes.has("ane"):
		_lanes.ane.fault="resource"
		_shed=false
	# Process both captured sets before stopping either peer.
	for path in captured:
		if _lanes[path].fault!="": _stop(path,_lanes[path].fault)
	_provision()

static func _safe(msg: Dictionary) -> String:
	var parts := str(msg.get("reason","worker_failed")).split("/")
	if parts[0] in ["memory_shortfall","peak_exceeded"] and parts.size()==2 and parts[1].is_valid_int():
		return parts[0]+"/"+str(int(parts[1]))
	if parts[0] in ["platform","runtime","channel","adapter","profile","files","asset","auxiliary_peak",
			"metal_required","system","chip","graph","graph_load","auxiliary_execution","operators",
			"choose_precision","plan_precision","wrong_release","worker_version","runtime_version",
			"missing","asset_version","memory_shortfall","peak_exceeded"]: return parts[0]
	return "worker_failed"

static func _receive(lane, msg: Dictionary, frame: Dictionary) -> void:
	var kind = msg.get("kind")
	var path: String = lane.id
	if kind=="ready":
		var sizes = msg.get("allocations",{})
		if lane.ready or msg.get("release")!=_bundle.version or msg.get("protocol")!=_bundle.protocol or not sizes is Dictionary or sizes.get("choose",0)<=0 or (path=="gpu" and sizes.get("plan",0)<=0) or not lane.account(msg.get("memory"),lane.budget):
			lane.fault="incompatible_worker"
			return
		if path=="gpu": _cap = int(lane.memory.capacity)
		lane.ready = true
		return
	if kind=="failed" or not lane.ready:
		lane.fault = _safe(msg)
		return
	var h: Dictionary = _holders.get(msg.get("run"),{})
	if kind=="discarded":
		if lane.flight.get("op")=="prepare" and lane.matches(msg,lane.flight) and lane.flight.key==msg.get("preparation"):
			lane.flight.discarded=frame.arrival
		if lane.cache.get("key")==msg.get("preparation") and lane.matches(msg,lane.cache):
			if frame.arrival>lane.cache.until: lane.fault="discard_timeout"
			lane.cache={}
		if lane.pending.get("op")=="discard" and lane.matches(msg,lane.pending) and msg.get("preparation")==lane.pending.preparation:
			lane.pending={}
		return
	if kind in ["inferred","prepared","gpu_only","context_limit"]:
		var f: Dictionary = lane.flight
		var prep: bool = kind!="inferred"
		if not lane.matches(msg,f) or f.key!=msg.get("preparation" if prep else "batch"):
			if not h.is_empty(): h.ignored+=1
			return
		if prep!=(f.op=="prepare") or msg.get("preparation","")!=f.preparation:
			lane.fault="wrong_operation"
			return
		lane.flight = {}
		if _aux=="ready": pressure.finish(f.key,msg)
		if prep and frame.arrival>f.until:
			lane.fault="prepare_timeout"
			return
		if kind=="prepared":
			lane.cache = {"key":f.key,"run":f.run,"lease":f.lease,"until":frame.arrival+2*int(_bundle.limits.prepare_us)}
			if f.has("clear_until"): lane.cache.until=mini(lane.cache.until,f.clear_until)
			if f.has("discarded"):
				if f.discarded>lane.cache.until: lane.fault="discard_timeout"
				lane.cache={}
			elif h.is_empty():
				# Its queued release owns cleanup. Never enqueue another command after release.
				lane.cache.cancelled=true
			elif f.get("cancelled",false): lane.invalidate(f,f.key)
		if not h.is_empty():
			msg.arrival = frame.arrival
			msg.order = frame.order
			msg.lane = path
			msg.generation = lane.generation
			h.events.append(msg)
		if not lane.account(msg.get("memory"),lane.budget):
			if path=="gpu" and _reserved>0 and _lanes.has("ane"):
				_shed=true
			else: lane.fault="resource"
		return
	var p: Dictionary = lane.pending
	if not lane.matches(msg,p):
		lane.fault="control_source"
		return
	lane.pending = {}
	if kind=="refused":
		if p.op=="budget":
			_aux="insufficient"
			if p.reserve==0: lane.fault="resource"
		elif p.op=="acquire" and not h.is_empty():
			if path=="gpu": h.failure=_safe(msg)
			else: lane.fault="resource"
		return
	if {"acquire":"acquired","release":"released","forget":"forgotten","observe":"observing","budget":"budgeted"}.get(p.op,"")!=kind:
		lane.fault="control_mismatch"
		return
	if kind=="budgeted":
		_reserved = int(p.reserve)
		lane.budget = _cap-_reserved
	if (msg.has("memory") or kind in ["acquired","budgeted"]) and not lane.account(msg.get("memory"),lane.budget):
		lane.fault="allocation_mismatch"
		return
	if kind=="budgeted" and _reserved>0 and _aux=="budget":
		_aux="loading"
		_open("ane",int(_bundle.auxiliary.peak))
	if kind=="acquired" and not h.is_empty():
		h[path] = true
		if path=="ane" and _aux=="loading":
			_aux="ready"
			_lanes.gpu.control(h,"observe",{"peer":lane.generation,"pid":lane.process.pid})

func poll() -> Dictionary:
	if not _holders.has(_run): return {"events":[],"faults":{"gpu":"obsolete"},"ignored":0,"samples":[]}
	_pump(_selected!="" and _selected!=_run)
	var h: Dictionary = _holders[_run]
	var result := {"events":h.events,"faults":{},"ignored":h.ignored}
	result.events.sort_custom(func(a,b): return a.order<b.order)
	for path in _lanes:
		if _lanes[path].fault!="": result.faults[path]=_lanes[path].fault
	h.events=[]
	h.ignored=0
	return result

func meter():
	return pressure

func space() -> int:
	return _lanes.gpu.spare() if available() else 0

func vacant(path: String) -> bool:
	return available() and _lanes.has(path) and _lanes[path].vacant() and (path=="gpu" or auxiliary())

func generation(path: String) -> String:
	return _lanes[path].generation if _lanes.has(path) else ""

func cached(key: String) -> bool:
	return auxiliary() and _lanes.ane.cache.get("key")==key and not _lanes.ane.cache.get("cancelled",false)

func send(path: String, key: String, op: String, data: Dictionary, window: Dictionary, bytes: int) -> String:
	if not available() or (path=="ane" and not auxiliary()): return "unavailable"
	return _lanes[path].submit(_holders[_run],key,op,data,window,bytes)

func discard_partial(path: String, key: String) -> void:
	if _holders.has(_run) and _lanes.has(path): _lanes[path].abort(_run,key)

func discard(key: String) -> void:
	if _holders.has(_run) and _lanes.has("ane"): _lanes.ane.invalidate(_holders[_run],key)

func forget(attempt: String) -> void:
	if _holders.has(_run): _lanes.gpu.control(_holders[_run],"forget",{"attempt":attempt})

func stop(path: String, reason: String, source: String) -> void:
	if _holders.has(_run) and generation(path)==source: _stop(path,reason)

func release() -> void:
	if not _holders.has(_run): return
	var h: Dictionary = _holders[_run]
	_holders.erase(_run)
	if _selected==_run: _selected=""
	_run=""
	if _holders.is_empty():
		for lane in _lanes.values():
			lane.stop("released")
			if lane.alive(): _retiring.append(lane)
		_lanes={}
		_bundle={}
	else:
		for lane in _lanes.values():
			if lane.id=="gpu" or h.permit: lane.retire(h)
		_pump(_selected!="")
