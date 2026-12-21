extends RefCounted
## W15. Only confirmed effects can issue quantities. One use consumes its
## entire input. A residual is a new output, never a second use of the input.
var _world
var _channel
var _requests := {}
var _routes := {}
var _receivers := {}

func install(world, agenda, routes: Dictionary, receivers: Dictionary) -> void:
	_world = world
	world.bind_partition(self)
	_channel = agenda.bind("E2.portions",self)
	_routes = routes
	_receivers = receivers

func for_owner(role: String) -> Dictionary:
	if not _routes.has(role):
		return {}
	return {"submit":submit.bind(role),"receipt":receipt.bind(role),"available":available.bind(role),
		"assigned":assigned.bind(role)}

# H3 receives only its assigned portion. H5 cannot spend the same branch.
func assigned(after: int, limit: int, role: String) -> Dictionary:
	if _world==null or not _world.running or after<0 or limit<=0:
		return {"status":"unavailable"}
	var eligible := []
	for key in _requests:
		var result: Dictionary = _channel.result(key)
		if result.status not in ["applied","already_applied"]:
			continue
		for slot in _requests[key].division.get("pass",{}):
			var transfer: Dictionary = _requests[key].division["pass"][slot]
			if transfer.to==role:
				eligible.append({"source":result.effect.duplicate(),"slot":slot,"contact":transfer.contact.duplicate(true)})
	eligible.sort_custom(_earlier)
	if after>eligible.size():
		return {"status":"obsolete"}
	var page: Array = eligible.slice(after,mini(after+limit,eligible.size()))
	return {"status":"ok","items":page,"next":after+page.size()}

static func _earlier(a: Dictionary, b: Dictionary) -> bool:
	if a.source[0]!=b.source[0]:
		return a.source[0]<b.source[0]
	if a.source[1]!=b.source[1]:
		return a.source[1]<b.source[1]
	return a.slot<b.slot

func available(source: Array, slot: String, role: String) -> Dictionary:
	if _world==null or not _world.running:
		return {}
	var lot: Dictionary = _world.entitlement(source,slot,role)
	if lot.is_empty():
		return {}
	return {"amount":lot.amount,"unit":lot.unit,"kind":lot.kind,"until":lot.until,
		"claimed":_requests.has(JSON.stringify([source,slot])),"origin":lot.get("exit",null)}

func submit(source: Array, slot: String, at: int, division: Dictionary, role: String) -> Dictionary:
	if _world==null or not _world.running or not _world.persistable(division) or not _world.persistable(source):
		return {"status":"unavailable"}
	var key := JSON.stringify([source,slot])
	var request := {"source":source.duplicate(),"slot":slot,"at":at,"role":role,"division":division.duplicate(true)}
	var generation := 0
	if _requests.has(key):
		var previous: Dictionary = _channel.result(key)
		if _requests[key].role!=role:
			return {"status":"forbidden"}
		if previous.status in ["pending","applied","already_applied"]:
			if _requests[key].division!=division or _requests[key].at!=at:
				return {"status":"conflict"}
			return previous
		generation = previous.generation
	var lot: Dictionary = _world.entitlement(source,slot,role)
	if lot.is_empty() or at>lot.until or at<_world.now:
		return {"status":"missing_basis"}
	var remaining: float = lot.amount
	var shares: Dictionary = division.get("shares",{})
	var transfers: Dictionary = division.get("pass",{})
	if shares.is_empty() and transfers.is_empty():
		return {"status":"missing_shares"}
	var tokens := shares.keys()
	tokens.sort()
	for token in tokens:
		var item: Dictionary = shares[token]
		var hit: Dictionary = item.get("basis",{})
		if hit.has("exit") and not hit.exit is Vector3:
			return {"status":"invalid_exit"}
		if not token is String or token=="" or item.get("to") not in _routes[role] or not item.get("subject") is String:
			return {"status":"invalid_delivery"}
		if hit.has("processed") or hit.has("layers") or not hit.get("point") is Vector3 or not hit.get("normal") is Vector3 or not hit.normal.is_normalized():
			return {"status":"invalid_contact"}
		if not (hit.get("work") is float or hit.get("work") is int) or not is_finite(hit.work) or hit.work<=0 or hit.work>remaining:
			return {"status":"invalid_measure"}
		remaining -= hit.work
	for label in transfers:
		var assignment: Dictionary = transfers[label]
		if not label is String or label in ["","balance"] or shares.has(label) or assignment.get("to")==role or assignment.get("to") not in ["H3","H5"]:
			return {"status":"invalid_assignment"}
		if not assignment.get("contact") is Dictionary or not assignment.contact.get("point") is Vector3:
			return {"status":"missing_contact"}
		var measure: float = assignment.get("amount",0)
		if measure<=0 or measure>remaining or not is_finite(measure):
			return {"status":"invalid_measure"}
		remaining -= measure
	var stopped: float = division.get("stopped",0)
	if not is_finite(stopped) or stopped<0 or stopped>remaining:
		return {"status":"invalid_partition"}
	request.remainder = remaining-stopped
	var result: Dictionary = _channel.plan(key,generation,at,request)
	if result.status=="scheduled":
		_requests[key] = request
	return result

func prepare(job: Dictionary, at: int) -> Dictionary:
	var data: Dictionary = job.data
	if _requests.get(job.id)!=data:
		return {"result":{"status":"unconfirmed_assignment"}}
	var lot: Dictionary = _world.entitlement(data.source,data.slot,data.role)
	if lot.is_empty() or lot.until<at:
		return {"result":{"status":"expired"}}
	var targets := [lot.subject]
	for entry in data.division.shares.values():
		targets.append(entry.subject)
	var port = _world.partition_access(self,data.role,targets,at)
	if port==null:
		return {"result":{"status":"forbidden"}}
	var cut: Dictionary = port.cursor()
	var draft = port.begin(job.id,lot.subject,"partition",cut)
	draft.derive(data.source)
	draft.record = {"parent":data.source,"slot":data.slot,"unit":lot.unit,"stopped":data.division.get("stopped",0)}
	if data.remainder>0:
		var rest := lot.duplicate(true)
		rest.amount = data.remainder
		draft.record.issues = {"balance":rest}
	for label in data.division.get("pass",{}):
		var transfer: Dictionary = data.division["pass"][label]
		var assigned_lot := lot.duplicate(true)
		assigned_lot.amount = transfer.amount
		assigned_lot.delegate = transfer.to
		assigned_lot.exit = transfer.contact.point
		draft.record.get_or_add("issues",{})[label] = assigned_lot
	for token in data.division.shares:
		var item: Dictionary = data.division.shares[token]
		var kind = port.read(item.subject,["kind"]).get("facts",{}).get("kind")
		if kind!=_receivers[item.to].kind:
			return {"result":{"status":"unavailable_recipient"}}
		var part = port.begin(job.id,item.subject,"portion",cut,token)
		var payload := {"type":"impact","basis":item.basis,"allocation":job.id,"share":token,
			"parent":data.source,"slot":data.slot,"unit":lot.unit,"kind":lot.kind,"until":lot.until}
		# The receiver gets only previously signed contact ranges. A fresh
		# contact cannot borrow credentials from the last contact.
		if lot.has("coverage") and lot.coverage.get("subject")==item.subject and lot.coverage.at==at and lot.coverage.point==item.basis.point:
			payload.coverage = lot.coverage
		part.deliver(item.to,payload)
		draft.include(part)
	return {"group":draft}

func receipt(source: Array, slot: String, token: String, role: String) -> Dictionary:
	var key := JSON.stringify([source,slot])
	var request: Dictionary = _requests.get(key,{})
	if request.get("role")!=role:
		return {"status":"unknown"}
	var result: Dictionary = _channel.result(key)
	if result.status not in ["applied","already_applied"]:
		return {"status":result.status}
	if token.is_empty():
		return {"status":"applied","effect":result.effect,"balance":request.remainder}
	var share: Dictionary = request.division.shares.get(token,{})
	if share.is_empty():
		return {"status":"unknown"}
	var response: Dictionary = _receivers[share.to].read.call(share.subject,key,token,role)
	return {"status":"pending"} if response.status=="unknown" else response

func capture() -> Dictionary:
	return {"version":1,"requests":_requests.duplicate(true)}

func restore(data: Dictionary) -> bool:
	if data.get("version")!=1 or not data.get("requests") is Dictionary:
		return false
	for key in data.requests:
		var r: Dictionary = data.requests[key]
		if key!=JSON.stringify([r.source,r.slot]) or _world.entitlement(r.source,r.slot,r.role).is_empty() or _channel.result(key).status=="absent":
			return false
	_requests = data.requests.duplicate(true)
	return true

func close() -> void:
	_receivers.clear()
	_world = null
