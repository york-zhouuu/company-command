extends Node
## Autoload. Map content cannot supply code, workers, or a world port.
const Session = preload("session.gd")
const Vault = preload("vault.gd")
var _current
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

func _switch(content: Dictionary, saved: Dictionary, history: bool) -> String:
	var candidate = Session.new(_store)
	var issue: String = candidate.prepare(content, saved, history)
	if not issue.is_empty():
		candidate.close()
		return issue
	if _current != null:
		_current.close()
	_current = candidate
	_current.activate()
	return _current.phase

func pause() -> String:
	return "idle" if _current == null else _current.pause()

func resume() -> String:
	return "idle" if _current == null else _current.resume()

func finish() -> String:
	return "idle" if _current == null else _current.finish()

func perception_history() -> Dictionary:
	return {"status": "idle"} if _current == null else _current.perception_history()

func save(path: String) -> Error:
	return ERR_UNCONFIGURED if _current == null else _current.save(path)

func _exit_tree() -> void:
	if _current != null:
		_current.close()
