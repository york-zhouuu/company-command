extends RefCounted
## Only this reader assembles frames. It never sees the world or any callback.
var _reader := Thread.new()
var _gate: Mutex
var _order: Array
var _io := Mutex.new()
var _stopping := false
var _frames := []
var _samples := []
var _controls := []
var _prefix := '{"kind":"sample",'.to_utf8_buffer()
var _bytes := 0
var _failure := ""
var _pipe: FileAccess
var _errors: FileAccess
var _limit: int

func start(process: Dictionary, limit: int, gate: Mutex, order: Array) -> Error:
	_gate = gate
	_order = order
	_pipe = process.stdio
	_errors = process.stderr
	_limit = limit
	return _reader.start(_read)

func _read() -> void:
	var buffer := PackedByteArray()
	while true:
		_gate.lock()
		var done := _stopping
		_gate.unlock()
		if done: return
		_io.lock()
		var discard := mini(_errors.get_length(),8192)
		if discard > 0: _errors.get_buffer(discard)
		var count := mini(_pipe.get_length(),65536)
		if count > 0: buffer.append_array(_pipe.get_buffer(count))
		_io.unlock()
		if count == 0:
			OS.delay_usec(500)
			continue
		while true:
			var pos := buffer.find(10)
			if pos < 0 and buffer.size() < _limit: break
			if pos < 0 or pos >= _limit:
				_gate.lock()
				_failure = "reply_too_large"
				_gate.unlock()
				return
			var bytes := buffer.slice(0,pos)
			var command := pos < 4096 and bytes.slice(0,26).get_string_from_ascii().get_slice('"',3) in ["ready","discarded","acquired","refused","released","budgeted","observing","forgotten"]
			var observation := bytes.slice(0,_prefix.size()) == _prefix and pos < 1024
			_gate.lock()
			if _bytes + pos > _limit*2 or _frames.size() >= 1024:
				_failure = "inbox_capacity"
				_gate.unlock()
				return
			_order[0] += 1
			var item := {"bytes":bytes,"arrival":Time.get_ticks_usec(),"order":_order[0]}
			if command:
				if _controls.size()>=8:
					_failure = "control_capacity"
					_gate.unlock()
					return
				_controls.append(item)
			elif observation:
				if _samples.size() >= 10: _samples.pop_front()
				_samples.append(item)
			else:
				_frames.append(item)
				_bytes += pos
			_gate.unlock()
			buffer = buffer.slice(pos+1)

func submit(bytes: PackedByteArray, window: Dictionary) -> String:
	const Deadlines = preload("../core/deadlines.gd")
	_io.lock()
	var stamp := Time.get_ticks_usec()
	var at: int = window.at + maxi(0,stamp-window.sample)
	var ok: bool = Deadlines.through(at,window.end) if window.inclusive else Deadlines.before(at,window.end)
	var status := "elapsed"
	if ok and window.has("transfer") and window.transfer==window.stop and stamp>=window.transfer: window.transfer_elapsed=true
	if ok and stamp < window.get("stop",9223372036854775807):
		status = "written" if _pipe.store_buffer(bytes) else "writing"
		if status == "written": window.stamp = stamp
	_io.unlock()
	return status

func write(bytes: PackedByteArray) -> bool:
	_io.lock()
	var ok := _pipe.store_buffer(bytes)
	_io.unlock()
	return ok

# The caller holds the gate across just the X1 clock sample. Parsing happens
# outside the critical section. Even equal clock stamps have a definite order.
func drain(control_only: bool) -> Dictionary:
	var control := _controls
	_controls=[]
	if control_only: return {"frames":[],"controls":control,"samples":[],"error":""}
	var result := {"frames":_frames,"controls":control,"samples":_samples,"error":_failure}
	_samples = []
	_frames = []
	_bytes = 0
	return result

func close() -> void:
	_gate.lock()
	_stopping = true
	_gate.unlock()
	if _reader.is_started(): _reader.wait_to_finish()
