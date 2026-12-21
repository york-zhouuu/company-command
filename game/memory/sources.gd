extends RefCounted
## Each upstream has its own cursor and acknowledgement. The ledger and its
## imports are saved together before an acknowledgement can be forgotten.
var bind_personal: Callable
var bind_messages: Callable
var ports := {}
var cursors := {}
var pending := {}
var adopted := {}

func bind(actor: String, term: int) -> String:
	if ports.has(actor) and ports[actor].term == term:
		return ""
	var proof := {"observer":actor,"term":term}
	var personal = bind_personal.call(proof,1)
	var messages = bind_messages.call(proof,1) if term > 0 else null
	if personal == null or term > 0 and messages == null:
		return "E1/invalid_personal_binding"
	ports[actor] = {"term":term,"B1":messages,"B2":personal}
	return ""

func message(actor: String, op: String, args: Dictionary) -> Dictionary:
	var port = ports.get(actor,{}).get("B1")
	return {"status":"unavailable"} if port == null else port.request(op,args)

func pull(actor: String, term: int, now: int, limit: int, consume: Callable) -> String:
	var issue := bind(actor,term)
	if issue != "":
		return issue
	var names := ["B2"]
	if term > 0:
		names.append_array(["withdrawals","notice","portions"])
	for use in names:
		var error := _drain(actor,use,now,limit,consume)
		if error != "":
			if error == "obsolete":
				ports.erase(actor)
			return use + "/" + error
	return ""

func _drain(actor: String, use: String, at: int, limit: int, consume: Callable) -> String:
	var personal := use == "B2"
	var port = ports[actor].B2 if personal else ports[actor].B1
	var key := JSON.stringify([actor,0 if personal else ports[actor].term,use])
	var state: Dictionary = port.progress() if personal else port.progress(use)
	if state.status != "ok":
		return state.status
	if state.version != 1:
		return "unsupported_version"
	if pending.has(key) and pending[key].next == state.cursor:
		pending.erase(key)
		cursors[key] = state.cursor
	if cursors.get(key,state.cursor) != state.cursor:
		return "cursor_conflict"
	cursors[key] = state.cursor
	while true:
		var cursor: String = cursors[key]
		var page: Dictionary = port.take(cursor,at,limit) if personal else port.take(use,cursor,at,limit)
		if page.status != "ok":
			return page.status
		if page.items.is_empty():
			if personal and pending.has(key):
				return "missing_offered_page"
			pending.erase(key)
			return ""
		if personal and pending.has(key) and pending[key].next != page.next:
			return "replaced_observation"
		pending[key] = {"from":cursor,"next":page.next,"items":[]}
		for item in page.items:
			var id := JSON.stringify([key,item.id])
			pending[key].items.append(id)
			if adopted.has(id):
				continue
			var data: Dictionary = item if personal else item.data
			consume.call(actor,use,data.duplicate(true),item.id)
			adopted[id] = at
			if personal and ports[actor].B1 != null and item.has("link"):
				message(actor,"notice",{"id":item.id,"link":item.link})
		var result: String = port.confirm(cursor,page.next) if personal else port.confirm(use,cursor,page.next).status
		if result not in ["accepted","duplicate"]:
			return result
		cursors[key] = page.next
		pending.erase(key)
	return ""

func capture() -> Dictionary:
	return {"cursors":cursors,"pending":pending,"adopted":adopted}

func restore(data: Dictionary) -> bool:
	for key in ["cursors","pending","adopted"]:
		if not data.get(key) is Dictionary:
			return false
		set(key,data[key])
	for key in pending:
		if cursors.get(key) != pending[key].from:
			return false
		for id in pending[key].items:
			if not adopted.has(id):
				return false
	ports.clear()
	return true
