extends "../runtime/delivery.gd"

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

