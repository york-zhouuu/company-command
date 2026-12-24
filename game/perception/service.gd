extends RefCounted
## B2. Only the settlement callback can open observations. The agenda job
## is a deadline, not a world mutation or a decision on behalf of an actor.
const Inputs = preload("inputs.gd")
const Sampling = preload("sampling.gd")
const Senses = preload("senses.gd")
const Attention = preload("attention.gd")
const Delivery = preload("delivery.gd")
const FORMAT := "personal-perception/2"
const FIXED := "personal-perception/1"
const ALARM := "observe"
var _issue: Callable
var _clock
var _ports := {}
var _phase := "preparing"
var _books := {}
var _profiles := {}
var _readers := {}
var _last := []
var _serial := 0
# Only retries of this live callback can skip work. Saved rounds are history.
var _dispatch := -1
var _gathered := {}
var _saved := {}
var _survey
var _started := false
var _recognition := {}
var _legacy := false
var exterior = preload("exterior.gd").new()

func external_readers() -> Dictionary:
	return {"pull":exterior.publish,"exchanges":exterior.engagements}

func local_surface(actor: String, ref: String, now: int) -> Dictionary:
	return exterior.patch(actor,ref,now)

func install(issue: Callable, channel, content: Dictionary, _restoring: bool) -> String:
	if content.get("version", 1) != 1:
		return "unsupported_version"
	_issue = issue
	_clock = channel
	return ""

func bind_reading(channel, owner: String) -> void:
	_recognition[owner] = channel

func _point() -> Dictionary:
	return _ports.point.call()

func _cut(pair: Array) -> Dictionary:
	return {"run": _point().run, "seq": pair[0], "at": pair[1]}

func _new_book(grant: Dictionary, start: Dictionary) -> Dictionary:
	return {"entry": start.seq, "since": start.at, "profile": grant.key, "revision": grant.revision,
		"active": true, "cursor": [start.seq, start.at], "observed": [start.seq, start.at],
		"deadline": start.at, "closed_before": start.at, "attention": {"held": {}, "recover": 0},
		"receipts": {}, "waiting": [], "contacts": {}, "links": {}, "experiences": {},
		"B3": Delivery.stream(), "C5": Delivery.stream(), "history": []}

func _refresh(cut: Dictionary) -> String:
	var present: Dictionary = _ports.attendance.call()
	for actor in _profiles.keys():
		if not present.has(actor):
			for channel in _recognition.values():
				channel.settle(actor,cut,true)
			_books[actor].active = false
			_retire(_books[actor])
			exterior.release(actor,cut.at)
			_books[actor].ended = [cut.seq, cut.at]
			_release(actor)
			_profiles.erase(actor)
	for actor in present:
		if _profiles.has(actor):
			continue
		var grant: Dictionary = present[actor]
		if _books.has(actor) and not _books[actor].active:
			return "C2/reused_attendance"
		if not _books.has(actor):
			var start := cut if _legacy else _cut([grant.seq, grant.since])
			_books[actor] = _new_book(grant, start)
		_profiles[actor] = grant.profile
	return ""

func connect_owners(settings: Dictionary, surface: Callable, resources: Dictionary) -> String:
	exterior.bind(settings,surface)
	_ports = resources
	var cut := _point()
	if not _saved.is_empty():
		if not _recover(cut):
			return "B2/incompatible_checkpoint"
		_saved.clear()
	else:
		_last = [cut.seq, cut.at]
	return _refresh(cut)

func _release(actor: String) -> void:
	if _readers.has(actor):
		_readers[actor].revoke()
		_readers.erase(actor)

func set_phase(phase: String) -> void:
	_phase = phase
	if phase != "running" and _survey != null:
		_survey.cancel()
	if phase != "running":
		for actor in _readers.keys():
			_release(actor)

func collect() -> void:
	if not _started:
		_started = true
		_plan(_point().at)

func _plan(at: int) -> String:
	var prior: Dictionary = _clock.result(ALARM)
	var due := -1
	for actor in _profiles:
		var next: int = _books[actor].deadline
		due = next if due == -1 else mini(due, next)
	var edge := maxi(at,due) if due >= 0 else -1
	var ticket: Dictionary = _clock.revise(ALARM,prior.generation,edge)
	return "" if ticket.status in ["scheduled","cancelled"] else "B2/" + ticket.status

func prepare(_job: Dictionary, _at: int) -> Dictionary:
	return {"result": {"status": "due"}}

func observe_boundary(cut: Dictionary, serial: int) -> String:
	if _phase != "running": return ""
	if serial!=_dispatch:
		_dispatch = serial
		_gathered.clear()
	var issue := _refresh(cut)
	if not issue.is_empty():
		return issue
	for actor in _profiles:
		var book: Dictionary = _books[actor]
		if _gathered.has(actor):
			continue
		# A mid-window focus change can expire before the original alarm.
		var current: Dictionary = _ports.conditions.call(actor, cut)
		if current.status != "ok":
			return "E2/" + current.status
		if book.get("awake", true) != current.awake:
			book.deadline = cut.at
		book.awake = current.awake
		if current.focus.has("until"):
			book.deadline = mini(book.deadline, current.focus.until)
		if not _readers.has(actor):
			_readers[actor] = _issue.call({"actor": actor})
			if _readers[actor] != null:
				var held := Inputs.contacts(_readers[actor], _profiles[actor], _cut(book.observed), _cut(book.cursor))
				if held.has("error"):
					_release(actor)
					return held.error
		var reader = _readers[actor]
		if reader == null:
			_readers.erase(actor)
			return "E1/observer"
		issue = _gather(actor, reader, book, cut, serial)
		if not issue.is_empty():
			return issue
		_gathered[actor] = true
	var scheduling := _plan(cut.at)
	if not scheduling.is_empty():
		return scheduling
	_last = [cut.seq, cut.at]
	_serial = serial
	_legacy = false
	return ""

func _gather(actor: String, reader, book: Dictionary, cut: Dictionary, serial: int) -> String:
	var p: Dictionary = _profiles[actor]
	# Re-enter an open exposure interval on its original basis. The reader's
	# permission to use a reference is transient, never part of a checkpoint.
	var signals := Inputs.contacts(reader, p, _cut(book.cursor), cut)
	if signals.has("error"):
		return signals.error
	for item in signals.items:
		book.contacts[JSON.stringify(item.ref)] = item
		if item.data.has("sentence") or item.data.has("interrupted"):
			book.deadline = mini(book.deadline,cut.at)
	book.cursor = signals.covered
	if cut.at >= book.deadline:
		# Take the accumulated bodily experience once per actual observation.
		var issue := Inputs.acquire(book, actor, reader, _ports, cut)
		if not issue.is_empty():
			return issue
		var result := _resolve(actor, reader, book, cut, serial, p)
		if not result.is_empty():
			return result
		reader.release_stimuli(cut.seq)
	book.round = serial
	return ""

func _resolve(actor: String, reader, book: Dictionary, cut: Dictionary, serial: int, p: Dictionary) -> String:
	var state: Dictionary = _ports.conditions.call(actor, cut)
	if state.status != "ok":
		return "E2/" + state.status
	var spans: Array = _ports.begin.call(reader,_cut(book.observed),cut)
	if spans.is_empty(): return "E2/missing_observation_window"
	_survey = Sampling.new(reader,_ports,p,spans,book.closed_before)
	var senses = Senses.new(actor, p, _ports, _survey)
	var feedback := []
	for key in book.waiting:
		feedback.append(book.receipts[key].item)
	var receipts := {}
	senses.feedback(feedback, cut.run, receipts)
	senses.vision(_survey.vision())
	var pending_attention: Dictionary = book.attention.duplicate(true)
	senses.signals(reader, book.contacts.values(), receipts, book.closed_before,pending_attention,cut.at)
	if not _survey.fault.is_empty() or not senses.fault.is_empty():
		var reason: String = _survey.fault if not _survey.fault.is_empty() else senses.fault
		_survey.cancel()
		_survey = null
		return reason
	var attention = Attention.new(p,pending_attention)
	attention.resolve(senses.cues, cut.at, state.awake)
	book.attention = pending_attention
	for decision in attention.noticed:
		Delivery.publish(book, decision)
		if not decision.heard.is_empty():
			_ports.heard.call(actor,decision.heard,cut.at,decision.fragment)
		exterior.observe(actor,decision,cut.at)
		decision.erase("ticket")
		for sample in decision.visual: sample.erase("ticket")
		for channel in _recognition.values():
			channel.noticed(actor,decision)
	for channel in _recognition.values():
		channel.settle(actor,cut)
	exterior.end_interval(actor,cut.at)
	_ports.finish.call(reader)
	book.history.append({"round": serial, "start": book.observed, "end": [cut.seq, cut.at],
		"coverage": _survey.coverage, "gaps": _survey.gaps, "physical": senses.omissions,
		"missed": attention.missed, "noticed": attention.noticed, "receipts": book.waiting.duplicate(),
		"contacts": book.contacts.values().map(_history_contact), "attention": book.attention.duplicate(true)})
	_survey = null
	book.waiting.clear()
	book.contacts.clear()
	book.observed = [cut.seq, cut.at]
	book.closed_before = cut.at
	book.deadline = cut.at + p.period
	var release: int = state.focus.get("until", 0)
	if release > cut.at:
		book.deadline = mini(book.deadline, release)
	if book.attention.recover > cut.at:
		book.deadline = mini(book.deadline, book.attention.recover)
	return ""

func bind_use(actor: String, role: String, version: int, check: Callable):
	if role not in ["D3","B3","C5"] or not _profiles.has(actor): return null
	return Delivery.Port.new(self,actor,role,version,check)

func _authorized(actor: String) -> Dictionary:
	return _books.get(actor,{}) if _phase=="running" and _profiles.has(actor) else {}

# Only the publication reference and personal coverage survive a save.
# Full data is reissued on behalf of the original observer, never trusted
# as a second copy of the stimulus.
static func _retire(book: Dictionary) -> void:
	for key in book.contacts:
		book.contacts[key] = _link(book.contacts[key])

static func _link(item: Dictionary) -> Dictionary:
	var link := {"ref":item.ref,"segment":item.segment,"contacts":item.contacts}
	if item.has("flow"): link.flow = item.flow
	return link

func _paid(reader, book: Dictionary, profile: Dictionary, cut: Dictionary) -> bool:
	var history: Array = book.history
	if history.is_empty():
		return book.observed==[book.entry,book.since] and book.attention=={"held":{},"recover":0}
	var expected: Array = book.observed
	var windows := []
	# Trace continuity back to the last gap. Same-time publications may
	# carry a stream across several windows with no additional duration.
	for i in range(history.size()-1,-1,-1):
		var step: Dictionary = history[i]
		if step.get("end")!=expected or not _valid_cut(step.get("start"),cut): return false
		if windows.is_empty() and step.get("attention")!=book.attention: return false
		var start: Array = step.start
		if start[0]>expected[0] or start[1]>expected[1] or start[0]<book.entry or start[1]<book.since: return false
		var past := Inputs.contacts(reader,profile,_cut(start),_cut(expected))
		if past.has("error"): return false
		var reached := []
		var moving := false
		for item in past.items:
			reached.append(_history_contact(item))
			if item.has("flow"): moving = true
		if step.get("contacts")!=reached: return false
		if moving and _saved.format==FIXED: return false
		windows.push_front({"items":past.items,"first":start[1],"last":expected[1],"attention":step.attention})
		expected = start
		if not moving and start[1]<step.end[1]: break
		if i==0 and expected!=[book.entry,book.since]: return false
	var paid := {}
	for window in windows:
		Senses.paid_intervals(window.items,window.first,window.last,paid)
		if window.attention.get("passages",{})!=paid: return false
	return true

static func _history_contact(item: Dictionary) -> Dictionary:
	return {"ref":item.ref,"root":item.root,"effect":item.effect,"branch":item.branch,
		"segment":item.segment,"contacts":item.contacts}

func _reopen(reader,book: Dictionary,profile: Dictionary,cut: Dictionary) -> bool:
	if not _paid(reader,book,profile,cut): return false
	reader.release_stimuli(book.observed[0])
	var page := Inputs.contacts(reader,profile,_cut(book.observed),_cut(book.cursor))
	if page.has("error") or page.items.size()!=book.contacts.size(): return false
	var current := {}
	for item in page.items:
		var ref := JSON.stringify(item.ref)
		var prior = book.contacts.get(ref)
		if not prior is Dictionary: return false
		if _saved.format==FIXED:
			if item.has("flow") or not prior.get("published") is Dictionary: return false
			prior.published.run = cut.run
			if prior!=item: return false
		elif prior!=_link(item): return false
		current[ref] = item
	book.contacts = current
	return true

func _saved_books() -> Dictionary:
	var books := {}
	for actor in _books:
		var live: Dictionary = _books[actor]
		var saved := live.duplicate()
		saved.contacts = {}
		for key in live.contacts: saved.contacts[key] = _link(live.contacts[key])
		books[actor] = saved.duplicate(true)
	return books

func capture() -> Dictionary:
	var cut := _point()
	return {"format": FORMAT, "point": [cut.seq, cut.at], "last": _last.duplicate(),
		"exterior":exterior.capture().duplicate(true),"round": _serial, "books": _saved_books(), "started": _started}

func restore(state: Dictionary) -> bool:
	_legacy = state == {"legacy_boundary": true}
	if _legacy:
		return true
	if state.get("format") not in [FORMAT,FIXED] or not state.get("books") is Dictionary:
		return false
	_saved = state.duplicate(true)
	return true

func _recover(cut: Dictionary) -> bool:
	if _saved.get("point") != [cut.seq, cut.at] or not _saved.get("round") is int or not _saved.get("started") is bool:
		return false
	if not _valid_cut(_saved.get("last"), cut) or _saved.last[0]!=cut.seq:
		return false
	var grants: Dictionary = _ports.attendance.call()
	var due := -1
	for actor in grants:
		if not _saved.books.get(actor) is Dictionary:
			return false
	for actor in _saved.books:
		var book: Dictionary = _saved.books[actor]
		if book.get("active") != grants.has(actor) or not _valid_cut(book.get("cursor"), cut) or not _valid_cut(book.get("observed"), cut):
			return false
		for field in ["contacts", "receipts", "links", "experiences", "attention", "B3", "C5"]:
			if not book.get(field) is Dictionary:
				return false
		if not book.get("history") is Array or not book.get("waiting") is Array:
			return false
		if not Delivery.valid(book.B3, cut.at) or not Delivery.valid(book.C5, cut.at):
			return false
		for key in book.waiting:
			if not book.receipts.has(key) or book.receipts[key].state != "accepted":
				return false
		if not book.get("since") is int or not book.get("entry") is int or not book.get("closed_before") is int or not book.get("deadline") is int:
			return false
		if not book.attention.get("held") is Dictionary or not book.attention.get("recover") is int:
			return false
		if not book.active:
			_retire(book)
			continue
		var grant: Dictionary = grants[actor]
		if book.get("profile") != grant.key or book.get("revision") != grant.revision or book.since < grant.since or book.entry < grant.seq:
			return false
		if _saved.started and book.get("round")!=_saved.round: return false
		if book.cursor!=_saved.last or book.observed[1]>book.cursor[1] or book.cursor[0]<book.entry or book.cursor[1]<book.since: return false
		if book.deadline < cut.at or book.closed_before != book.observed[1] or book.observed[0] > book.cursor[0]:
			return false
		var reader = _issue.call({"actor": actor})
		if reader == null:
			return false
		if _ports.windows.call(actor, _cut(book.observed), _cut(book.cursor)).is_empty() or _ports.conditions.call(actor, _cut(book.cursor)).status != "ok":
			reader.revoke()
			return false
		var accepted := _reopen(reader,book,grant.profile,cut)
		reader.revoke()
		if not accepted: return false
		due = book.deadline if due == -1 else mini(due, book.deadline)
	var work: Dictionary = _clock.pending_work()
	if _saved.started and due>=0:
		if work.size()!=1 or not work.has(ALARM): return false
		var alarm: Dictionary = work[ALARM]
		if alarm.due!=due or alarm.continuous or alarm.get("condition","")!="" or alarm.data!={}: return false
	elif not work.is_empty(): return false
	if not exterior.restore(_saved.get("exterior",{})): return false
	_books = _saved.books.duplicate(true)
	_last = _saved.last.duplicate()
	_serial = _saved.round
	_started = _saved.started
	return true

static func _valid_cut(pair, cut: Dictionary) -> bool:
	return pair is Array and pair.size() == 2 and pair[0] is int and pair[1] is int and pair[0] >= 1 and pair[0] <= cut.seq and pair[1] >= 0 and pair[1] <= cut.at

func history() -> Dictionary:
	if not _phase in ["finished", "history"]:
		return {"status": "forbidden"}
	return {"status": "ok", "format": FORMAT, "people": _saved_books()}

func close() -> void:
	set_phase("closed")
	_ports.clear()
	exterior.close()
	_recognition.clear()
	_profiles.clear()
	_gathered.clear()
	_books.clear()
	_issue = Callable()
	_clock = null
