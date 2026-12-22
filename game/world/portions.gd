extends RefCounted
## W15. Only confirmed effects can issue quantities. One use consumes its
## entire input. A residual is a new output, never a second use of the input.
var _world
var _channel
var _requests := {}
var _routes := {}
var _receivers := {}
var _cabin: Callable
var _renewal: Callable
var _extensions := {}

func install(world, agenda, routes: Dictionary, receivers: Dictionary,cabin: Callable) -> void:
	_cabin = cabin
	_world = world
	world.bind_partition(self)
	_channel = agenda.bind("E2.portions",self)
	_routes = routes
	_receivers = receivers

func for_owner(role: String) -> Dictionary:
	if not _routes.has(role):
		return {}
	var portal := {"correct":correct.bind(role),"progress":progress.bind(role),"submit":submit.bind(role),"receipt":receipt.bind(role),"available":available.bind(role),
		"assigned":assigned.bind(role)}
	if role=="H5": portal.bind_renewal = bind_renewal
	return portal

func bind_renewal(authorize: Callable) -> bool:
	if _world==null or _world.running or _renewal.is_valid() or not authorize.is_valid(): return false
	_renewal = authorize
	return true

func _origin_branch(source: Array,slot: String) -> Dictionary:
	var ref := source
	var label := slot
	while true:
		var lot: Dictionary = _world.entitlement(ref,label,"H3")
		if lot.is_empty(): return {}
		if lot.has("delegate_key"):
			var request: Dictionary = _requests.get(lot.delegate_key,{})
			if request.get("role")!="H5" or not request.division.get("pass",{}).has(label): return {}
			var issue := _result(lot.delegate_key)
			if issue.get("effect")!=ref: return {}
			return {"source":request.source.duplicate(),"slot":request.slot,"label":label,"generation":issue.generation}
		var parent: Dictionary = _requests.get(lot.get("continuation",lot.get("residual",{}).get("key","")),{})
		if parent.get("role")!="H3" or parent.source[0]>=ref[0]: return {}
		ref = parent.source
		label = parent.slot
	return {}

func extend(source: Array,slot: String,needed: int) -> Dictionary:
	var key := JSON.stringify([source,slot])
	if _world==null or not _world.running or not _renewal.is_valid() or _requests.has(key): return {}
	var raw: Dictionary = _world.entitlement(source,slot,"H3")
	if raw.get("until")!=_world.now or needed<=_world.now: return {}
	var origin := _origin_branch(source,slot)
	if origin.is_empty(): return {}
	var reply = _renewal.call(origin.duplicate(true),_world.now,needed)
	if not reply is int or reply<=_world.now: return {}
	_extensions[key] = {"source":source.duplicate(),"slot":slot,"until":reply,"origin":origin}
	return available(source,slot,"H3")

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

func _allocate(source: Array, slot: String, at: int, division: Dictionary, role: String, revision := -1) -> Dictionary:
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
		if revision>=0 and (previous.status!="pending" or previous.generation!=revision): return {"status":"obsolete"}
		if revision<0 and previous.status in ["pending","applied","already_applied"]:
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

# A pending allocation is replaceable at its exact generation. A committed
# branch remains consumed. Its correction must carry a fresh entitlement.
func correct(source: Array,slot: String,previous: Dictionary,at: int,division: Dictionary,role: String) -> Dictionary:
	var key := JSON.stringify([source,slot])
	var old: Dictionary = _requests.get(key,{})
	if old.get("role")!=role or old.has("joint"): return {"status":"unknown"}
	var prior := _result(key)
	if prior.get("generation")!=previous.get("generation") or prior.get("run")!=previous.get("run"): return {"status":"obsolete"}
	var pending: bool = prior.status=="pending"
	if not pending and (not prior.has("effect") or previous.get("effect")!=prior.effect): return {"status":"obsolete"}
	var next: Array = source if pending else previous.get("new_source",[])
	var name: String = slot if pending else previous.get("new_slot","")
	if not pending:
		if next.size()!=2 or not next.front() is int or next.front()<=prior.effect.front(): return {"status":"missing_correction"}
		var basis := _lot(next,name,role)
		var before := _lot(source,slot,role)
		if basis.is_empty() or basis.subject!=before.subject or basis.kind!=before.kind or basis.unit!=before.unit:
			return {"status":"unrelated_correction"}
		for revision in _requests:
			if _requests[revision].get("corrects")!=key: continue
			var status := _result(revision)
			if status.has("effect") or status.status=="pending": return {"status":"superseded"}
	var offer := _allocate(next,name,at,division,role,prior.generation if pending else -1)
	if offer.status!="ready": return offer
	if offer.lot.has("delivery") or division.has("transit"): return {"status":"requires_ack"}
	if not pending: offer.request.corrects = key
	elif old.has("corrects"): offer.request.corrects = old.corrects
	var ticket: Dictionary = _channel.plan(offer.key,offer.generation,at,offer.request)
	if ticket.status=="scheduled": _requests[offer.key] = offer.request
	return ticket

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
	return _draft(job.id,data,lot,at,"",job.generation)

func _issues(key: String,data: Dictionary,lot: Dictionary,prefix: String) -> Dictionary:
	var issues := {}
	if data.remainder>0:
		var rest := lot.duplicate(true)
		rest.erase("delivery")
		rest.erase("transit")
		rest.erase("replaces")
		rest.erase("residual")
		rest.erase("carry")
		rest.erase("delegate_key")
		if data.role=="H3": rest.continuation = key
		if data.division.get("carry",false): rest.carry = key
		if data.division.has("transit"):
			rest.exit = data.division.transit.point
			rest.transit = data.division.transit.duplicate(true)
		rest.delegate = data.role
		rest.amount = data.remainder
		issues[prefix+"balance"] = rest
	for label in data.division.get("pass",{}):
		var transfer: Dictionary = data.division["pass"][label]
		var assigned_lot := lot.duplicate(true)
		assigned_lot.erase("delivery")
		assigned_lot.erase("transit")
		assigned_lot.erase("residual")
		assigned_lot.erase("route")
		assigned_lot.erase("carry")
		assigned_lot.erase("continuation")
		assigned_lot.erase("delegate_key")
		if data.role=="H5": assigned_lot.delegate_key = key
		assigned_lot.erase("replaces")
		if data.has("corrects"):
			var previous: Dictionary = _requests[data.corrects]
			var old: Dictionary = previous.division.get("pass",{}).get(label,{})
			if old.get("to")==transfer.to and old.contact.get("subject")==transfer.contact.get("subject"):
				assigned_lot.replaces = JSON.stringify([_result(data.corrects).effect,previous.get("prefix","")+label])
		assigned_lot.amount = transfer.amount
		assigned_lot.delegate = transfer.to
		assigned_lot.target = transfer.contact.get("subject",lot.subject)
		assigned_lot.exit = transfer.contact.point
		assigned_lot.contact = transfer.contact.duplicate(true)
		issues[prefix+label] = assigned_lot
	return issues

static func _delivery(key: String,token: String,data: Dictionary,lot: Dictionary,item: Dictionary) -> Dictionary:
	var payload := {"type":"impact","basis":item.basis,"allocation":key,"share":token,
		"parent":data.source,"slot":data.slot,"unit":lot.unit,"kind":lot.kind,"until":lot.until}
	# The receiver gets only previously signed contact ranges. A fresh
	# contact cannot borrow credentials from the last contact.
	if data.role=="H3":
		payload.original = item.original
		payload.zone = item.zone
	if lot.has("coverage") and lot.coverage.get("subject")==item.subject and lot.coverage.at==data.at and lot.coverage.point==item.basis.point:
		payload.coverage = lot.coverage
	return payload

func _draft(key: String,data: Dictionary,lot: Dictionary,at: int,prefix: String,generation := 0) -> Dictionary:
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
	if data.has("corrects"):
		var prior := _result(data.corrects)
		var before: Dictionary = _requests.get(data.corrects,{})
		if not prior.has("effect") or before.role!=data.role: return {"result":{"status":"obsolete"}}
		for event in _world.entry(prior.effect[0]).effects:
			if _world.result(event).result.ref==prior.effect:
				draft.correction = event
				draft.cause(prior.effect[0])
				break
		if draft.correction=="": return {"result":{"status":"invalid_correction"}}
	if lot.has("delivery"): draft.acknowledge(lot.delivery)
	draft.record = {"parent":data.source,"slot":data.slot,"unit":lot.unit,"stopped":data.division.get("stopped",0)}
	if generation>0: draft.record.generation = generation
	var issues := _issues(key,data,lot,prefix)
	if not issues.is_empty(): draft.record.issues = issues
	for token in data.division.shares:
		var item: Dictionary = data.division.shares[token]
		var original := {"run":cut.run,"seq":item.get("original",cut.seq) if data.role=="H3" else cut.seq,"at":at}
		if not _world.valid_point(original) or original.seq>cut.seq: return {"result":{"status":"expired_basis"}}
		var kind = port.read(item.subject,["kind"],original).get("facts",{}).get("kind")
		if kind!=_receivers[item.to].kind:
			return {"result":{"status":"unavailable_recipient"}}
		var part = port.begin(key,item.subject,"portion",cut,token)
		var payload := _delivery(key,token,data,lot,item)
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
	return {"version":3,"requests":_requests.duplicate(true),"extensions":_extensions.duplicate(true)}

func _published(key: String,r: Dictionary,lot: Dictionary) -> bool:
	var parent := JSON.stringify([key,lot.subject,"partition",""])
	var row: Dictionary = _world.result(r.get("joint",parent))
	var reply := _result(key)
	if reply.get("status") not in ["applied","already_applied"] or reply.get("at")!=r.at: return false
	if row.get("at")!=r.at or row.result.ref!=reply.get("effect"): return false
	if r.has("joint") and (r.role!="H3" or lot.get("replaces","")!=r.get("corrects","")): return false
	var correction := ""
	if r.has("corrects"):
		var old: Dictionary = _requests.get(r.corrects,{})
		var prior := _result(r.corrects)
		if old.get("role")!=r.role or not prior.has("effect") or prior.effect[0]>=reply.effect[0]: return false
		if r.has("joint") and (not old.has("joint") or old.root!=r.root): return false
		for event in _world.entry(prior.effect[0]).effects:
			if _world.result(event).result.ref==prior.effect: correction = event
		if correction=="": return false

	var matched := false
	var due := {}
	for token in r.division.shares:
		var share: Dictionary = r.division.shares[token]
		if r.role=="H3" and (not share.has("original") or not share.has("zone")): return false
		var part := JSON.stringify([key,share.subject,"portion",token])
		due[part] = [{"recipient":share.to,"data":_delivery(key,token,r,lot,share)}]
	for item in row.result.intent:
		if item.key==parent:
			if matched or item.owner!=r.role or item.get("correction","")!=correction: return false
			if not r.has("joint") and (item.origin!=r.source or item.record.get("generation",1)!=reply.generation): return false
			if item.record.get("parent")!=r.source or item.record.get("slot")!=r.slot or item.record.get("unit")!=lot.unit: return false
			if item.record.get("stopped")!=r.division.get("stopped",0): return false
			if item.record.get("issues",{})!=_issues(key,r,lot,r.get("prefix","")): return false
			matched = true
		elif due.has(item.key):
			if item.owner!=r.role or item.letters!=due[item.key]: return false
			due.erase(item.key)
		else:
			for letter in item.letters:
				if letter.data.get("allocation")==key: return false
	return matched and due.is_empty()

func restore(data: Dictionary) -> bool:
	if data.get("version") not in [1,2,3] or not data.get("requests") is Dictionary: return false
	_requests = data.requests.duplicate(true)
	for key in data.get("extensions",{}):
		var item: Dictionary = data.extensions[key]
		if key!=JSON.stringify([item.source,item.slot]) or not item.until is int: return false
		if item.origin!=_origin_branch(item.source,item.slot) or item.origin.is_empty(): return false
		var raw: Dictionary = _world.entitlement(item.source,item.slot,"H3")
		if raw.is_empty() or raw.until>=item.until: return false
		_extensions[key] = item.duplicate(true)
	for key in _requests:
		var r: Dictionary = _requests[key]
		if key!=JSON.stringify([r.source,r.slot]): return false
		var lot := _lot(r.source,r.slot,r.role)
		if lot.is_empty(): return false
		var reply := _result(key)
		if reply.status=="absent": return false
		if (reply.has("effect") or reply.status in ["applied","already_applied"]) and not _published(key,r,lot): return false
	# A missing entire receipt cannot be detected by traversing the saved
	# requests. Start at each committed partition at this recovery point.
	for seq in range(1,_world.cursor().seq+1):
		for effect in _world.entry(seq).get("effects",{}).values():
			for item in effect.intent:
				if not item.record.has("parent") or not item.record.has("slot") or not item.record.has("stopped"): continue
				var key := JSON.stringify([item.record.parent,item.record.slot])
				if item.key!=JSON.stringify([key,item.subject,"partition",""]): continue
				if not _requests.has(key) or _result(key).get("effect")!=effect.ref: return false
	return true

func close() -> void:
	_cabin = Callable()
	_renewal = Callable()
	_receivers.clear()
	_world = null

# W17. Derive the budget from immutable mail. A notice number alone
# never grants the caller the rest of a physical publication.
func _lot(source: Array,slot: String,role: String) -> Dictionary:
	if role!="H3" or not slot.begins_with("mail/"):
		var raw: Dictionary = _world.entitlement(source,slot,role)
		var key := JSON.stringify([source,slot])
		if not raw.is_empty() and role=="H3" and _extensions.has(key): raw.until = _extensions[key].until
		return raw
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
	# Follow issued balances and signed shares, including later transfers.
	# No locations, recipients or other branches of the parent are exposed.
	var pending := [child]
	var seen := {}
	var report := {"status":"accepted","at":-1,"stopped":0.0,"balance":0.0,"forwarded":false,
		"awaiting":0,"in_transit":0,"transferred":0,"complete":false}
	while not pending.is_empty():
		var current: String = pending.pop_back()
		if seen.has(current): return {"status":"conflicting_branch"}
		seen[current] = true
		var reply := _result(current)
		if not reply.has("effect"):
			report.awaiting += 1
			report.status = reply.status
			continue
		var branch: Dictionary = _requests[current]
		report.at = maxi(report.at,branch.at)
		report.stopped += branch.division.get("stopped",0.0)
		var slots: Dictionary = branch.division.get("pass",{}).duplicate()
		if branch.remainder>0: slots.balance = {"amount":branch.remainder}
		for name in slots:
			var descendant := JSON.stringify([reply.effect,branch.get("prefix","")+name])
			if name!="balance": report.forwarded = true
			if _requests.has(descendant): pending.append(descendant)
			else:
				report.balance += slots[name].amount
				if name!="balance": report.transferred += 1
				elif branch.division.has("transit"): report.in_transit += 1
				else: report.awaiting += 1
		for token in branch.division.shares:
			var answer := receipt(branch.source,branch.slot,token,branch.role)
			var amount: float = branch.division.shares[token].basis.work
			if not answer.has("confirmed"):
				report.awaiting += 1
				report.balance += amount
				continue
			var left: float = answer.get("remaining",0.0)
			report.stopped += amount-left
			if left<=0: continue
			var residual := JSON.stringify([answer.confirmed,answer.slot])
			if _requests.has(residual): pending.append(residual)
			else:
				report.balance += left
				report.awaiting += 1
	report.complete = report.awaiting+report.in_transit+report.transferred==0
	return report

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
		if not t.has("start") or not t.has("origin"): return {"error":"missing_transit_origin"}
		live[key] = {"start":t.start,"origin":t.origin,"root":t.root,"due":t.due,"hit":{"normal":t.direction,"point":t.point,"speed":t.speed},
			"kind":lot.kind,"visited":t.visited,"exterior":true,"slot":slot,"source":work.effect}
	return live

func vehicle_port() -> Dictionary:
	var result := for_owner("H3")
	result.erase("submit")
	result.erase("correct")
	result.extend = extend
	result.compose = compose
	result.contact = contact
	result.continuing = continuing
	result.complete = complete
	return result

var _preparing := {}

# Only E2 creates the portion contributions. Keep each independent
# causal sequence and identify every outgoing slot within the group.
func transit(root: String,track: Dictionary) -> bool:
	var lot := _lot(track.source,track.slot,"H3")
	var t: Dictionary = lot.get("transit",{})
	return t.get("root")==root and t.origin==track.origin and t.start==track.start and t.direction==track.hit.normal and t.speed==track.hit.speed and t.due==track.due and t.visited==track.visited and not _requests.has(JSON.stringify([track.source,track.slot]))

# Recover the issued ray, never an arbitrary caller-selected location.
func contact(root: String,source: Array,slot: String) -> Dictionary:
	var lot := _lot(source,slot,"H3")
	var cut: Dictionary = _world.cursor()
	if lot.is_empty() or lot.until<cut.at or _requests.has(JSON.stringify([source,slot])): return {"error":"unassigned_contact"}
	var hit := {}
	var visited := []
	var subject: String = lot.get("target",lot.subject)
	if lot.has("delivery"):
		for m in _world.mail("H3"):
			if m.id!=lot.delivery or m.at!=cut.at: continue
			cut.seq = m.seq
			hit = m.data.basis
	elif lot.has("transit"):
		var t: Dictionary = lot.transit
		if cut.at<t.start or cut.at>t.due: return {"error":"transit_interval"}
		subject = t.root
		visited = t.visited
		hit = {"point":t.origin+t.direction*(t.speed*float(cut.at-t.start)/1000000.0),"normal":t.direction,"speed":t.speed}
	elif lot.has("carry"):
		var original: Dictionary = _requests.get(lot.carry,{})
		if original.get("root")!=root or original.effect!=source or original.prefix+"balance"!=slot: return {"error":"invalid_carry"}
		subject = root
		cut.seq = original.scene
		hit = original.incident
		visited = original.visited
	elif lot.has("residual"):
		var ref: Dictionary = lot.residual
		var parent: Dictionary = _requests.get(ref.key,{})
		if parent.get("role")!="H3" or parent.get("root")!=root: return {"error":"unknown_residual"}
		var share: Dictionary = parent.division.shares.get(ref.share,{})
		var confirmed := receipt(parent.source,parent.slot,ref.share,"H3")
		if confirmed.get("confirmed")!=source or confirmed.get("slot")!=slot or share.get("subject")!=lot.subject:
			return {"error":"unconfirmed_residual"}
		subject = root
		visited = parent.visited
		cut.seq = share.original
		hit = {"point":lot.exit,"normal":share.basis.normal,"speed":parent.speed}
	else:
		for request in _requests.values():
			if request.role!="H5" or request.at!=cut.at: continue
			var label := slot.trim_prefix(request.get("prefix",""))
			var pass_to: Dictionary = request.division.get("pass",{}).get(label,{})
			if pass_to.get("to")!="H3" or _result(JSON.stringify([request.source,request.slot])).get("effect")!=source: continue
			hit = pass_to.contact
			cut.seq = source[0]
			break
	if hit.is_empty() or not _world.valid_point(cut): return {"error":"missing_origin"}
	var row: Dictionary = _world.row_at(root,cut)
	if row.get("kind")!="vehicle" or row.get("origin")!="H3": return {"error":"unbound_host"}
	if subject!=root and _world.row_at(subject,cut).get("placement",{}).get("host")!=root: return {"error":"unbound_contact"}
	var scene: Dictionary = _cabin.call(root,row.hull.model,cut,-1,[])
	if scene.has("error"): return scene
	var ray := preload("../spatial/vehicle_contact.gd").trace(scene,hit,visited)
	if ray.get("error")=="outside_target" and lot.has("transit"): ray = {"exit":hit.point,"layers":[]}
	if ray.has("error"): return ray
	if lot.has("carry"):
		ray.layers = ray.layers.filter(func(face):return face.token not in visited)
		ray.touching = visited.duplicate()
	return {"cut":cut,"path":ray,"hit":hit.duplicate(true),"visited":ray.get("touching",[]),"epsilon":scene.epsilon}

func compose(group,entries: Array,cut: Dictionary) -> String:
	if _world==null or cut!=_world.cursor() or not _world.issued(group.port) or group.port.owner()!="H3":
		return "obsolete"
	var batch := {}
	for entry in entries:
		var context := contact(group.subject,entry.source,entry.slot)
		if context.has("error"): return context.error
		for item in entry.division.shares.values():
			if item.original!=context.cut.seq or not context.path.layers.any(func(z):return z.id==item.subject and z.zone==item.zone and z.point==item.basis.point and z.exit==item.basis.exit): return "unproven_contact"
		var offer := _allocate(entry.source,entry.slot,cut.at,entry.division,"H3")
		if offer.status!="ready": return offer.status
		if batch.has(offer.key): return "duplicate_portion"
		if offer.lot.has("delivery") and not _world.mail("H3").any(func(m): return m.id==offer.lot.delivery):
			return "already_delivered"
		if offer.lot.has("replaces"):
			var before: Dictionary = _requests.get(offer.lot.replaces,{})
			if before.get("root")!=group.subject or before.get("role")!="H3" or not before.has("joint"): return "unrelated_correction"
			offer.request.corrects = offer.lot.replaces
		if entry.division.get("carry",false):
			offer.request.incident = context.hit.duplicate(true)
			offer.request.scene = context.cut.seq
		offer.request.root = group.subject
		offer.request.speed = context.hit.get("speed",0.0)
		offer.request.visited = entry.visited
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
