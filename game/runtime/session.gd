extends RefCounted
const Clock = preload("../core/clock.gd")
const Elapsed = preload("../core/elapsed.gd")
const Vault = preload("vault.gd")
const Agenda = preload("agenda.gd")
const World = preload("../world/world.gd")
const Contracts = preload("contracts.gd")
const Installation = preload("installation.gd")
const Data = preload("../world/contract.gd")

var battle: String
var branch: String
var run := Vault.identity()
var phase := "preparing"
var _clock = Clock.new(run, Elapsed.new())
var _catalog = Contracts.new()
var _modules
var _world
var _agenda
var _store
var _content: Dictionary
var _busy := false
var _loaded := {}
var _replay := false

func _init(store, installation = null) -> void:
	_store = store
	_modules = installation if installation != null else Installation.new()

func prepare(content: Dictionary, saved: Dictionary = {}, historical := false) -> String:
	if phase != "preparing" or not content.get("entities") is Dictionary or not content.has("version") or not Data.plain(content):
		return "invalid_content"
	_content = content.duplicate(true)
	var issue: String = _catalog.build(_modules.declarations)
	if not issue.is_empty():
		return issue
	_replay = historical
	battle = saved.get("battle", Vault.identity())
	branch = saved.get("branch", "") if historical else Vault.identity()
	_world = World.new(run, battle, _catalog.rules, _catalog.policy, _store, "E1")
	_agenda = Agenda.new(_world, run)
	if saved.is_empty():
		issue = _world.establish(_content.entities)
	else:
		if saved.get("versions") != _catalog.rules.versions or saved.get("content") != content:
			return "incompatible_versions"
		if not saved.get("clock") is Dictionary or not saved.get("world") is Dictionary or not saved.get("agenda") is Dictionary or not saved.get("owners") is Dictionary:
			return "incomplete_checkpoint"
		if not _clock.restore(saved.clock, Time.get_ticks_usec()):
			return "invalid_time"
		if saved.get("point") != [_clock.now, saved.world.get("count")] or not saved.has("battle") or not saved.has("branch"):
			return "inconsistent_boundary"
		issue = _world.recover(saved.world, _clock.now)
		_loaded = saved.clock.duplicate()
	if not issue.is_empty():
		return issue
	issue = _modules.assemble(_world, _agenda, _content, not saved.is_empty())
	if not issue.is_empty():
		return issue
	if not saved.is_empty():
		if not _agenda.recover(saved.agenda, _clock.now) or not _modules.restore(saved.owners):
			return "owner_restore_failed"
	issue = _modules.connect_owners()
	if not issue.is_empty():
		return issue
	phase = "ready"
	return ""

func activate() -> void:
	if phase != "ready":
		return
	if _replay:
		phase = "history"
		_modules.spatial_phase(phase)
		_clock.freeze()
		_agenda.close()
		return
	if not _loaded.is_empty():
		_clock.restore(_loaded, Time.get_ticks_usec())
		phase = "paused" if _clock.paused else "running"
	else:
		_clock.resume(run, Time.get_ticks_usec())
		phase = "running"
	_world.running = phase == "running"
	_modules.spatial_phase(phase)
	if _world.running:
		_modules.activate()

func tick(budget := 0) -> void:
	if phase != "running" or _busy:
		return
	_busy = true
	_clock.sample(run, Time.get_ticks_usec())
	_agenda.advance(_clock.now, budget)
	_modules.synchronize()
	_busy = false

func pause() -> String:
	if phase != "running" or _busy:
		return "unavailable"
	tick()
	_clock.freeze()
	_world.running = false
	phase = "paused"
	_modules.spatial_phase(phase)
	return phase

func resume() -> String:
	if phase != "paused" or not _clock.resume(run, Time.get_ticks_usec()):
		return "unavailable"
	_world.running = true
	phase = "running"
	_modules.spatial_phase(phase)
	_modules.activate()
	return phase

func finish() -> String:
	if not phase in ["running", "paused"] or _busy:
		return "unavailable"
	if phase == "running":
		pause()
	_agenda.close()
	phase = "finished"
	_modules.spatial_phase(phase)
	return phase

func save(path: String) -> Error:
	if not phase in ["running", "paused"] or _busy:
		return ERR_BUSY
	tick()
	if not _agenda.fault.is_empty() or not _modules.synchronize().is_empty():
		return ERR_CANT_CREATE
	var point: Dictionary = _world.cursor()
	var agenda: Dictionary = _agenda.capture()
	var owners: Dictionary = _modules.capture()
	if point.at != _clock.now or agenda.get("at") != point.at or not Data.plain(owners) or not Data.plain(agenda):
		return ERR_INVALID_DATA
	var manifest: Dictionary = _world.checkpoint()
	if manifest.is_empty() or manifest.count != point.seq:
		return ERR_CANT_CREATE
	return _store.save(path, {"battle": battle, "branch": branch, "clock": _clock.save(),
		"point": [point.at, point.seq], "content": _content, "versions": _catalog.rules.versions,
		"world": manifest, "agenda": agenda, "owners": owners})

func status() -> Dictionary:
	return {"phase": phase, "battle": battle, "branch": branch, "run": run, "at": _world.now,
		"settlement_fault": _agenda.fault,
		"spatial_ready": _modules.spatial_fault().is_empty()}

func perception_history() -> Dictionary:
	if not phase in ["finished", "history"]:
		return {"status": "forbidden"}
	return _modules.perception_history()

func close() -> void:
	phase = "closed"
	_clock.freeze()
	if _agenda != null:
		_agenda.close()
	if _world != null:
		_world.close()
	_modules.close()
