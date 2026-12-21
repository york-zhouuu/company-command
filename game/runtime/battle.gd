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
	if _candidate != null:
		_candidate.close()
	_candidate = Session.new(_store)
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
	var issue: String = _candidate.progress(budget)
	if issue == "preparing":
		return issue
	if not issue.is_empty():
		cancel_open(id)
		return issue
	if _current != null:
		_current.close()
	_current = _candidate
	_candidate = null
	_current.activate()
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

func finish() -> String:
	return "idle" if _current == null else _current.finish()

func casualty_history() -> Dictionary:
	return {"status":"idle"} if _current==null else _current.casualty_history()

func memory_history() -> Dictionary:
	return {"status":"idle"} if _current == null else _current.memory_history()

func communication_history() -> Dictionary:
	return {"status":"idle"} if _current == null else _current.communication_history()

func structure_history(seq: int, ids: Array) -> Dictionary:
	return {"status":"idle"} if _current==null else _current.structure_history(seq,ids)

func perception_history() -> Dictionary:
	return {"status": "idle"} if _current == null else _current.perception_history()

func save(path: String) -> Error:
	return ERR_UNCONFIGURED if _current == null else _current.save(path)

func _exit_tree() -> void:
	if _candidate != null:
		_candidate.close()
	if _current != null:
		_current.close()
