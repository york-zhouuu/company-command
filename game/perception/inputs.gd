extends RefCounted
## Personal deliveries. No read access to reservations, routes or task state.
const FORMS := {"E3": ["motion", "effort", "stopped", "assisted"], "D2": ["waiting", "blocked"], "D3": ["receipt"]}

static func accept(book: Dictionary, item: Dictionary, actor: String, until: Dictionary) -> String:
	if item.actor != actor or not item.form in FORMS.get(item.owner, []):
		return "forbidden"
	var key := JSON.stringify([item.owner, item.branch])
	if book.receipts.has(key):
		var old: Dictionary = book.receipts[key]
		return ("duplicate" if old.state == "accepted" else old.state) if old.item == item else "conflict"
	if item.seq > until.seq or item.to > until.at:
		return "pending"
	if item.to < book.since or item.from > item.to or item.seq < book.entry:
		return "expired"
	var state := "expired" if item.to < book.closed_before else "accepted"
	book.receipts[key] = {"item": item.duplicate(true), "state": state, "received": until.at}
	if state == "accepted":
		book.waiting.append(key)
	return state

static func acquire(book: Dictionary, actor: String, reader, ports: Dictionary, through: Dictionary) -> String:
	for owner in ["D2", "E3"]:
		var port = ports[owner].call(reader)
		if port == null:
			return owner + "/forbidden"
		while true:
			var page: Dictionary = port.take()
			if page.status != "ok" or page.get("version") != 1:
				return owner + "/" + page.status
			if page.items.is_empty():
				break
			for entry in page.items:
				var item: Dictionary = entry.duplicate(true)
				var token: String = item.receipt
				item.erase("receipt")
				item.erase("basis")
				var result := accept(book, item, actor, through) if item.owner == owner else "forbidden"
				var reply: String = port.respond(token, result)
				if result == "pending" or reply != result and reply != "duplicate":
					return owner + "/" + reply
	return ""

static func contacts(reader, p: Dictionary, after: Dictionary, end: Dictionary) -> Dictionary:
	var left := after
	var items := []
	while left != end:
		var page: Dictionary = reader.stimuli(left, end, p.range, p.channels.keys())
		if not page.status in ["ok", "partial"]:
			return {"error": "E2/" + page.status}
		if page.format != "stimuli/2" or page.through != end or page.point == left:
			return {"error": "E2/invalid_coverage"}
		items.append_array(page.items)
		left = page.point
	return {"items": items, "covered": [left.seq, left.at]}

static func receipt(book: Dictionary, actor: String, signed: Dictionary, cut: Dictionary) -> String:
	if signed.get("version") != 1 or not signed.get("medium") in ["touch", "light"]:
		return "forbidden"
	for key in ["root", "branch", "effect", "ref"]:
		if not signed.get(key) is Array or signed[key].is_empty():
			return "invalid_request"
	for key in ["from", "to", "seq"]:
		if not signed.get(key) is int:
			return "invalid_request"
	# A receipt annotates a physically delivered contact. It cannot create one.
	var item := {"owner": "D3", "actor": actor, "form": "receipt", "from": signed.from, "to": signed.to,
		"seq": signed.seq, "branch": signed.branch, "root": signed.root, "effect": signed.effect,
		"data": {"medium": signed.medium, "ref": signed.ref}}
	var key := JSON.stringify(["D3", item.branch])
	if book.receipts.has(key):
		return "duplicate" if book.receipts[key].item == item else "conflict"
	if item.to < book.closed_before:
		return "expired"
	var proof: Dictionary = book.contacts.get(JSON.stringify(signed.ref), {})
	if proof.is_empty():
		return "pending" if item.seq > book.cursor[0] else "forbidden"
	if proof.kind != ("body" if signed.medium == "touch" else "light") or proof.root != signed.root or proof.effect != signed.effect:
		return "conflict"
	for span in proof.contacts:
		if span.from <= item.from and item.to <= span.to and span.seq == item.seq:
			return accept(book, item, actor, cut)
	return "forbidden"
