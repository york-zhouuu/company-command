extends RefCounted
## X4 owns the transition. The domain participants own all preparation and recovery decisions.
const Timebase = preload("../core/clock.gd")
const Point = preload("../world/point.gd")
const Data = preload("../world/contract.gd")
var run := preload("vault.gd").identity()
var phase := "preparing"
var battle: String
var branch: String
var _clock = Timebase.new(run,preload("../core/elapsed.gd").new())
var _agenda = preload("agenda.gd").new(null,run)
var _graph = preload("assembly.gd").new()
var _driver
var _archive
var _storage
var _build: Array
var _source := {}
var _prior := {}
var _historical := false
var _busy := false
var _clock_state := {}
var _stop := ""
var _checkpoint_issue := ""
var _terminal := {}
var _frozen := {}

func _init(store, build: Array) -> void:
	_storage = store
	_archive = preload("../persistence/archive.gd").new(store)
	_build = build

func start(content: Dictionary, saved: Dictionary, history: bool) -> String:
	if phase!="preparing" or not content.has("version") or not content.get("entities") is Dictionary or not Data.plain(content):
		return "invalid_content"
	if not saved.is_empty() and saved.get("content")!=content: return "incompatible_content"
	_source = content.duplicate(true)
	_historical = history
	if history and not saved.has("branch"): return "history/no_conclusion"
	var identity: Dictionary = _archive.identity(saved,history)
	identity.run = run
	identity.restoring = not saved.is_empty()
	battle = identity.battle
	branch = identity.branch
	var issue: String = _graph.register(_build,identity,_agenda)
	if issue!="": return issue
	for key in ["driver","conclusion"]:
		if _graph.role(key)==null: return "missing_role/"+key
	_driver = _graph.role("driver")
	_agenda.attach(_driver)
	issue = _driver.define(_graph.contributors("schema"))
	if issue!="": return issue
	_archive.allow_history(_graph.contributors("history").keys())
	_prior = _archive.decode(saved,history,_driver.versions(),_graph.versions(),_graph.contributors("import_prior"))
	if _prior.has("error"): return _prior.error
	if not _prior.is_empty():
		identity.sealed = _archive.sealed_info()
		identity.admissions = _archive.admissions()
		identity.prior_opening = _archive.imported_opening()
		identity.empty_evidence = _prior.get("empty_evidence",{})
		_clock_state = _prior.clock.duplicate()
		if not _clock.restore(_clock_state,Time.get_ticks_usec()): return "invalid_clock"
	issue = _graph.connect_all(_prior.get("owners",{}))
	if issue=="": issue = _graph.start(_source,_storage)
	return "preparing" if issue=="" else issue

func progress(amount: int) -> String:
	if phase!="preparing" or _busy or amount<1: return "invalid_prepare"
	_busy = true
	var issue: String = _graph.advance(amount)
	if issue=="": issue = _prepare()
	_busy = false
	return issue

func _prepare() -> String:
	var plan := _source.duplicate(true)
	var problem: String = _graph.open(plan)
	if problem!="": return problem
	problem = _driver.establish(plan,_prior.get("world",{}),_clock.now)
	if problem!="": return problem
	problem = _graph.mount(plan)
	if problem!="": return problem
	if not _prior.is_empty():
		if not _agenda.recover(_prior.agenda,_clock.now,not _prior.has("manifest")): return "agenda/inconsistent_boundary"
		if not _prior.has("manifest"): _graph.legacy_defaults(_prior.get("approved_empty",[]))
		problem = _graph.restore_all(_prior.owners)
		if problem!="": return problem
	problem = _graph.ready_all()
	if problem=="": problem = _agenda.resolve_observers()
	if problem=="": problem = _driver.initialize()
	if problem!="": return problem
	if not _prior.is_empty():
		var restored: Dictionary = _graph.capture()
		var proof: Dictionary = _graph.evidence(restored,_driver.point())
		if proof.has("error"): return proof.error
		problem = _archive.compare(proof.records)
		if problem!="": return problem
	_prior.clear()
	phase = "ready"
	return ""

func _change(next: String) -> void:
	phase = next
	_graph.stage(phase)

func activate() -> void:
	if phase!="ready": return
	if _historical:
		_clock.freeze()
		_agenda.close()
		_change("history")
		return
	if _clock_state.is_empty():
		_clock.resume(run,Time.get_ticks_usec())
	else:
		_clock.restore(_clock_state,Time.get_ticks_usec())
	_change("paused" if _clock.paused else "running")
	if phase=="running":
		_graph.collect()
		_advance(0)

func busy() -> bool:
	return _busy

func _refresh() -> String:
	for operation in _graph.contributors("refresh").values():
		var error: String = operation.call()
		if error!="": return error
	return ""

func _advance(budget: int) -> void:
	_busy = true
	_agenda.advance(_clock.now,budget)
	_stop = _agenda.fault
	if _stop=="" and _agenda.public_boundary(): _stop = _refresh()
	if _stop!="":
		_clock.freeze()
		_change("paused")
	_busy = false

func tick(budget := 0) -> void:
	if _busy or phase!="running": return
	_clock.sample(run,Time.get_ticks_usec())
	_advance(budget)

func pause() -> String:
	if _busy or phase!="running": return "unavailable"
	tick()
	if phase=="running":
		_clock.freeze()
		_change("paused")
	return phase

func resume() -> String:
	if _busy or phase!="paused" or not _clock.resume(run,Time.get_ticks_usec()): return "unavailable"
	_change("running")
	if _stop!="": _advance(0)
	if _stop!="": return _stop
	_graph.collect()
	_advance(0)
	return phase if _stop == "" else _stop

func _snapshot() -> Dictionary:
	_checkpoint_issue = "unsettled_boundary"
	if _stop!="" or not _agenda.public_boundary(): return {}
	var source_error := _refresh()
	if source_error != "":
		_checkpoint_issue = source_error
		return {}
	var cut: Dictionary = _driver.point()
	var schedule: Dictionary = _agenda.capture()
	if schedule.get("at")!=cut.at or cut.at!=_clock.now: return {}
	var states: Dictionary = _graph.capture()
	if states.is_empty() or not Data.plain(states) or not Data.plain(schedule): return {}
	var evidence: Dictionary = _graph.evidence(states,cut)
	if evidence.has("error"):
		_checkpoint_issue = evidence.error
		return {}
	var world: Dictionary = _driver.checkpoint()
	if world.get("count")!=cut.seq or not Point.same(cut,_driver.point()): return {}
	_checkpoint_issue = ""
	return _archive.compose(battle,branch,cut,_clock.save(),_driver.versions(),_graph.versions(),
		evidence.records,_source,world,states,schedule)

func save(path: String) -> Error:
	if _busy: return ERR_BUSY
	if phase=="finished":
		return _storage.save(path,_archive.slot()) if _permitted("outcome") else ERR_CANT_CREATE
	if phase not in ["paused","running"] or not _agenda.public_boundary(): return ERR_BUSY
	tick()
	var snapshot := _snapshot()
	if snapshot.is_empty(): return ERR_BUSY
	var result: Error = _archive.publish(snapshot,path)
	if result != OK: _checkpoint_issue = "storage/" + error_string(result)
	return result

func finish(mode := "finish") -> String:
	if _busy: return "unavailable"
	if phase=="finished": return phase
	if phase=="running": pause()
	if phase=="paused":
		_frozen = _snapshot()
		if _frozen.is_empty(): return _checkpoint_issue
		for check in _graph.contributors("before_end").values():
			var reason: String = check.call()
			if reason != "": return reason
		var proof: Dictionary = _graph.role("conclusion").conclude(mode,_driver.versions())
		if proof.has("error"): return proof.error
		_terminal = proof
		_change("settling")
	if phase!="settling": return "unavailable"
	_busy = true
	var error: String = _archive.commit(_frozen,_terminal,_graph.registers())
	_busy = false
	if error!="": return error
	_agenda.close()
	_change("finished")
	return phase

func _permitted(use: String) -> bool:
	return phase in ["history","finished"] and _archive.permits(use,battle,branch,Point.saved(_driver.point()),_driver.versions())

func history(use: String,args: Array = []) -> Dictionary:
	if not _permitted(use): return {"status":"forbidden"}
	if use=="outcome": return _archive.outcome()
	var consumers: Dictionary = _graph.contributors("history")
	return consumers[use].callv(args) if consumers.has(use) else {"status":"forbidden"}

func status() -> Dictionary:
	return {"phase":phase,"run":run,"battle":battle,"branch":branch,"at":_driver.point().at,"settlement_fault":_stop,"checkpoint_fault":_checkpoint_issue}

func close() -> void:
	if phase=="closed": return
	_clock.freeze()
	phase = "closed"
	_graph.close()
	_driver = null
	_source.clear()
	_prior.clear()

func content() -> Dictionary:
	return _source.duplicate(true)
