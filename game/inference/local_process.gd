extends RefCounted
## One MLX process for the product. The owner of a lease is always an X4 run.
static var _process := {}
static var _version := ""
static var _holders := {}
static var _inbox
static var _sealed := false
static var _ignored := 0
static var _fault := ""
static var _loaded := false
static var _deadline := 0
static var _limits := {}
static var _memory := {}
static var _outbox := []
static var _sending := {}
static var _inflight := {}
static var _abort := false
var _run := ""

func acquire(instance: String, bundle: Dictionary) -> String:
	if instance.is_empty() or not _run.is_empty() or _holders.has(instance): return "duplicate_instance"
	if not _holders.is_empty():
		if _version != bundle.version: return "combination_in_use"
		if _fault != "": return _fault
	else:
		_version = bundle.version
		_limits = bundle.limits.duplicate(true)
		_deadline = Time.get_ticks_usec() + int(_limits.load_seconds) * 1000000
		_process = OS.execute_with_pipe(bundle.python, PackedStringArray(
			["-I","-B","-u",bundle.worker,bundle.version]), false)
		if _process.is_empty(): return "launch_failed"
		_inbox = preload("inbox.gd").new()
		if _inbox.start(_process,int(_limits.frame_bytes)) != OK:
			_process.stdio.close()
			_process.stderr.close()
			if OS.is_process_running(_process.pid): OS.kill(_process.pid)
			_process.clear()
			_inbox = null
			return "inbox_failed"
	_run = instance
	_holders[_run] = {"status":"preparing","replies":[],"until":Time.get_ticks_usec() + int(_limits.load_seconds) * 1000000}
	_outbox.append({"op":"acquire","run":_run})
	return ""

func progress() -> String:
	if not _holders.has(_run): return "no_instance"
	_pump()
	if _fault != "": return _fault
	var entry: Dictionary = _holders[_run]
	if entry.status == "preparing" and Time.get_ticks_usec() >= entry.until:
		return "lease_timeout"
	return entry.status

func available() -> bool:
	return _fault == "" and _loaded and _holders.has(_run) and _holders[_run].status == "" and OS.is_process_running(_process.pid)

func seal() -> void:
	if _inbox != null and _holders.has(_run):
		_inbox.seal()
		_sealed = true

static func _pump() -> void:
	if _process.is_empty(): return
	var snapshot: Dictionary = _inbox.drain(_sealed)
	_sealed = false
	if _fault != "": return
	for frame in snapshot.frames:
		var message = JSON.parse_string(frame.bytes.get_string_from_utf8())
		if not message is Dictionary:
			_fault = "invalid_packet"
			return
		_receive(message,frame.arrival)
		if _fault != "": return
	if snapshot.error != "":
		_fault = snapshot.error
		return
	if not OS.is_process_running(_process.pid):
		_fault = "process_exited"
		return
	# The outgoing agenda can no longer time out a device segment after
	# its lease closes. Drain already received frames before applying the
	# physical limit. No live owner's simulation deadline is advanced here.
	if not _inflight.is_empty() and not _holders.has(_inflight.run) and Time.get_ticks_usec() >= _inflight.stop_us:
		_fault = "retired_device_timeout"
		OS.kill(_process.pid)
		return
	if not _loaded:
		if Time.get_ticks_usec() >= _deadline: _fault = "loading_timeout"
		return
	if not _sending.is_empty(): return
	if _abort:
		if not _inbox.write(PackedByteArray([24,10])): return
		_abort = false
	for i in mini(8,_outbox.size()):
		var bytes := (JSON.stringify(_outbox.front()) + "\n").to_utf8_buffer()
		# Control frames are shorter than PIPE_BUF. Leave a busy pipe for the next turn.
		if bytes.size() > 512:
			_fault = "invalid_control"
			return
		if not _inbox.write(bytes): return
		_outbox.pop_front()

static func _receive(message: Dictionary, arrival: int) -> void:
	var kind: String = message.get("kind","")
	if kind == "failed":
		_fault = "worker/" + str(message.get("reason","unknown"))
		return
	if kind == "inferred":
		if _inflight.is_empty() or message.get("run") != _inflight.run or message.get("batch") != _inflight.batch:
			_ignored += 1
			return
		var holder: Dictionary = _holders.get(_inflight.run,{})
		_inflight.clear()
		_memory = message.get("memory",{})
		if not holder.is_empty():
			message.arrival = arrival
			holder.replies.append(message)
		return
	if kind == "ready":
		var allocations: Dictionary = message.get("allocations",{})
		if _loaded or message.get("release") != _version or message.get("protocol") != 1 or allocations.get("choose",0) <= 0 or allocations.get("plan",0) <= 0:
			_fault = "incompatible_worker"
			return
		_loaded = true
	elif kind == "acquired" or kind == "refused":
		var instance: String = message.get("run","")
		if not _holders.has(instance): return
		if kind == "refused":
			_holders[instance].status = "rejected/" + str(message.get("reason","unknown"))
			return
		_holders[instance].status = ""
	elif kind == "released": return
	else:
		_fault = "unknown_event"
		return
	_memory = message.get("memory",{})
	var capacity := int(_memory.get("capacity",0))
	if capacity <= 0 or capacity > int(_limits.bytes) or _memory.get("peak",0) > capacity or _memory.get("active",0) <= 0 or _memory.get("used",0) + _memory.get("retained",0) > capacity:
		_fault = "allocation_mismatch"

func poll() -> Dictionary:
	_pump()
	if not _holders.has(_run): return {"error":"obsolete","events":[]}
	var events: Array = _holders[_run].replies
	_holders[_run].replies = []
	var ignored := _ignored
	_ignored = 0
	var result := {"events":events,"ignored":ignored}
	if not available(): result.error = _fault if _fault != "" else "unavailable"
	return result

func space() -> int:
	if _memory.has("shortfall"): return 0
	return maxi(0,mini(int(_memory.get("spare",0)),int(_memory.get("capacity",0)) - int(_memory.get("used",0)) - int(_memory.get("retained",0))))

func send(batch: String, model: String, rows: Array, window: Dictionary) -> String:
	if not available(): return "unavailable"
	if not _inflight.is_empty(): return "busy"
	if _sending.is_empty():
		if _abort or not _outbox.is_empty(): return "busy"
		var request := {"op":"infer","run":_run,"batch":batch,"model":model,"rows":rows}
		var bytes := (JSON.stringify(request,"",false,true) + "\n").to_utf8_buffer()
		if bytes.size() > int(_limits.frame_bytes): return "frame_limit"
		_sending = {"run":_run,"batch":batch,"bytes":bytes,"offset":0}
	elif _sending.run != _run or _sending.batch != batch: return "busy"
	# Re-enter only after the owner has renewed the entire batch. The final
	# newline commits the request. A cancelled partial line is discarded.
	for i in 128:
		var end := mini(_sending.bytes.size(),_sending.offset + 512)
		var status: String = _inbox.submit(_sending.bytes.slice(_sending.offset,end),window)
		if status != "written": return status
		_sending.offset = end
		if end == _sending.bytes.size():
			_inflight = {"run":_run,"batch":batch,"stop_us":window.stamp+int(_limits.device_timeout_us)}
			_sending.clear()
			return "sent"
	return "writing"

func discard_partial() -> void:
	if _sending.get("run") == _run:
		_abort = _sending.offset > 0
		_sending.clear()

func forget(attempt: String) -> void:
	if _holders.has(_run):
		_outbox.append({"op":"forget","run":_run,"attempt":attempt})

func stop(reason: String) -> void:
	if not _holders.has(_run) or _process.is_empty(): return
	_fault = reason
	if OS.is_process_running(_process.pid): OS.kill(_process.pid)

func release() -> void:
	discard_partial()
	if not _holders.erase(_run): return
	if _holders.is_empty():
		_inbox.close()
		_inbox = null
		var pid: int = _process.pid
		_process.stdio.close()
		_process.stderr.close()
		if OS.is_process_running(pid): OS.kill(pid)
		_process.clear()
		_version = ""
		_loaded = false
		_fault = ""
		_memory.clear()
		_ignored = 0
		_outbox.clear()
		_inflight.clear()
		_abort = false
	else:
		var first := _outbox.find({"op":"acquire","run":_run})
		if first >= 0:
			_outbox.remove_at(first)
		else:
			_outbox.append({"op":"release","run":_run})
			_pump()
	_run = ""
