extends RefCounted
const Clock = preload("../core/clock.gd")
const Elapsed = preload("../core/elapsed.gd")
const Vault = preload("vault.gd")
const Agenda = preload("agenda.gd")
const World = preload("../world/world.gd")
const Contracts = preload("contracts.gd")
const EquipmentCheckpoint = preload("equipment_checkpoint.gd")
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
var _sites
var _pending_save := {}
var _content: Dictionary
var _busy := false
var _loaded := {}
var _replay := false

func _init(store, installation = null) -> void:
	_store = store
	_sites = preload("sites.gd").new(store,run)
	_modules = installation if installation != null else Installation.new()

func prepare(content: Dictionary, saved: Dictionary = {}, historical := false) -> String:
	var result := start(content,saved,historical)
	while result=="preparing":
		result = progress(1)
	return result

func start(content: Dictionary, saved: Dictionary = {}, historical := false) -> String:
	if phase != "preparing" or not content.get("entities") is Dictionary or not content.has("version") or not Data.plain(content):
		return "invalid_content"
	if content.entities.has("H1") or content.entities.has("H2"):
		return "E1/foreign_structure_source"
	_content = content.duplicate(true)
	var issue: String = _modules.freeze(_content.get("modules", {}).get("G6", {}), not saved.is_empty())
	if not issue.is_empty():
		return "G6/" + issue
	issue = _catalog.build(_modules.declarations)
	if not issue.is_empty():
		return issue
	_replay = historical
	if saved.get("owners",{}).get("B1") == {"empty_history":true}:
		return "B1/invalid_migration_marker"
	if not saved.is_empty() and saved.get("versions",{}).get("B1") == 2:
		saved = preload("communication_checkpoint.gd").upgrade(saved,_catalog.rules.versions.B1)
		if saved.is_empty():
			return "B1/missing_communication_history"
	if saved.get("owners",{}).get("B3") == {"empty_history":true}:
		return "B3/invalid_migration_marker"
	if not saved.is_empty() and not saved.get("versions",{}).has("B3"):
		saved = preload("memory_checkpoint.gd").upgrade(saved,_catalog.rules.versions.B3)
		if saved.is_empty():
			return "B3/missing_personal_history"
	if not saved.is_empty() and saved.get("versions",{}).get("H4")==2:
		saved = preload("personnel_checkpoint.gd").empty_upgrade(saved,_store)
		if saved.is_empty():
			return "H4/missing_personnel_history"
	if not saved.is_empty() and saved.get("versions",{}).get("E5")==2:
		saved = EquipmentCheckpoint.migrate(saved,_store)
		if saved.is_empty():
			return "E5/missing_lossless_history"
	_pending_save = saved
	if not saved.is_empty() and saved.get("versions",{}).get("H2")==2:
		var converted = _sites.migrate_unoccupied(saved,_catalog.rules.versions)
		if converted.has("error"):
			return converted.error
		_pending_save = converted
	issue = _sites.begin(_content,_pending_save)
	return "preparing" if issue.is_empty() else "H1/" + issue

func progress(amount: int) -> String:
	if phase != "preparing" or amount < 1:
		return "invalid_prepare"
	var issue: String = _sites.advance(amount)
	if issue != "":
		return issue
	var saved := _pending_save
	var historical := _replay
	var content := _content.duplicate(true)
	battle = saved.get("battle", Vault.identity())
	branch = saved.get("branch", "") if historical else Vault.identity()
	var bodies = preload("../people/body_register.gd").new()
	issue = bodies.open(content,_store,battle,branch,saved)
	if issue!="":
		return issue
	_modules.attendance = bodies
	_world = World.new(run, battle, _catalog.rules, _catalog.policy, _store, "E1")
	_agenda = Agenda.new(_world, run)
	if saved.is_empty():
		issue = _sites.initial(content.entities)
		if issue!="":
			return issue
	elif saved.get("content") != _content:
		return "incompatible_content"
	issue = _modules.deploy_equipment(content,_sites.address,_store,saved)
	if issue!="":
		return "E5/"+issue
	if saved.is_empty():
		issue = _world.establish(content.entities)
	else:
		if saved.get("versions") != _catalog.rules.versions:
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
	if not EquipmentCheckpoint.compatible(content,_world):
		return "E5/incompatible_opening"
	issue = _sites.attach(_world)
	if issue != "":
		return "H1/" + issue
	_modules.sites = _sites
	_modules.archive_store = _store
	issue = _modules.assemble(_world, _agenda, content, not saved.is_empty())
	if not issue.is_empty():
		return issue
	if not saved.is_empty():
		if not EquipmentCheckpoint.consistent(saved,_world):
			return "E5/inconsistent_history"
		if not preload("personnel_checkpoint.gd").same_boundary(saved,_world):
			return "H4/inconsistent_history"
		if not preload("communication_checkpoint.gd").consistent(saved,_world):
			return "B1/inconsistent_history"
		if not preload("memory_checkpoint.gd").consistent(saved):
			return "B3/inconsistent_history"
		if not _agenda.recover(saved.agenda, _clock.now) or not _modules.restore(saved.owners):
			return "owner_restore_failed"
	issue = _modules.connect_owners()
	if not issue.is_empty():
		return issue
	if _world.collective!=null and saved.is_empty():
		issue = _world.collective.initialize(_world.cursor())
		if issue!="":
			return "H2/"+issue
	_pending_save = {}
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
		if _world.collective!=null and _world.collective.due(_world.now):
			_agenda.advance(_world.now)
			_pause_on_fault()

func tick(budget := 0) -> void:
	if phase != "running" or _busy:
		return
	_busy = true
	_clock.sample(run, Time.get_ticks_usec())
	_agenda.advance(_clock.now, budget)
	_modules.synchronize()
	_pause_on_fault()
	_busy = false

func _pause_on_fault() -> void:
	if _agenda.fault.begins_with("physical/") or _agenda.fault.begins_with("required/"):
		_suspend()

func _suspend() -> void:
	_clock.freeze()
	_world.running = false
	phase = "paused"
	_modules.spatial_phase(phase)

func pause() -> String:
	if phase != "running" or _busy:
		return "unavailable"
	tick()
	if phase == "running":
		_suspend()
	return phase

func resume() -> String:
	if phase != "paused" or not _clock.resume(run, Time.get_ticks_usec()):
		return "unavailable"
	_world.running = true
	phase = "running"
	_modules.spatial_phase(phase)
	if _agenda.fault.begins_with("physical/") or _agenda.fault.begins_with("required/"):
		_busy = true
		_agenda.advance(_clock.now)
		_pause_on_fault()
		_busy = false
		if phase == "paused":
			return "unsettled_location"
	_modules.activate()
	return phase

func finish() -> String:
	if not phase in ["running", "paused"] or _busy:
		return "unavailable"
	if phase == "running":
		pause()
	if not _agenda.fault.is_empty() or _world.now != _clock.now:
		return "unsettled_location"
	var proof: Dictionary = preload("settlement.gd").conclude(_world,battle,branch,_sites.address,
		_modules.attendance.actors,_content.get("modules",{}).get("D4",{}),_catalog.rules.versions)
	if proof.has("error"):
		return proof.error
	var equipment: Dictionary = _modules.seal_equipment(battle,branch,proof)
	if equipment.has("error"):
		return equipment.error
	var memory_issue: String = _modules.seal_memory(battle)
	if memory_issue != "":
		return memory_issue
	var medical: Dictionary = _modules.seal_attendance()
	if medical.has("error"):
		return medical.error
	var failure: String = _sites.commit(_world,_modules.site_evolution(),medical,equipment)
	if failure != "":
		return failure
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
		"world": manifest, "buildings":_sites.capture(), "agenda": agenda, "owners": owners})

func status() -> Dictionary:
	return {"phase": phase, "battle": battle, "branch": branch, "run": run, "at": _world.now,
		"settlement_fault": _agenda.fault,
		"spatial_ready": _modules.spatial_fault().is_empty()}

func casualty_history() -> Dictionary:
	if phase not in ["finished","history"]:
		return {"status":"forbidden"}
	return _modules.casualty_history()

func memory_history() -> Dictionary:
	if not phase in ["finished","history"]:
		return {"status":"forbidden"}
	return _modules.memory_history()

func communication_history() -> Dictionary:
	if not phase in ["finished","history"]:
		return {"status":"forbidden"}
	return _modules.communication_history()

func structure_history(seq: int, ids: Array) -> Dictionary:
	if phase not in ["finished","history"]:
		return {"status":"forbidden"}
	return _world.structural_history(seq,ids,true,true)

func perception_history() -> Dictionary:
	if not phase in ["finished", "history"]:
		return {"status": "forbidden"}
	return _modules.perception_history()

func close() -> void:
	phase = "closed"
	_sites.close()
	_clock.freeze()
	if _agenda != null:
		_agenda.close()
	if _world != null:
		_world.close()
	_modules.close()
