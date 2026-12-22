extends RefCounted
## One producer, one durable book. Only the restricted Port crosses into B2.
## Actor is a non-reusable E2 attendance id, never a post or a person's name.
const VERSION := 1
const ACCEPTED := ["accepted", "duplicate"]
const RETURNED := ["forbidden", "expired", "conflict"]
var _owner: String
var _rows := {}
var _next := {}
var _pending := {}
var _closed := false

func _init(owner: String) -> void:
	_owner = owner

# Keep the original action reference private. A receipt is evidence of
# processing, not permission to expose the request or E4's diagnosis.
func record(actor: String, job: Dictionary, form: String, start: int, point: Dictionary, proof: Dictionary, detail: Dictionary = {}) -> String:
	var key := JSON.stringify([job.id, job.generation, actor, form, start, point.at])
	var item := {"actor": actor, "from": start, "to": point.at, "seq": point.seq,
		"root": proof.root.duplicate(), "effect": proof.effect.duplicate(),
		"form": form, "data": detail.duplicate(true)}
	if job.get("trace",{}).has(actor):
		item.trace = job.trace[actor].duplicate(true)
	if _rows.has(key):
		return "duplicate" if _rows[key].item == item else "conflict"
	# Only extend unissued, continuous work in the same observation window.
	# The serial and original key remain stable until B2 takes the row.
	if form in ["motion","effort","assisted","waiting"]:
		for prior in _pending.get(actor,{}):
			var prior_row: Dictionary = _rows[prior]
			var last: Dictionary = prior_row.item
			if prior_row.request != job.id or prior_row.generation != job.generation or prior_row.get("issued",false):
				continue
			if last.get("trace")!=item.get("trace"): continue
			if last.form != form or last.to != start or last.root != item.root:
				continue
			if form == "motion":
				if last.data.finished:
					continue
				item.data.distance += last.data.distance
			elif last.data != item.data:
				continue
			item.from = last.from
			prior_row.get_or_add("first_end",last.to)
			prior_row.item = item
			return "pending"
	var serial: int = _next.get(actor, 0) + 1
	_next[actor] = serial
	var row := {"item": item, "state": "pending", "request": job.id, "generation": job.generation, "serial": serial}
	_rows[key] = row
	_pending.get_or_add(actor, {})[key] = true
	return "pending"

func personal(actor: String, since: int, run: String, active: Callable):
	return Port.new(self, actor, since, run, active) if not _closed else null

func _take(actor: String, since: int, count: int) -> Array:
	var result := []
	for key in _pending.get(actor, {}):
		var item: Dictionary = _rows[key].item
		if item.from >= since:
			_rows[key].issued = true
			result.append(key)
			if result.size() == count:
				break
	return result

func _respond(key: String, status: String) -> String:
	var row: Dictionary = _rows[key]
	if row.state != "pending":
		return "duplicate" if row.state in ACCEPTED and status in ACCEPTED else row.state
	if status == "pending":
		return status
	if not status in ACCEPTED and not status in RETURNED:
		return "invalid_receipt"
	row.state = status
	row.erase("issued")
	_pending[row.item.actor].erase(key)
	return status

func returns_for(id: String, generation: int) -> Array:
	var failures := []
	for row in _rows.values():
		if row.request == id and row.generation == generation and row.state in RETURNED:
			failures.append({"actor": row.item.actor, "form": row.item.form, "at": row.item.to, "status": row.state})
	return failures

func capture() -> Dictionary:
	return {"version": VERSION, "owner": _owner, "rows": _rows.duplicate(true)}

func restore(saved: Dictionary, facts) -> bool:
	if saved.get("version") != VERSION or saved.get("owner") != _owner or not saved.get("rows") is Dictionary:
		return false
	var pending := {}
	var serials := {}
	for key in saved.rows:
		var row = saved.rows[key]
		if not row is Dictionary or not row.get("item") is Dictionary or not row.get("request") is String or not row.get("generation") is int:
			return false
		var item: Dictionary = row.item
		if not item.get("actor") is String or not item.get("form") is String or not item.get("data") is Dictionary:
			return false
		if not item.get("from") is int or not item.get("to") is int or item.from < 0 or item.to < item.from:
			return false
		var end = row.get("first_end",item.to)
		if not end is int or end < item.from or end > item.to:
			return false
		if key != JSON.stringify([row.request, row.generation, item.actor, item.form, item.from, end]):
			return false
		if row.get("serial") != serials.get(item.actor, 0) + 1:
			return false
		serials[item.actor] = row.serial
		if not facts.confirmed(item.actor, item):
			return false
		if row.get("state") == "pending":
			pending.get_or_add(item.actor, {})[key] = true
		elif not row.get("state") in ACCEPTED and not row.get("state") in RETURNED:
			return false
	_rows = saved.rows.duplicate(true)
	_pending = pending
	_next = serials
	return true

func close() -> void:
	_closed = true
	_pending.clear()

class Port:
	var _book
	var _actor: String
	var _since: int
	var _run: String
	var _active: Callable
	var _offered := {}
	var _last := {}
	var _batch := 0

	func _init(book, actor: String, since: int, run: String, active: Callable) -> void:
		_book = book
		_actor = actor
		_since = since
		_active = active
		_run = run

	func _valid() -> bool:
		return not _book._closed and _active.is_valid() and _active.call()

	func take(limit: int = 64) -> Dictionary:
		if not _valid():
			return {"status": "obsolete"}
		if limit <= 0:
			return {"status": "invalid_request"}
		for token in _offered.keys():
			if _book._rows[_offered[token]].state != "pending":
				_offered.erase(token)
		if _offered.is_empty():
			var keys: Array = _book._take(_actor, _since, limit)
			if not keys.is_empty():
				_batch += 1
				_last.clear()
				for key in keys:
					var token := JSON.stringify([_run, get_instance_id(), _batch, _offered.size()])
					_offered[token] = key
		var items := []
		for token in _offered:
			var row: Dictionary = _book._rows[_offered[token]]
			var item: Dictionary = row.item.duplicate(true)
			item.receipt = token
			item.basis = {"run": _run, "at": item.to, "seq": item.seq}
			item.owner = _book._owner
			item.branch = [item.owner, row.serial]
			items.append(item)
		return {"status": "ok", "version": VERSION, "items": items}

	func respond(receipt: String, status: String) -> String:
		if not _valid():
			return "obsolete"
		if not _offered.has(receipt):
			return _last.get(receipt, "unknown_receipt")
		var result: String = _book._respond(_offered[receipt], status)
		if result in ACCEPTED or result in RETURNED:
			_offered.erase(receipt)
			_last[receipt] = result
		return result

static func proves(saved: Dictionary, request: Dictionary) -> bool:
	for row in saved.rows.values():
		if row.item.actor==request.actor and row.item.get("trace")==request.trace and row.state in ACCEPTED: return true
	return false
