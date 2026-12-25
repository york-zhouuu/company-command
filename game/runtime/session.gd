extends RefCounted
## X4 owns the transition. The domain participants own all preparation and recovery decisions.
const Timebase = preload("../core/clock.gd")
const Point = preload("../world/point.gd")
const Data = preload("../world/contract.gd")
var run := preload("vault.gd").identity()
var phase := "preparing"
var battle: String
var branch: String
var _sample := Time.get_ticks_usec
var _clock = Timebase.new(run,preload("../core/elapsed.gd").new())
var _agenda = preload("agenda.gd").new(null,run)
var _graph = preload("assembly.gd").new()
var _driver
var _archive
var _build: Array
var _source := {}
var _opening := {}
var _prior := {}
var _clients := {}
var _essential := {}
var _historical := false
var _committed := false
var _busy := false
var _clock_state := {}
var _stop := ""
var _checkpoint_issue := ""
var _terminal := {}
var _frozen := {}

func _init(store, records, build: Array, device_clock := Time.get_ticks_usec) -> void:
	_sample = device_clock
	_archive = preload("../persistence/archive.gd").new(store,records,run)
	_build = build

func start(content: Dictionary, saved: Dictionary, history: bool, reopening := {}, selection := {}) -> String:
	if phase!="preparing" or not content.has("version") or not content.get("entities") is Dictionary or not Data.plain(content):
		return "invalid_content"
	if not saved.is_empty() and saved.get("content")!=content: return "incompatible_content"
	_source = content.duplicate(true)
	_opening = _source.duplicate(true)
	_historical = history
	if history and not saved.has("branch"): return "history/no_conclusion"
	if not reopening.is_empty() and not selection.is_empty(): return "multiple_sources"
	if not saved.is_empty() and (not saved.get("battle") is String or not saved.get("branch") is String): return "invalid_identity"
	var identity: Dictionary = _archive.identity(saved,history)
	var pending: String = _archive.pin(saved,reopening if not reopening.is_empty() else selection,content,history)
	if pending!="": return pending
	identity.campaign_use = _archive.purpose()
	identity.run = run
	identity.restoring = not saved.is_empty()
	identity.mode = "history" if history else ("resume" if identity.restoring else "new")
	battle = identity.battle
	branch = identity.branch
	var issue: String = _graph.register(_build,identity,_agenda,preload("../product.gd").REGISTERS)
	if issue!="": return issue
	for key in ["driver","conclusion","end_display"]:
		if _graph.role(key)==null: return "missing_role/"+key
	_driver = _graph.role("driver")
	_agenda.attach(_driver)
	issue = _driver.define(_graph.contributors("schema"))
	if issue!="": return issue
	_archive.allow_history(_graph.contributors("history").keys())
	_prior = _archive.decode(saved,history,_driver.versions(),_graph.versions(),_graph.contributors("import_prior"),_graph.contributors("upgrade"))
	if _prior.has("error"): return _prior.error
	if not _prior.is_empty():
		_opening = _prior.content.duplicate(true)
		identity.admissions = _archive.admissions()
		identity.prior_opening = _archive.imported_opening()
		identity.empty_evidence = _prior.get("empty_evidence",{})
		_clock_state = _prior.clock.duplicate()
		if not _clock.restore(_clock_state,_sample.call()): return "invalid_clock"
	issue = _graph.connect_all(_prior.get("owners",{}))
	if issue=="": issue = _graph.connect_clients(preload("../product.gd").CLIENT_NEEDS,_clients)
	if issue=="" and not _historical:
		_essential = _graph.contributors("essential")
		if _essential.is_empty(): return "missing_essential_provider"
	if issue=="": issue = _graph.start(_opening,_archive)
	if issue=="" and not reopening.is_empty(): issue = check_reopening(reopening,content)
	return "preparing" if issue=="" else issue

func essential() -> String:
	if phase=="closed": return "obsolete"
	for check in _essential.values():
		var issue: String = check.call()
		if issue!="": return issue
	return ""

func device(instance: String, owner: String, use: String, args := []) -> Dictionary:
	if instance!=run or phase=="closed" or not _clients.get(owner,{}).has(use): return {"status":"obsolete"}
	if use=="G6.scene":
		if not _committed and phase!="ready": return {"status":"unavailable"}
	elif not _committed or phase not in ["running","paused"]: return {"status":"unavailable"}
	return _clients[owner][use].callv(args)

func progress(amount: int) -> String:
	if phase!="preparing" or _busy or amount<1: return "invalid_prepare"
	_busy = true
	var issue: String = _graph.advance(amount)
	if issue=="": issue = _prepare()
	_busy = false
	return issue

func _prepare() -> String:
	var plan := _opening.duplicate(true)
	var problem: String = _graph.open(plan)
	if problem!="": return problem
	problem = _driver.establish(plan,_prior.get("world",{}),_clock.now)
	if problem!="": return problem
	problem = _graph.mount(plan)
	if problem!="": return problem
	if not _prior.is_empty():
		if not _agenda.recover(_prior.agenda,_clock.now,not _prior.has("manifest")): return "agenda/inconsistent_boundary"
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
		if not _historical:
			for restore_facts in _graph.contributors("restore_facts").values():
				problem = restore_facts.call()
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
		_clock.resume(run,_sample.call())
	else:
		_clock.restore(_clock_state,_sample.call())
	_change("paused" if _clock.paused else "running")
	if phase=="running":
		_graph.collect()
		_advance(0)

func confirm_source() -> String:
	return _archive.finalize_opening()

func publication() -> Dictionary:
	return _archive.publication() if phase in ["settling","finished"] else {}

func confirm_loss(displayed: Dictionary) -> String:
	if phase!="settling" or displayed!=publication(): return "publication_changed"
	match displayed.state:
		"unknown": retry_finish() # A pending publication only performs the original lookup.
		"unpublished": _archive.refresh_availability()
		_: return "busy"
	if phase!="settling" or displayed!=publication(): return "publication_changed"
	return ""

func reading(key: String) -> bool:
	return _historical and _archive.terminal_id()==key

func restricted() -> bool:
	return not _historical and _archive.purpose()=="local"

func commit_activation(stopped := false) -> void:
	# Candidate activation and opening settlement may still fail. Only Battle
	# can commit the new clock and enable effects outside the selected graph.
	if _committed or phase not in ["running","paused","history"]: return
	if stopped and phase=="running":
		_clock.freeze()
		_change("paused")
	_committed = true
	if phase == "running":
		_clock.restore(_clock.save(),_sample.call())
	for listener in _graph.contributors("committed").values():
		listener.call(run)

func restart_source() -> Dictionary:
	if not _committed or _historical: return {"error":"restart/not_playable"}
	if busy() or phase == "settling": return {"error":"busy"}
	if phase not in ["running","paused","finished"]: return {"error":"obsolete"}
	return _archive.restart_source(_source)

func check_reopening(expected: Dictionary, opening: Dictionary) -> String:
	if _committed or _historical or phase not in ["preparing","running","paused"]: return "restart/not_playable"
	if _source != opening: return "restart/changed_content"
	var actual: Dictionary = _archive.restart_source(_source)
	if actual.has("error"): return actual.error
	return "" if actual.origin == expected else "restart/changed_origin"

func settled_for_switch() -> bool:
	if phase in ["history","finished"]: return true
	return phase=="paused" and _stop=="" and _agenda.public_boundary() and _driver.point().at==_clock.now

func locked() -> bool:
	return _busy or (_accepted!="" and phase in ["paused","settling"])

func has_offer() -> bool:
	return not _offer.is_empty()

func still_authorized(key: String) -> bool:
	return reading(key) and not _authorized("outcome").is_empty()

func fresh_only() -> bool:
	return _archive.from_legacy()

func busy() -> bool:
	return _busy or (_accepted!="" and phase=="paused")

func _refresh() -> String:
	for operation in _graph.contributors("refresh").values():
		var error: String = operation.call()
		if error!="": return error
	return ""

func _advance(budget: int, allow_dispatch := false) -> void:
	_busy = true
	var cutoff := 0
	if _committed and phase=="running":
		# Seal all currently available replies before taking the clock sample.
		# Only the owner sees its input. Future publications wait for the next cut.
		var incoming := []
		for collect_input in _graph.contributors("ingress").values():
			incoming.append(collect_input.call())
		var start: int = _clock.now
		cutoff = _sample.call()
		_clock.sample(run,cutoff)
		for deliver in incoming:
			deliver.call(run,start,_clock.now,cutoff)
	_agenda.advance(_clock.now,budget)
	_stop = _agenda.fault
	if _stop=="" and _agenda.public_boundary(): _stop = _refresh()
	if _stop=="" and allow_dispatch and _committed and phase=="running" and _agenda.public_boundary() and _driver.point().at==_clock.now:
		for ready_to_send in _graph.contributors("caught_up").values():
			ready_to_send.call(run,_clock.now,cutoff)
	if _stop!="":
		_clock.freeze()
		_change("paused")
	_busy = false

func tick(budget := 0, allow_dispatch := true) -> void:
	if _busy or phase!="running": return
	_advance(budget,allow_dispatch)

func pause() -> String:
	if _busy or phase!="running": return "unavailable"
	tick(0,false)
	if phase=="running":
		_clock.freeze()
		_change("paused")
	return phase

func resume() -> String:
	if _accepted!="" or has_offer(): return "confirmation_pending"
	if _busy or phase!="paused" or not _clock.resume(run,_sample.call()): return "unavailable"
	_change("running")
	if _stop!="": _advance(0)
	if _stop!="": return _stop
	_graph.collect()
	_advance(0,true)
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

func recovery() -> Dictionary:
	return _archive.recovery() if _committed and phase in ["running","paused"] else {}

func save(path) -> Error:
	if busy() or has_offer(): return ERR_BUSY
	if phase=="finished":
		return _archive.save_terminal(path) if not _authorized("outcome").is_empty() else ERR_CANT_CREATE
	if phase not in ["paused","running"] or not _agenda.public_boundary(): return ERR_BUSY
	tick(0,false)
	var snapshot := _snapshot()
	if snapshot.is_empty(): return ERR_BUSY
	var result: Error = _archive.publish(snapshot,path)
	if result != OK: _checkpoint_issue = "storage/" + error_string(result)
	return result

# A proposal is private to this live instance. Never put its nonce into a
# snapshot. A confirmed boundary can only be retried with the same reason.
var _offer := {}
var _accepted := ""

func _end_view() -> Dictionary:
	if phase!="paused" or _stop!="" or not _agenda.public_boundary(): return {"error":"unsettled_boundary"}
	var view: Dictionary = _graph.role("end_display").end_display()
	if view.has("error"): return view
	view.options = _graph.role("conclusion").end_options()
	view.at = _driver.point().at
	return view

func request_finish(mode: String) -> Dictionary:
	if _busy or _accepted!="" or phase not in ["running","paused"]: return {"error":"unavailable"}
	_offer.clear()
	if phase=="running": pause()
	var view := _end_view()
	if view.has("error"):
		return view
	if mode not in view.options:
		return {"error":"unavailable_reason","options":view.options}
	var token := preload("vault.gd").identity()
	_offer = {"token":token,"mode":mode,"cut":_driver.point(),"view":view.duplicate(true)}
	view.token = token
	view.reason = mode
	return view

func cancel_finish(token: String) -> String:
	if _busy or phase!="paused" or token!=_offer.get("token"): return "obsolete"
	_offer.clear()
	return phase

func confirm_finish(token: String) -> String:
	if _busy or phase!="paused" or token!=_offer.get("token"): return "obsolete"
	if not Point.same(_offer.cut,_driver.point()) or _offer.view!=_end_view():
		_offer.clear()
		return "obsolete"
	_accepted = _offer.mode
	_offer.clear()
	return retry_finish()

func retry_finish() -> String:
	if _busy: return "unavailable"
	if phase=="finished": return phase
	if _accepted=="": return "confirmation_required"
	if phase=="paused":
		_frozen = _snapshot()
		if _frozen.is_empty(): return _checkpoint_issue
		for check in _graph.contributors("before_end").values():
			var reason: String = check.call()
			if reason!="": return reason
		var parent: Dictionary = _archive.parent_disposition()
		if parent.has("error"): return parent.error
		var proof: Dictionary = _graph.role("conclusion").conclude(_accepted,_driver.versions(),parent)
		if proof.has("error"): return proof.error
		_terminal = proof
		_change("settling")
	if phase!="settling": return "unavailable"
	_busy = true
	var error: String = _archive.commit(_frozen,_terminal,_graph.registers())
	_busy = false
	if error!="": return error
	_frozen.clear()
	_terminal = {}
	_agenda.close()
	_change("finished")
	return phase

func _authorized(use: String) -> Dictionary:
	if phase not in ["history","finished"]: return {}
	return _archive.authorized(use,battle,branch,Point.saved(_driver.point()),_driver.versions())

func history(use: String,args: Array = []) -> Dictionary:
	var approval := _authorized(use)
	if approval.is_empty(): return {"status":"forbidden"}
	if use=="outcome": return preload("../visibility/service.gd").debrief(approval)
	var consumers: Dictionary = _graph.contributors("history")
	return consumers[use].callv(args) if consumers.has(use) else {"status":"forbidden"}

func status() -> Dictionary:
	return {"phase":phase,"run":run,"battle":battle,"branch":branch,"at":_driver.point().at,"settlement_fault":_stop,"checkpoint_fault":_checkpoint_issue,
		"publication":publication(),"only_this_battle":restricted()}

func close() -> void:
	if phase=="closed": return
	_committed = false
	_clock.freeze()
	phase = "closed"
	_clients.clear()
	_essential.clear()
	_graph.close()
	_archive.close()
	_driver = null
	_source.clear()
	_prior.clear()

