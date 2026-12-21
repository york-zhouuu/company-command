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
	return {"progress":progress.bind(role),"submit":submit.bind(role),"receipt":receipt.bind(role),"available":available.bind(role),
		"assigned":assigned.bind(role)}

# H3 receives only its assigned portion. H5 cannot spend the same branch.
func assigned(after: int, limit: int, role: String) -> Dictionary:
	if _world==null or not _world.running or after<0 or limit<=0:
		return {"status":"unavailable"}
	var eligible := []
	for key in _requests:
		var result: Dictionary = _result(key)
		if result.status not in ["applied","already_applied"]:
			continue
		for slot in _requests[key].division.get("pass",{}):
			var transfer: Dictionary = _requests[key].division["pass"][slot]
			if transfer.to==role:
				eligible.append({"seq":result.effect[0],"at":result.at,"source":result.effect.duplicate(),"slot":_requests[key].get("prefix","")+slot,"contact":transfer.contact.duplicate(true)})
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
	var lot: Dictionary = _lot(source,slot,role)
	if lot.is_empty():
		return {}
	return {"amount":lot.amount,"unit":lot.unit,"kind":lot.kind,"until":lot.until,
		"claimed":_requests.has(JSON.stringify([source,slot])),"origin":lot.get("exit",null)}

func _allocate(source: Array, slot: String, at: int, division: Dictionary, role: String) -> Dictionary:
	if _world==null or not _world.running or not _world.persistable(division) or not _world.persistable(source):
		return {"status":"unavailable"}
	division = division.duplicate(true)
	division.get_or_add("shares",{})
	var key := JSON.stringify([source,slot])
	var request := {"source":source.duplicate(),"slot":slot,"at":at,"role":role,"division":division.duplicate(true)}
	var generation := 0
	if _requests.has(key):
		var previous: Dictionary = _result(key)
		if _requests[key].role!=role:
			return {"status":"forbidden"}
		if previous.status in ["pending","applied","already_applied"]:
			if _requests[key].division!=division or _requests[key].at!=at:
				return {"status":"conflict"}
			return previous
		generation = previous.generation
	var lot: Dictionary = _lot(source,slot,role)
	if lot.is_empty() or at>lot.until or at<_world.now:
		return {"status":"missing_basis"}
	var remaining: float = lot.amount
	if not division.get("shares",{}) is Dictionary or not division.get("pass",{}) is Dictionary: return {"status":"invalid_division"}
	var shares: Dictionary = division.get("shares",{})
	var transfers: Dictionary = division.get("pass",{})
	if division.has("transit") and (role!="H3" or not division.transit is Dictionary or not division.transit.get("due") is int or division.transit.due<=at or division.transit.due>lot.until):
		return {"status":"invalid_interval"}
	if not division.has("transit") and shares.is_empty() and transfers.is_empty() and division.get("stopped",0)<=0:
		return {"status":"missing_disposition"}
	request.division.shares = shares.duplicate(true)
	var tokens := shares.keys()
	for name in tokens:
		if not name is String: return {"status":"invalid_token"}
	tokens.sort()
	for token in tokens:
		if not shares[token] is Dictionary: return {"status":"invalid_delivery"}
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
		if not transfers[label] is Dictionary: return {"status":"invalid_assignment"}
		var assignment: Dictionary = transfers[label]
		if not label is String or label in ["","balance"] or shares.has(label) or assignment.get("to")==role or assignment.get("to") not in ["H3","H5"]:
			return {"status":"invalid_assignment"}
		if not assignment.get("contact") is Dictionary or not assignment.contact.get("point") is Vector3:
			return {"status":"missing_contact"}
		if assignment.to=="H3":
			var target: Dictionary = _world.row_at(assignment.contact.get("subject",""),_world.cursor())
			if target.get("kind") not in ["vehicle","component"] or not assignment.contact.get("normal") is Vector3 or assignment.contact.normal.is_zero_approx():
				return {"status":"missing_vehicle_basis"}
		if not _routes.has(assignment.to): return {"status":"missing_consumer"}
		var measure: float = assignment.get("amount",0)
		if measure<=0 or measure>remaining or not is_finite(measure):
			return {"status":"invalid_measure"}
		remaining -= measure
	var stopped: float = division.get("stopped",0)
	if not is_finite(stopped) or stopped<0 or stopped>remaining:
		return {"status":"invalid_partition"}
	request.remainder = remaining-stopped
	return {"status":"ready","request":request,"lot":lot,"generation":generation,"key":key}

func submit(source: Array, slot: String, at: int, division: Dictionary, role: String) -> Dictionary:
	var offer := _allocate(source,slot,at,division,role)
	if offer.status!="ready": return offer
	if offer.lot.has("delivery") or division.has("transit"): return {"status":"requires_ack"}
	var result: Dictionary = _channel.plan(offer.key,offer.generation,at,offer.request)
	if result.status=="scheduled": _requests[offer.key] = offer.request
	return result

func prepare(job: Dictionary, at: int) -> Dictionary:
	var data: Dictionary = job.data
	if _requests.get(job.id)!=data:
		return {"result":{"status":"unconfirmed_assignment"}}
	var lot: Dictionary = _lot(data.source,data.slot,data.role)
	if lot.is_empty() or lot.until<at:
		return {"result":{"status":"expired"}}
	return _draft(job.id,data,lot,at,"")

func _draft(key: String,data: Dictionary,lot: Dictionary,at: int,prefix: String) -> Dictionary:
	var targets := [lot.subject]
	for entry in data.division.shares.values():
		targets.append(entry.subject)
	var port = _world.partition_access(self,data.role,targets,at)
	if port==null:
		return {"result":{"status":"forbidden"}}
	var cut: Dictionary = port.cursor()
	var draft = port.begin(key,lot.subject,"partition",cut)
	if prefix=="": draft.derive(data.source)
	else: draft.cause(data.source[0])
	if lot.has("delivery"): draft.acknowledge(lot.delivery)
	draft.record = {"parent":data.source,"slot":data.slot,"unit":lot.unit,"stopped":data.division.get("stopped",0)}
	if data.remainder>0:
		var rest := lot.duplicate(true)
		rest.erase("delivery")
		rest.erase("transit")
		if data.division.has("transit"):
			rest.exit = data.division.transit.point
			rest.transit = data.division.transit.duplicate(true)
		rest.amount = data.remainder
		draft.record.issues = {prefix+"balance":rest}
	for label in data.division.get("pass",{}):
		var transfer: Dictionary = data.division["pass"][label]
		var assigned_lot := lot.duplicate(true)
		assigned_lot.erase("delivery")
		assigned_lot.erase("transit")
		assigned_lot.amount = transfer.amount
		assigned_lot.delegate = transfer.to
		assigned_lot.target = transfer.contact.get("subject",lot.subject)
		assigned_lot.exit = transfer.contact.point
		draft.record.get_or_add("issues",{})[prefix+label] = assigned_lot
	for token in data.division.shares:
		var item: Dictionary = data.division.shares[token]
		var kind = port.read(item.subject,["kind"]).get("facts",{}).get("kind")
		if kind!=_receivers[item.to].kind:
			return {"result":{"status":"unavailable_recipient"}}
		var part = port.begin(key,item.subject,"portion",cut,token)
		var payload := {"type":"impact","basis":item.basis,"allocation":key,"share":token,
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
	var result: Dictionary = _result(key)
	if result.status not in ["applied","already_applied"]:
		return {"status":result.status}
	if token.is_empty():
		return {"status":"applied","effect":result.effect,"balance":request.remainder,"slot":request.get("prefix","")+"balance"}
	var share: Dictionary = request.division.shares.get(token,{})
	if share.is_empty():
		return {"status":"unknown"}
	var response: Dictionary = _receivers[share.to].read.call(share.subject,key,token,role)
	return {"status":"pending"} if response.status=="unknown" else response

func capture() -> Dictionary:
	return {"version":2,"requests":_requests.duplicate(true)}

func restore(data: Dictionary) -> bool:
	if data.get("version") not in [1,2] or not data.get("requests") is Dictionary:
		return false
	for key in data.requests:
		var r: Dictionary = data.requests[key]
		if r.has("joint"):
			var row: Dictionary = _world.result(r.joint)
			if r.role!="H3" or row.get("at")!=r.at: return false
			var matched := false
			for item in row.get("result",{}).get("intent",[]):
				if item.key!=JSON.stringify([key,_lot(r.source,r.slot,r.role).get("subject",""),"partition",""]): continue
				if item.owner!="H3" or item.record.get("parent")!=r.source or item.record.get("slot")!=r.slot: return false
				if item.record.get("stopped")!=r.division.get("stopped",0): return false
				if item.record.get("issues",{}).get(r.prefix+"balance",{}).get("amount",0)!=r.remainder: return false
				matched = true
			if not matched: return false
		if key!=JSON.stringify([r.source,r.slot]) or _lot(r.source,r.slot,r.role).is_empty() or (not r.has("joint") and _channel.result(key).status=="absent"):
			return false
		if r.has("joint") and _world.result(r.joint).get("result",{}).get("ref")!=r.effect:
			return false
	_requests = data.requests.duplicate(true)
	return true

func close() -> void:
	_receivers.clear()
	_world = null

# W17. Derive the budget from immutable mail. A notice number alone
# never grants the caller the rest of a physical publication.
func _lot(source: Array,slot: String,role: String) -> Dictionary:
	if role!="H3" or not slot.begins_with("mail/"):
		return _world.entitlement(source,slot,role)
	if source.size()!=2 or not source[0] is int: return {}
	for m in _world.entry(source[0]).get("mail",[]):
		if m.effect!=source or m.from not in ["E3","H2"] or m.recipient!=role or slot!="mail/"+m.id: continue
		if m.data.get("type")!="impact": return {}
		var amount: float = m.data.basis.get("work",0)
		if amount<=0 or not is_finite(amount): return {}
		return {"delivery":m.id,"subject":m.subject,"amount":amount,"kind":"contact","unit":"J","until":m.at}
	return {}

func _result(key: String) -> Dictionary:
	var r: Dictionary = _requests.get(key,{})
	if r.has("joint"):
		return {"status":"applied","effect":r.effect.duplicate(),"at":r.at}
	return _channel.result(key)

func progress(source: Array,slot: String,label: String,role: String) -> Dictionary:
	var key := JSON.stringify([source,slot])
	var r: Dictionary = _requests.get(key,{})
	if r.get("role")!=role or not r.division.get("pass",{}).has(label): return {"status":"unknown"}
	var confirmed := _result(key)
	if not confirmed.has("effect"): return {"status":"pending"}
	var child := JSON.stringify([confirmed.effect,r.get("prefix","")+label])
	if not _requests.has(child): return {"status":"assigned"}
	var child_result := _result(child)
	if not child_result.has("effect"): return {"status":child_result.status}
	var branch: Dictionary = _requests[child]
	return {"status":"accepted","at":branch.at,"stopped":branch.division.get("stopped",0),
		"forwarded":not branch.division.get("pass",{}).is_empty(),"balance":branch.remainder}

# Resume only the open vehicle balances in this sealed ledger. The
# runtime query for available portions remains closed during recovery.
func continuing() -> Dictionary:
	var live := {}
	if _world==null or _world.running: return {"error":"not_recovering"}
	for work in _requests.values():
		if work.role!="H3" or not work.division.has("transit"): continue
		var slot: String = work.prefix+"balance"
		var key := JSON.stringify([work.effect,slot])
		if _requests.has(key): continue
		var lot := _lot(work.effect,slot,"H3")
		var t: Dictionary = work.division.transit
		if lot.get("transit")!=t or lot.get("exit")!=t.point or lot.until<t.due: return {"error":"missing_balance"}
		live[key] = {"root":t.root,"due":t.due,"hit":{"normal":t.direction,"point":t.point,"speed":t.speed},
			"kind":lot.kind,"visited":t.visited,"exterior":true,"slot":slot,"source":work.effect}
	return live

func vehicle_port() -> Dictionary:
	var result := for_owner("H3")
	result.erase("submit")
	result.compose = compose
	result.continuing = continuing
	result.complete = complete
	return result

var _preparing := {}

# Only E2 creates the portion contributions. Keep each independent
# causal sequence and identify every outgoing slot within the group.
func compose(group,entries: Array,cut: Dictionary) -> String:
	if _world==null or cut!=_world.cursor() or not _world.issued(group.port) or group.port.owner()!="H3":
		return "obsolete"
	var batch := {}
	for entry in entries:
		var offer := _allocate(entry.source,entry.slot,cut.at,entry.division,"H3")
		if offer.status!="ready": return offer.status
		if batch.has(offer.key): return "duplicate_portion"
		if offer.lot.has("delivery") and not _world.mail("H3").any(func(m): return m.id==offer.lot.delivery):
			return "already_delivered"
		var prefix := str(batch.size())+"/"
		var item := _draft(offer.key,offer.request,offer.lot,cut.at,prefix)
		if item.has("result"): return item.result.status
		var part = item.group
		for child in part.others: group.include(child)
		part.others.clear()
		group.include(part)
		batch[offer.key] = offer.request
		batch[offer.key].joint = group.key
		batch[offer.key].prefix = prefix
	_preparing[group] = batch
	return ""

func complete(group) -> void:
	if not _preparing.has(group): return
	var result: Dictionary = _world.result(group.key)
	if not result.is_empty():
		for key in _preparing[group]:
			var r: Dictionary = _preparing[group][key]
			r.effect = result.result.ref.duplicate()
			_requests[key] = r
	_preparing.erase(group)

func pending() -> Array:
	return _channel.pending_work().values()
