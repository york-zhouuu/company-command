extends RefCounted
## CPU reservations belong to the physical pool, including outgoing leases.
var _limits: Dictionary
var _book := {}
var _high := {}
var _readings := []
var _healthy := 0
var _previous := 0
var _pending_cut := false
var _gap := 0
var _allowed := false
var _usage := 0
var _last_cut := 0
var _reset_at := 0

func _init(limits: Dictionary) -> void:
	_limits=limits

func reset() -> void:
	_previous=0
	_healthy=0
	_allowed=false
	_pending_cut=false
	_readings=[]
	_reset_at=Time.get_ticks_usec()

func ingress() -> void:
	if _pending_cut: reset()
	_pending_cut=true

func _hold() -> void:
	_allowed=false
	_healthy=0

func sample(msg: Dictionary, cap: int, peer_limit: int) -> bool:
	if not msg.get("cpu") is Array or msg.cpu.size()!=2 or not msg.get("rss") is Array or msg.rss.size()!=2 or not msg.has_all(["generation","peer","at","arrival","wall","free","span","cores"]):
		reset()
		return true
	var wall_age := int(Time.get_unix_time_from_system()*1000000.0)-int(msg.wall)
	msg.local=mini(msg.arrival,Time.get_ticks_usec()-maxi(0,wall_age))
	if msg.rss[1]>peer_limit or msg.rss[0]+msg.rss[1]>cap: return false
	if msg.local<_reset_at or wall_age < -1000 or msg.span>_limits.sampling_us or msg.cores<_limits.min_cores or msg.cores-_limits.engine_cores<2 or msg.free<_limits.reserve_free:
		_readings=[]
		_hold()
		return true
	if not _readings.is_empty():
		var last: Dictionary=_readings.back()
		if last.generation!=msg.generation or last.peer!=msg.peer or msg.at<=last.at or msg.at-last.at>_limits.stale_us or msg.cpu[0]<last.cpu[0] or msg.cpu[1]<last.cpu[1]:
			_readings=[]
			_hold()
	_readings.append(msg)
	while _readings.size()>1 and msg.at-_readings[1].at>=_limits.window_us: _readings.pop_front()
	for key in _book.keys():
		var line: Dictionary = _book[key]
		if line.has("ended") and msg.at>line.ended and line.source in [msg.generation,msg.peer]: _book.erase(key)
	var first: Dictionary=_readings.front()
	if msg.at-first.at>=_limits.window_us:
		_usage=ceili((msg.cpu[0]-first.cpu[0]+msg.cpu[1]-first.cpu[1])*_limits.window_us/(msg.at-first.at))
		if _usage>_limits.cpu_us: _hold()
	return true

func caught(cut: int) -> bool:
	if not _limits.has("cpu_us"): return false
	_gap=cut-_previous if _previous else int(_limits.gap_us)+1
	_previous=cut
	_last_cut=cut
	var elapsed := Time.get_ticks_usec()-cut
	if not _pending_cut or _gap<0 or _gap>_limits.gap_us or elapsed>_limits.step_us or not _fresh() or room()<=0:
		_hold()
	elif _gap<=_limits.resume_gap_us and elapsed<=_limits.resume_step_us and _usage<=_limits.cpu_resume_us:
		_healthy+=1
		if _healthy>=_limits.healthy: _allowed=true
	else: _healthy=0
	_pending_cut=false
	return _allowed

func _fresh() -> bool:
	return not _readings.is_empty() and _readings.back().at-_readings.front().at>=_limits.window_us and Time.get_ticks_usec()-_readings.back().local<=_limits.stale_us

func enabled() -> bool:
	if _allowed and (room()<0 or not _fresh() or Time.get_ticks_usec()-_last_cut>_limits.step_us): _hold()
	return _allowed

func room() -> int:
	var left := int(_limits.get("cpu_us",0))-_usage
	for line in _book.values(): left-=int(line.amount)
	return left

func cost(kind: String) -> int:
	return maxi(int(_limits.get("cpu_"+kind,0)),int(_high.get(kind,0)))

func reserve(id: String, kind: String, source: String) -> void:
	if _limits.has("cpu_us"): _book[id]={"kind":kind,"source":source,"amount":cost(kind)}

func undo(id: String) -> void:
	if _book.has(id) and not _book[id].has("ended"): _book.erase(id)

func finish(id: String, event: Dictionary) -> void:
	if not _book.has(id): return
	var line: Dictionary=_book[id]
	if line.source!=event.generation or not event.has_all(["ended","cpu_used"]):
		reset()
		return
	var spent := int(event.cpu_used)
	if spent>line.amount: _hold()
	_high[line.kind]=maxi(spent,ceili(float(_high.get(line.kind,0))*0.9))
	line.amount=maxi(spent,line.amount)
	line.ended=event.ended
