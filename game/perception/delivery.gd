extends RefCounted
## B2 v1. These cursors are local to a deployment and a purpose. No cursor
## arithmetic, global counts, or addresses of unobserved candidates.
const Vault = preload("../runtime/vault.gd")
const Inputs = preload("inputs.gd")
const Data = preload("../world/contract.gd")
const VERSION := 1

static func stream() -> Dictionary:
	return {"version": VERSION, "rows": [], "offset": 0, "cursor": Vault.identity(), "offered": {}, "last": ""}

static func valid(s: Dictionary, now: int) -> bool:
	if s.get("version") != VERSION or not s.get("rows") is Array or not s.get("offset") is int:
		return false
	if not s.get("cursor") is String or not s.get("offered") is Dictionary or not s.get("last") is String:
		return false
	var end = s.offered.get("end", s.offset)
	if s.offset < 0 or end < s.offset or end > s.rows.size() or not s.offered.is_empty() and not s.offered.has("next"):
		return false
	var previous := -1
	for row in s.rows:
		if not row is Dictionary or not row.get("available") is int or not row.get("id") is String or not row.get("link") is String:
			return false
		if row.available > now or row.available < previous or row.get("to", now + 1) > row.available:
			return false
		previous = row.available
	return true

static func publish(book: Dictionary, picked: Dictionary) -> void:
	var personal: Dictionary = picked.material.duplicate(true)
	var key := JSON.stringify([picked.cause, picked.contact])
	if picked.cause.is_empty():
		key = Vault.identity()
	if not book.links.has(key):
		book.links[key] = Vault.identity()
	personal.link = book.links[key]
	personal.id = Vault.identity()
	for field in ["action_trace","signal_cue","control_samples"]: picked.material.erase(field)
	if (personal.has("action_trace") or personal.has("signal_cue")) and picked.cause.size()==2:
		book.B3.get_or_add("action_sources",{})[personal.id] = picked.cause[1].duplicate()
	book.B3.rows.append(personal)
	picked.link = personal.link
	picked.fragment = personal.id
	if picked.experience.is_empty():
		return
	var keys := []
	for stream in picked.get("shocks",[]): keys.append(JSON.stringify(["passage",stream]))
	if keys.is_empty(): keys.append(JSON.stringify([personal.link, picked.experience]))
	if book.experiences.has_all(keys): return
	for key_id in keys: book.experiences[key_id] = true
	book.C5.rows.append({"id": Vault.identity(), "link": personal.link, "from": personal.from, "to": personal.to,
		"available": personal.available, "kind": picked.experience, "degree": picked.degree})

class Port:
	var _service: WeakRef
	var _actor: String
	var _role: String
	var _check: Callable
	var _version: int
	var _issued := {}

	func _init(service, actor: String, role: String, version: int, check: Callable) -> void:
		_service = weakref(service)
		_actor = actor
		_role = role
		_check = check
		_version = version

	func _book() -> Dictionary:
		var service = _service.get_ref()
		if service == null or not _check.is_valid() or _check.call() != _actor:
			return {}
		return service._authorized(_actor)

	func _error() -> String:
		if _version != VERSION:
			return "unsupported_version"
		if _role == "D3":
			return "forbidden"
		return ""

	func progress() -> Dictionary:
		if not _error().is_empty():
			return {"status": _error()}
		var book := _book()
		if book.is_empty():
			return {"status": "obsolete"}
		return {"status": "ok", "version": VERSION, "cursor": book[_role].cursor}

	func take(cursor: String, through: int, limit: int) -> Dictionary:
		if not _error().is_empty():
			return {"status": _error()}
		var book := _book()
		if book.is_empty():
			return {"status": "obsolete"}
		var stream: Dictionary = book[_role]
		if stream.cursor != cursor:
			return {"status": "invalid_cursor"}
		if limit < 1 or through < book.since or through > _service.get_ref()._point().at:
			return {"status": "invalid_range"}
		if stream.offered.is_empty():
			var end: int = stream.offset
			while end < stream.rows.size() and end - stream.offset < limit and stream.rows[end].available <= through:
				end += 1
			if end == stream.offset:
				return {"status": "ok", "version": VERSION, "items": [], "next": cursor}
			stream.offered = {"end": end, "next": Vault.identity()}
		var offer: Dictionary = stream.offered
		if stream.rows[offer.end - 1].available > through or offer.end - stream.offset > limit:
			return {"status": "outstanding_page"}
		_issued = {"start": cursor, "end": offer.next}
		return {"status": "ok", "version": VERSION, "next": offer.next,
			"items": stream.rows.slice(stream.offset, offer.end).duplicate(true)}

	func confirm(cursor: String, next: String) -> String:
		if not _error().is_empty():
			return _error()
		var book := _book()
		if book.is_empty():
			return "obsolete"
		var stream: Dictionary = book[_role]
		var status := preload("../runtime/delivery.gd").confirmation(cursor,next,stream.cursor,stream.last,
			stream.offered.get("next",""),_issued == {"start":cursor,"end":next})
		if status!="accepted": return status
		stream.last = cursor
		stream.cursor = next
		stream.offset = stream.offered.end
		stream.offered = {}
		_issued.clear()
		return "accepted"

	func submit(record: Dictionary) -> String:
		if _role != "D3" or _version != VERSION or not Data.plain(record):
			return "forbidden"
		var book := _book()
		if book.is_empty():
			return "obsolete"
		return Inputs.receipt(book, _actor, record, _service.get_ref()._point())

	func response(branch: Array) -> String:
		if _role != "D3" or _version != VERSION:
			return "forbidden"
		var book := _book()
		if book.is_empty():
			return "obsolete"
		return book.receipts.get(JSON.stringify(["D3", branch]), {}).get("state", "unknown_receipt")
