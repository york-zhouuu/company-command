extends RefCounted
## Opaque per-audience cursors. Taking a page never grants continued
## permission to the underlying material.
const Vault = preload("../runtime/vault.gd")
var streams := {}
var issued := {}
var history := []
var requests := {}

static func address(actor: String, term: int, role: String, use: String) -> String:
	return JSON.stringify([actor,term,role,use])

static func request_key(scope: Dictionary, op: String, args: Dictionary) -> String:
	return JSON.stringify([scope.actor,scope.term,scope.owner,scope.post,op,args.id,args.get("generation",1),args.get("revision") if op == "delegate" else null])

# The idempotency key stays opaque. Only accepted changes carry a declaration.
func record_request(key: String, scope: Dictionary, op: String, args: Dictionary, reply: Dictionary, at: int) -> void:
	var receipt := {"args":args,"reply":reply,"at":at}
	if op in ["subscribe","revoke"] and reply.status in ["accepted","revoked"]:
		receipt.subscription = {"op":op,"actor":scope.actor,"term":scope.term,"owner":scope.owner,"post":scope.post}
	requests[key] = receipt

func subscription_receipts(now: int):
	var changes := []
	for key in requests:
		var receipt = requests[key]
		if not key is String or not receipt is Dictionary or not receipt.get("args") is Dictionary or not receipt.get("reply") is Dictionary:
			return null
		var args: Dictionary = receipt.args
		var status = receipt.reply.get("status")
		if not receipt.has("subscription"):
			if status == "revoked" or (status == "accepted" and args.get("subscription") is Dictionary):
				return null
			continue
		var scope = receipt.subscription
		if not scope is Dictionary or scope.get("owner") != "E1" or scope.get("op") not in ["subscribe","revoke"]:
			return null
		if not scope.get("actor") is String or not scope.get("term") is int or not scope.get("post") is String or not args.has("id") or request_key(scope,scope.op,args) != key:
			return null
		var adding: bool = scope.op == "subscribe"
		var request = args.get("subscription")
		if status != ("accepted" if adding else "revoked") or (adding and not request is Dictionary):
			return null
		var id = request.get("id") if adding else request
		if not id is String or not receipt.get("at") is int or receipt.at < 0 or receipt.at > now:
			return null
		changes.append({"id":id,"actor":scope.actor,"term":scope.term,"at":receipt.at,"request":request if adding else null})
	return changes

# The B4 page can contain earlier versions than the latest sample.
func reports_match(delivered: Callable) -> bool:
	for key in streams:
		for row in streams[key].rows:
			var guard: Dictionary = row.guard
			if not guard.has("subscription"):
				continue
			if not guard.get("actor") is String or not guard.get("term") is int or key != address(guard.actor,guard.term,"B4","reports"):
				return false
			if not row.get("data") is Dictionary or not row.get("at") is int or not delivered.call(guard,row.data,row.at):
				return false
	return true

func log_event(event: String, at: int, data: Dictionary) -> void:
	history.append({"at":at,"event":event,"data":data.duplicate(true)})

func stream(key: String) -> Dictionary:
	if not streams.has(key):
		streams[key] = {"cursor":Vault.identity(),"offer":{},"last":"","rows":[]}
	return streams[key]

func append(key: String, now: int, data: Dictionary, guard: Dictionary = {}) -> void:
	var row := {"at":now,"id":Vault.identity(),"data":data.duplicate(true),"guard":guard.duplicate(true)}
	stream(key).rows.append(row)
	log_event("released",now,{"address":key,"item":row})

func prune(allowed: Callable) -> void:
	for key in streams:
		var s: Dictionary = streams[key]
		var kept := []
		for row in s.rows:
			if row.guard.is_empty() or allowed.call(row.guard):
				kept.append(row)
		if kept.size() != s.rows.size():
			s.rows = kept
			s.offer = {}
			issued.erase(key)

func page(key: String, args: Dictionary, token: String, now: int) -> Dictionary:
	var s := stream(key)
	var cursor: String = args.get("cursor","")
	if args.page == "progress":
		return {"status":"ok","cursor":s.cursor,"version":1}
	if args.page == "confirm" and cursor != "" and cursor == s.last and args.get("next") == s.cursor:
		return {"status":"duplicate","cursor":s.cursor}
	if s.cursor != cursor:
		return {"status":"invalid_cursor","cursor":s.cursor}
	if args.page == "confirm":
		if s.offer.is_empty() or s.offer.next != args.get("next") or issued.get(key) != token:
			return {"status":"invalid_cursor","cursor":s.cursor}
		s.rows = s.rows.slice(s.offer.size_used)
		s.last = s.cursor
		s.cursor = s.offer.next
		s.offer = {}
		issued.erase(key)
		return {"status":"accepted","cursor":s.cursor}
	if args.page != "take" or args.get("limit",0) < 1 or args.get("through",now+1) > now:
		return {"status":"invalid_range"}
	var items := []
	var size_used: int = s.offer.get("size_used",args.limit)
	for row in s.rows:
		if row.at > args.through or items.size() >= mini(args.limit,size_used):
			break
		items.append({"id":row.id,"at":row.at,"data":row.data.duplicate(true)})
	if not s.offer.is_empty() and items.size() != size_used:
		return {"status":"outstanding_page"}
	if not items.is_empty():
		if s.offer.is_empty():
			s.offer = {"next":Vault.identity(),"size_used":items.size()}
		issued[key] = token
	return {"status":"ok","items":items,"next":s.offer.get("next",cursor),"version":1}

func capture() -> Dictionary:
	return {"streams":streams,"history":history,"requests":requests}

func restore(saved: Dictionary, at: int) -> bool:
	if not saved.get("streams") is Dictionary or not saved.get("requests") is Dictionary or not saved.get("history") is Array:
		return false
	for s in saved.streams.values():
		if not s.get("rows") is Array or not s.get("cursor") is String or not s.get("offer") is Dictionary:
			return false
		if not s.offer.is_empty() and (s.offer.get("size_used",0) < 1 or s.offer.size_used > s.rows.size() or not s.offer.has("next")):
			return false
		for row in s.rows:
			if row.get("at",at+1) > at or not row.get("guard") is Dictionary:
				return false
	streams = saved.streams
	history = saved.history
	requests = saved.requests
	return true
