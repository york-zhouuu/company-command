extends Node
## Autoload. Map content cannot supply code, workers, or a world port.
const Session = preload("session.gd")
const Vault = preload("vault.gd")
var _current
var _candidate
var _store = Vault.new()

func _process(_delta: float) -> void:
	if _current != null:
		_current.tick(ProjectSettings.get_setting("simulation/boundaries_per_frame", 0))

func status() -> Dictionary:
	return {"phase": "idle"} if _current == null else _current.status()

func open(content: Dictionary) -> String:
	return _switch(content, {}, false)

func load_slot(path: String, history := false) -> String:
	var saved: Dictionary = _store.load_slot(path)
	if saved.is_empty() or not saved.get("content") is Dictionary:
		return "invalid_or_unsupported_slot"
	return _switch(saved.content, saved, history)

func begin_open(content: Dictionary) -> Dictionary:
	return _begin(content,{},false)

func _begin(content: Dictionary,saved: Dictionary,history: bool) -> Dictionary:
	if _current != null and (_current.busy() or _current.phase=="settling"): return {"status":"busy","id":""}
	if _candidate != null:
		_candidate.close()
	_candidate = Session.new(_store,preload("../product.gd").BUILD)
	var issue: String = _candidate.start(content,saved,history)
	var id: String = _candidate.run
	if issue != "preparing":
		cancel_open(id)
	return {"status":issue,"id":id}

func cancel_open(id: String) -> String:
	if _candidate == null or _candidate.run != id:
		return "obsolete"
	_candidate.close()
	_candidate = null
	return "cancelled"

func continue_open(id: String, budget := 1) -> String:
	if _candidate == null or _candidate.run != id:
		return "obsolete"
	if _current != null and (_current.busy() or _current.phase=="settling"): return "busy"
	var issue: String = _candidate.progress(budget)
	if issue == "preparing":
		return issue
	if not issue.is_empty():
		cancel_open(id)
		return issue
	# No external operation reaches this candidate until its opening cut is closed.
	_candidate.activate()
	var state: Dictionary = _candidate.status()
	if state.settlement_fault != "":
		cancel_open(id)
		return state.settlement_fault
	var retired = _current
	_current = _candidate
	_candidate = null
	if retired != null: retired.close()
	return _current.phase

func _switch(content: Dictionary, saved: Dictionary, history: bool) -> String:
	var ticket := _begin(content,saved,history)
	var result: String = ticket.status
	while result == "preparing":
		result = continue_open(ticket.id)
	return result

func pause() -> String:
	return "idle" if _current == null else _current.pause()

func resume() -> String:
	return "idle" if _current == null else _current.resume()

func finish(mode := "finish") -> String:
	return "idle" if _current == null else _current.finish(mode)

func player_history(at: int, role: String) -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("B4",[at,role])

func outcome() -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("outcome")

func casualty_history() -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("H4")

func memory_history() -> Dictionary:
	return {"status":"idle"} if _current == null else _current.history("B3")

func communication_history() -> Dictionary:
	return {"status":"idle"} if _current == null else _current.history("B1")

func structure_history(seq: int, ids: Array) -> Dictionary:
	return {"status":"idle"} if _current==null else _current.history("E2",[seq,ids])

func perception_history() -> Dictionary:
	return {"status": "idle"} if _current == null else _current.history("B2")

func save(path: String) -> Error:
	return ERR_UNCONFIGURED if _current == null else _current.save(path)

func _exit_tree() -> void:
	if _candidate != null:
		_candidate.close()
	if _current != null:
		_current.close()

func begin_load(path: String, history := false) -> Dictionary:
	var saved: Dictionary = _store.load_slot(path)
	if not saved.get("content") is Dictionary: return {"status":"invalid_or_unsupported_slot","id":""}
	return _begin(saved.content,saved,history)

func restart(instance: String) -> String:
	if _current == null or instance != _current.run: return "obsolete"
	return open(_current.content())

func leave(instance: String) -> String:
	if _current == null or instance != _current.run: return "obsolete"
	if _current.busy() or _current.phase == "settling": return "busy"
	if _candidate != null: cancel_open(_candidate.run)
	_current.close()
	_current = null
	return "idle"
