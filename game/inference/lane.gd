extends RefCounted
## One physical process. Only X3's shared host can allocate, route or retire it.
var id: String
var generation := preload("../runtime/vault.gd").identity()
var process := {}
var inbox = preload("inbox.gd").new()
var fault := ""
var ready := false
var budget: int
var memory := {}
var sending := {}
var flight := {}
var cache := {}
var controls := []
var pending := {}
var _abort_until := 0
var _header := {}
var _limits: Dictionary
var _closed := false

func launch(path: String, bundle: Dictionary, cap: int, gate: Mutex, order: Array) -> void:
	id = path
	budget = cap
	_limits = bundle.limits
	var args := PackedStringArray(["-I","-B","-u",bundle.worker,bundle.version])
	if bundle.protocol == 2:
		_header = {"protocol":2,"release":bundle.version,"lane":id,"generation":generation}
		args.append_array(PackedStringArray([id,generation,str(cap)]))
	process = OS.execute_with_pipe(bundle.python,args,false)
	if process.is_empty(): fault = "launch_failed"
	elif inbox.start(process,int(_limits.frame_bytes),gate,order) != OK: fault = "inbox_failed"

func alive() -> bool:
	return not process.is_empty() and OS.is_process_running(process.pid)

func stop(reason: String) -> void:
	if fault == "": fault = reason
	if _closed: return
	_closed = true
	if not process.is_empty():
		if alive(): OS.kill(process.pid)
		inbox.close()
		process.stdio.close()
		process.stderr.close()
	sending.clear()
	flight.clear()
	cache.clear()
	controls.clear()
	pending.clear()

func header_ok(msg: Dictionary) -> bool:
	for field in _header:
		if msg.get(field) != _header[field]: return false
	return true

func account(report, ceiling: int) -> bool:
	if not report is Dictionary: return false
	for k in ["capacity","used","active","peak","retained","spare"]:
		if typeof(report.get(k)) not in [TYPE_INT,TYPE_FLOAT] or report[k] < 0: return false
	if report.capacity > ceiling or report.active <= 0 or report.used < report.active or report.peak > report.capacity or report.used + report.retained > report.capacity: return false
	memory = report
	return true

func spare() -> int:
	if memory.is_empty() or fault != "": return 0
	return maxi(0,mini(int(memory.spare),int(memory.capacity-memory.used-memory.retained)))

func envelope(holder: Dictionary, op: String, data: Dictionary) -> Dictionary:
	var request := _header.duplicate()
	request.op = op
	request.run = holder.run
	if not _header.is_empty(): request.lease = holder.lease
	request.merge(data)
	return request

func control(holder: Dictionary, op: String, data := {}) -> void:
	if fault == "": controls.append(envelope(holder,op,data))

func matches(msg: Dictionary, original: Dictionary) -> bool:
	return not original.is_empty() and msg.get("run") == original.run and (_header.is_empty() or msg.get("lease") == original.lease)

func vacant() -> bool:
	return ready and fault == "" and _abort_until == 0 and sending.is_empty() and flight.is_empty() and (pending.is_empty() or pending.op in ["acquire","release"]) and controls.all(func(req): return req.op in ["acquire","release"])

func tick(holders: Dictionary, control_only: bool) -> void:
	if fault != "": return
	var now := Time.get_ticks_usec()
	if control_only:
		if not alive() or not ready or not sending.is_empty(): return
	elif not alive(): fault = "process_exited"
	elif not pending.is_empty() and now >= pending.until: fault = "control_timeout"
	elif not flight.is_empty() and now >= flight.until and (flight.op == "prepare" or not holders.has(flight.run)): fault = "orphan_timeout"
	elif not cache.is_empty() and now >= cache.until: fault = "discard_timeout"
	elif _abort_until != 0 and now >= _abort_until: fault = "abort_timeout"
	if fault != "" or not ready or not sending.is_empty(): return
	if _abort_until != 0:
		if not inbox.write(PackedByteArray([24,10])): return
		_abort_until = 0
	if not pending.is_empty() or controls.is_empty(): return
	if not control_only and not flight.is_empty() and controls.front().op not in ["acquire","release"]: return
	var req: Dictionary = controls.front()
	var bytes := (JSON.stringify(req)+"\n").to_utf8_buffer()
	if bytes.size() > 512:
		fault = "control_size"
		return
	if not inbox.write(bytes): return
	controls.pop_front()
	if req.op == "forget" and _header.is_empty(): return
	pending = req
	pending.until = now + (int(_limits.prepare_us) if req.op == "discard" else int(_limits.device_timeout_us))

func submit(holder: Dictionary, key: String, op: String, data: Dictionary, window: Dictionary, quota: int) -> String:
	if fault != "": return "unavailable"
	if sending.is_empty():
		if not vacant(): return "busy"
		var bytes := (JSON.stringify(envelope(holder,op,data),"",false,true)+"\n").to_utf8_buffer()
		if bytes.size() > int(_limits.frame_bytes)-2: return "frame_limit"
		sending = {"key":key,"run":holder.run,"lease":holder.lease,"bytes":bytes,"offset":0,
			"op":op,"start":Time.get_ticks_usec(),"preparation":data.get("preparation","")}
	elif sending.key != key or sending.run != holder.run: return "busy"
	var stop := mini(sending.bytes.size(),sending.offset+quota)
	while sending.offset < stop:
		var end := mini(stop,sending.offset+512)
		var status: String = inbox.submit(sending.bytes.slice(sending.offset,end),window)
		if status != "written": return status
		window.used += end-sending.offset
		sending.offset = end
	if sending.offset != sending.bytes.size(): return "writing"
	flight = sending
	sending = {}
	flight.erase("bytes")
	flight.until = window.stamp + int(_limits.prepare_us if op=="prepare" else _limits.device_timeout_us)
	if op == "infer": cache = {}
	return "sent"

func abort(run: String, key: String) -> void:
	if sending.get("run") != run or sending.key != key: return
	if sending.offset > 0 and not inbox.write(PackedByteArray([24,10])):
		_abort_until = Time.get_ticks_usec()+int(_limits.get("prepare_us",250000))
		if sending.op=="prepare": _abort_until = mini(_abort_until,sending.start+int(_limits.prepare_us))
	sending = {}

func invalidate(holder: Dictionary, key: String) -> void:
	abort(holder.run,key)
	if flight.get("key")==key and flight.op=="prepare":
		flight.cancelled = true
		flight.get_or_add("clear_until",Time.get_ticks_usec()+int(_limits.prepare_us))
		flight.until = mini(flight.until,flight.clear_until)
	if cache.get("key")==key and not cache.get("cancelled",false):
		cache.cancelled = true
		cache.until = mini(cache.until,Time.get_ticks_usec()+int(_limits.prepare_us))
		control(holder,"discard",{"preparation":key})

func retire(holder: Dictionary) -> void:
	if sending.get("run")==holder.run: abort(holder.run,sending.key)
	if flight.get("run")==holder.run and flight.op=="prepare": invalidate(holder,flight.key)
	if cache.get("run")==holder.run: invalidate(holder,cache.key)
	for req in controls:
		if req.run==holder.run and req.op=="acquire":
			controls.erase(req)
			return
	control(holder,"release")
