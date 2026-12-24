extends RefCounted
## Only this reader assembles frames. It never sees the world or any callback.
var _reader := Thread.new()
var _gate := Mutex.new()
var _io := Mutex.new()
var _stopping := false
var _frames := []
var _bytes := 0
var _failure := ""
var _pipe: FileAccess
var _errors: FileAccess
var _limit: int

func start(process: Dictionary, limit: int) -> Error:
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
			_gate.lock()
			if _bytes + pos > _limit*2 or _frames.size() >= 1024:
				_failure = "inbox_capacity"
				_gate.unlock()
				return
			_frames.append({"bytes":bytes,"arrival":Time.get_ticks_usec()})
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
	if ok:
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
func seal() -> void:
	_gate.lock()

func drain(sealed: bool) -> Dictionary:
	if not sealed: _gate.lock()
	var result := {"frames":_frames,"error":_failure}
	_frames = []
	_bytes = 0
	_gate.unlock()
	return result

func close() -> void:
	_gate.lock()
	_stopping = true
	_gate.unlock()
	if _reader.is_started(): _reader.wait_to_finish()
