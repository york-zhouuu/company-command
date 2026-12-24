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
var _conditions: Callable
var _extensions := {}
var _delegation: Callable
var _wake: Callable
var _field_specs := {}

func install(world, agenda, routes: Dictionary, receivers: Dictionary,cabin: Callable,fields: Dictionary) -> void:
	_field_specs = fields
	_cabin = cabin
	_world = world
	_wake = agenda.request_round
	world.bind_partition(self)
	_channel = agenda.bind("E2.portions",self)
	_routes = routes
	_receivers = receivers

func for_owner(role: String) -> Dictionary:
	if not _routes.has(role):
		return {}
	var portal := {"progress":progress.bind(role),"receipt":receipt.bind(role),
		"available":available.bind(role),"assigned":assigned.bind(role)}
	if role=="H5":
		portal.bind_renewal = bind_renewal
	else:
		portal.submit = submit.bind(role)
		portal.correct = correct.bind(role)
	return portal

func bind_renewal(authorize: Callable,conditions: Callable,delegation: Callable) -> bool:
	if _world==null or _world.running or _renewal.is_valid() or not authorize.is_valid() or not conditions.is_valid(): return false
	_delegation = delegation
	_conditions = conditions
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
			if request.get("role")!="H5": return {}
			var local: String = request.get("labels",{}).get(label,label if not request.has("joint") else "")
			if not request.division.get("pass",{}).has(local): return {}
			var issue := _result(lot.delegate_key)
			if issue.get("effect")!=ref: return {}
			return {"source":request.source.duplicate(),"slot":request.slot,"label":local,"generation":issue.generation,
				"hard":request.division["pass"][local].contact.hard,"lifetime":request.division["pass"][local].contact.lifetime,"profile":request.division["pass"][local].contact.profile,
				"quantum":lot.quantum}
		var parent: Dictionary = _requests.get(lot.get("continuation",lot.get("residual",{}).get("key","")),{})
		if parent.get("role")!="H3" or parent.source[0]>=ref[0]: return {}
		ref = parent.source
		label = parent.slot
	return {}

func extend(source: Array,slot: String,needed: int) -> Dictionary:
	if _world!=null and _withdrawn(_lot(source,slot,"H3")): return {}
	var key := JSON.stringify([source,slot])
	if _world==null or not _world.running or not _renewal.is_valid() or _requests.has(key): return {}
	var raw: Dictionary = _world.entitlement(source,slot,"H3")
	if raw.get("until")!=_world.now or needed<=_world.now: return {}
	var origin := _origin_branch(source,slot)
	if origin.is_empty(): return {}
	var state := available(source,slot,"H3")
	if state.has("error") or state.get("halt",true): return state
	var reply = _renewal.call(origin.duplicate(true),_world.now,mini(needed,state.edge))
	if not reply is int or reply<=_world.now or reply>origin.hard or reply>needed: return {}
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
	if _withdrawn(lot): return {}
	var grant := {"amount":lot.amount,"unit":lot.unit,"kind":lot.kind,"until":lot.until,"replaces":lot.get("replaces",""),
		"claimed":_requests.has(JSON.stringify([source,slot])),"origin":lot.get("exit",null)}
	if role=="H3" and not lot.has("delivery"):
		var origin := _origin_branch(source,slot)
		if _approach(lot): grant.entry = true
		if not origin.is_empty():
			grant.hard = origin.hard
			grant.profile = origin.profile
			grant.quantum = origin.quantum
			if not grant.claimed:
				if not _conditions.is_valid(): return {"error":"missing_vehicle_support"}
				var basis: Dictionary = _conditions.call(origin,_world.cursor(),lot.has("fragment"))
				if basis.has("error"): return basis
				grant.halt = basis.halt
				grant.edge = mini(origin.hard,basis.edge)
	if role=="H5":
		if lot.has("fragment"): grant.fragment = lot.fragment
		grant.continuous = lot.get("continuous",[]).duplicate()
		grant.order = JSON.stringify(lot.incident).sha256_text()
	if role=="H5" and grant.replaces!="":
		var original: Dictionary = _requests.get(grant.replaces,{})
		if not original.has("effect"): return {}
		grant.amendment = {"source":original.source.duplicate(),"slot":original.slot,
			"effect":original.effect.duplicate(),"generation":original.generation}
	return grant

# The issuer sets the unit, never the allocation. Reject a fractional
# unit and debit the integer counts, even for non-binary steps such as 0.1.
const Measure = preload("measure.gd")

static func _balanced(division: Dictionary, lot: Dictionary) -> bool:
	var quantum: float = lot.get("quantum",0)
	var stock := Measure.units(lot.amount,quantum)
	if stock<=0: return false
	var payments := [division.get("stopped",0),division.get("resume",{}).get("amount",0)]
	for share in division.get("shares",{}).values(): payments.append(share.basis.work)
	for item in division.get("pass",{}).values(): payments.append(item.amount)
	for item in division.get("children",{}).values():
		if not division.get("structures",{}).has(item.face): payments.append(item.amount)
	for item in division.get("structures",{}).values(): payments.append(item.amount)
	for value in payments:
		var count := Measure.units(value,quantum)
		if count<0 or count>stock or (value>0 and count==0): return false
		stock -= count
	return stock==0

func _allocate(source: Array, slot: String, at: int, division: Dictionary, role: String, revision := -1) -> Dictionary:
	if _world==null or not _world.running or not _world.persistable(division) or not _world.persistable(source):
		return {"status":"unavailable"}
	if role=="H3" and _withdrawn(_lot(source,slot,role)): return {"status":"terminated"}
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
	var children: Dictionary = division.get("children",{})
	for name in children:
		var child: Dictionary = children[name]
		if role!="H5" or child.amount<=0  or child.at<at or child.at>=lot.until: return {"status":"invalid_child"}

	var shares: Dictionary = division.get("shares",{})
	var transfers: Dictionary = division.get("pass",{})
	if division.has("transit") and (role!="H3" or not division.transit is Dictionary or not division.transit.get("due") is int or division.transit.due<=at or division.transit.due>lot.until):
		return {"status":"invalid_interval"}
	if not division.has("transit") and not division.has("resume") and shares.is_empty() and transfers.is_empty() and children.is_empty() and division.get("structures",{}).is_empty() and division.get("stopped",0)<=0:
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
		if not (hit.get("work") is float or hit.get("work") is int) or not is_finite(hit.work) or hit.work<=0 or (hit.work>remaining and role!="H5"):
			return {"status":"invalid_measure"}
		if role!="H5": remaining -= hit.work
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
		if measure<=0 or (role!="H5" and measure>remaining) or not is_finite(measure):
			return {"status":"invalid_measure"}
		if role!="H5": remaining -= measure
	var stopped: float = division.get("stopped",0)
	if not is_finite(stopped) or stopped<0 or (role!="H5" and stopped>remaining):
		return {"status":"invalid_partition"}
	if role=="H5" and not _balanced(division,lot): return {"status":"unbalanced_flight"}
	if lot.has("carrier"): request.carrier = lot.carrier
	request.remainder = float(division.get("resume",{}).get("amount",0)) if role=="H5" else remaining-stopped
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

# Siblings never inherit each other's contacts. Earlier exclusions survive
# only while G3 confirms the same installed region is still touching.
static func _continuous(lot: Dictionary, span: Dictionary, face: String) -> Array:
	var region: Dictionary = span.regions[face]
	var keep := []
	for key in lot.get("continuous",[]):
		if key in region.continuous: keep.append(key)
	if face not in keep: keep.append(face)
	return keep

# A split cannot duplicate a controller. Independently issued children
# have their own budgets. Dissipated quantities have no successor.
static func _divides(data: Dictionary) -> bool:
	var count: int = data.division.shares.size()+data.division.get("pass",{}).size()
	count += data.get("departures",{}).size()
	if data.remainder>0: count += 1
	return count>1

# Split only at a real fork. Branch labels exclude the temporary group
# prefix. A single continuation keeps the same anonymous contact.
static func _mark_fragment(result: Dictionary,lot: Dictionary,data: Dictionary,path: String,label: String) -> void:
	if _divides(data):
		result.fragment = JSON.stringify([lot.get("fragment",""),lot.incident,path,label]).sha256_text()
	elif lot.has("fragment"):
		result.fragment = lot.fragment

static func _balance(key: String,data: Dictionary,lot: Dictionary) -> Dictionary:
	var rest := lot.duplicate(true)
	rest.erase("delivery")
	rest.erase("transit")
	rest.erase("replaces")
	rest.erase("prior")
	rest.erase("supplements")
	rest.erase("residual")
	rest.erase("carry")
	rest.erase("delegate_key")
	rest.erase("approach")
	if data.get("approach",false): rest.approach = true
	if data.role=="H5":
		rest.exit = data.division.resume.point
		rest.continuous = lot.get("continuous",[]).filter(func(face):return data.division.resume.inside.has(face) and face not in data.span.get("departing",[]))
		for proof in rest.get("layers",{}).keys():
			if rest.layers[proof].face not in rest.continuous: rest.layers.erase(proof)
	if data.role=="H3": rest.continuation = key
	if data.role=="H3" and data.has("visited"):
		for proof in rest.get("layers",{}).keys():
			if rest.layers[proof].face not in data.retained: rest.layers.erase(proof)
	if data.division.get("carry",false): rest.carry = key
	if data.division.has("transit"):
		rest.exit = data.division.transit.point
		rest.transit = data.division.transit.duplicate(true)
	rest.delegate = data.role
	rest.amount = data.remainder
	return rest

func _issues(key: String,data: Dictionary,lot: Dictionary,prefix: String) -> Dictionary:
	var issues := {}
	for name in data.get("departures",{}):
		issues[prefix+name] = data.departures[name].duplicate(true)
	for name in data.division.get("children",{}):
		var child: Dictionary = data.division.children[name]
		issues[prefix+name] = {"delegate":data.role,"incident":lot.incident+[name],"quantum":lot.quantum,"amount":child.amount,"kind":lot.kind,"unit":lot.unit,
			"until":lot.until,"continuous":_continuous(lot,data.span,child.face),"exit":child.point,"profile":child.profile,"parent_key":key,"credits":child.credits,"motion":child.duplicate(true)}
		var forward: Dictionary = issues[prefix+name]
		if child.at>data.at: forward.continuous = []
		for stamp in lot.get("layers",{}):
			if child.at==data.at and lot.layers[stamp].face in data.span.regions[child.face].continuous:
				forward.get_or_add("layers",{})[stamp] = lot.layers[stamp]
	if data.remainder>0:
		issues[prefix+"balance"] = _balance(key,data,lot)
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
		assigned_lot.erase("approach")
		if data.role=="H5": assigned_lot.delegate_key = key
		assigned_lot.erase("replaces")
		assigned_lot.erase("prior")
		assigned_lot.erase("supplements")
		if data.has("corrects"):
			var previous: Dictionary = _requests[data.corrects]
			var old: Dictionary = previous.division.get("pass",{}).get(label,{})
			if old.get("to")==transfer.to and old.contact.get("subject")==transfer.contact.get("subject"):
				var branch := JSON.stringify([_result(data.corrects).effect,previous.get("prefix","")+label])
				var original: Dictionary = _requests.get(branch,{})
				if original.has("effect") and original.effect[0]<data.source[0]:
					assigned_lot.replaces = branch
		if transfer.to=="H3":
			assigned_lot.until = transfer.contact.window
			assigned_lot.continuous = transfer.contact.continuous.duplicate()
		if transfer.to=="H5":
			assigned_lot.quantum = transfer.contact.quantum
			assigned_lot.profile = transfer.contact.profile
			assigned_lot.continuous = transfer.contact.continuous.duplicate()
			assigned_lot.until = transfer.contact.lifetime
		assigned_lot.layers = {}
		for stamp in lot.get("layers",{}):
			if lot.layers[stamp].face in assigned_lot.continuous and (data.role=="H5" or lot.layers[stamp].face in data.retained):
				assigned_lot.layers[stamp] = lot.layers[stamp]
		assigned_lot.incident = lot.incident+[label]
		assigned_lot.amount = transfer.amount
		assigned_lot.delegate = transfer.to
		assigned_lot.target = transfer.contact.get("subject",lot.subject)
		assigned_lot.exit = transfer.contact.point
		assigned_lot.contact = transfer.contact.duplicate(true)
		issues[prefix+label] = assigned_lot
	for name in issues:
		var label: String = name.trim_prefix(prefix)
		if not data.division.get("children",{}).has(label):
			_mark_fragment(issues[name],lot,data,"branch",label)
			if issues[name].has("fragment"): issues[name].erase("carrier")
			elif lot.has("carrier"): issues[name].carrier = lot.carrier
	return issues

static func _share(key: String,token: String,data: Dictionary,lot: Dictionary,item: Dictionary) -> Dictionary:
	var payload := {"type":"impact","basis":item.basis,"allocation":key,"share":token,
		"parent":data.source,"slot":data.slot,"unit":lot.unit,"kind":lot.kind,"until":lot.until}
	if data.role=="H3":
		payload.original = item.original
		payload.zone = item.zone
	return payload

static func _delivery(key: String,token: String,data: Dictionary,lot: Dictionary,item: Dictionary) -> Dictionary:
	var payload := _share(key,token,data,lot,item)
	payload.incident = lot.incident+[item.subject,item.get("zone",""),token]
	_mark_fragment(payload,lot,data,"delivery",token)
	# The receiver gets only previously signed contact ranges. A fresh
	# contact cannot borrow credentials from the last contact.
	if data.role=="H5":
		payload.zone = item.zone
		var region: Dictionary = data.span.regions[item.basis.face]
		if region.has("original"): payload.original = region.original
		payload.quantum = lot.quantum
		payload.profile = lot.profile
		payload.continuous = _continuous(lot,data.span,item.basis.face)
	if data.role=="H3":
		payload.continuous = data.visited.duplicate()
	var retained: Array = data.span.regions[item.basis.face].continuous if data.role=="H5" else data.retained
	payload.coverage = {}
	for key_id in lot.get("layers",{}):
		var proof: Dictionary = lot.layers[key_id]
		if proof.face in retained: payload.coverage[key_id] = proof.duplicate(true)
	return payload

func _draft(key: String,data: Dictionary,lot: Dictionary,at: int,prefix: String,generation := 0) -> Dictionary:
	var owner: String = lot.subject if lot.has("delivery") else data.get("root",lot.subject)
	var targets := [owner]
	for entry in data.division.shares.values():
		targets.append(entry.subject)
	for item in data.division.get("structures",{}).values(): targets.append(item.target)
	var port = _world.partition_access(self,data.role,targets,at)
	if port==null:
		return {"result":{"status":"forbidden"}}
	var cut: Dictionary = port.cursor()
	var draft = port.begin(key,owner,"partition",cut)
	for face in data.division.get("structures",{}):
		var action: Dictionary = data.division.structures[face]
		draft.act_on(action.target,{"projectile":action.segment,"quantum":lot.quantum,"work":action.amount,"local":action.local})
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
	if data.has("carrier"): draft.record.carrier = data.carrier
	if data.has("endpoint"): draft.record.endpoint = data.endpoint
	if data.has("skin"): draft.record.skin = data.skin
	if data.has("approach"): draft.record.approach = data.approach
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
	if response.status=="unknown": return {"status":"pending"}
	if role=="H5": response.erase("processed")
	return response

# E2 only. Check the actual successors/receipts of this one assignment.
# A receipt for one face never settles the other faces. Once a sole branch
# enters the cabin only the first surface can still provide an exterior stop.
func field_stop(key: String, carrier: Dictionary, cut: Dictionary) -> Dictionary:
	var row: Dictionary = _requests.get(key,{})
	if row.get("role")!="H5" or row.get("carrier")!=carrier or row.at>cut.at or not row.has("effect"):
		return {"error":"unconfirmed_field_branch"}
	if row.remainder>0: return {}
	var fork := _divides(row)
	if not fork and not row.get("departures",{}).is_empty(): return {}
	var evidence := {"at":row.at,"point":row.endpoint,"effect":row.effect}
	for token in row.division.shares:
		var answer := receipt(row.source,row.slot,token,"H5")
		if not answer.has("confirmed"): return {"error":"missing_field_receipt"}
		if not fork and answer.get("remaining",0)>0: return {}
		if not fork and row.span.regions.size()==1:
			var contact: Dictionary = row.division.shares[token].basis
			if answer.get("at")!=row.at or answer.get("point")!=contact.point: return {"error":"wrong_field_contact"}
			evidence = {"point":answer.point,"effect":answer.confirmed,"at":answer.at}
	for token in row.division.get("pass",{}):
		var report := progress(row.source,row.slot,token,"H5")
		if report.status!="accepted" or report.awaiting!=0: return {"error":"missing_vehicle_receipt"}
		if not fork:
			if not report.has("external_stop"): return {}
			evidence = report.external_stop
	if evidence.at!=cut.at: return {"error":"expired_field_contact"}
	return evidence

func capture() -> Dictionary:
	return {"version":4,"requests":_requests.duplicate(true),"extensions":_extensions.duplicate(true)}

func _published(key: String,r: Dictionary,lot: Dictionary,prior_contact: bool) -> bool:
	var owner: String = lot.subject if prior_contact or lot.has("delivery") else r.get("root",lot.subject)
	var parent := JSON.stringify([key,owner,"partition",""])
	var row: Dictionary = _world.result(r.get("joint",parent))
	var reply := _result(key)
	if reply.get("status") not in ["applied","already_applied"] or reply.get("at")!=r.at: return false
	if row.get("at")!=r.at or row.result.ref!=reply.get("effect"): return false
	if r.has("joint"):
		if r.role=="H5":
			if r.remainder!=r.division.get("resume",{}).get("amount",0) or not _balanced(r.division,lot): return false
			for peer in r.division.get("meetings",{}):
				var other: Dictionary = _requests.get(peer,{})
				if other.get("joint")!=r.joint or other.get("effect")!=r.effect or other.division.get("meetings",{}).get(key,{}).get("at")!=r.division.meetings[peer].at: return false
			if lot.get("replaces","")!=r.get("corrects",""): return false
			if lot.has("supplements") and preload("releases.gd").earlier(_world,lot,r.source[0])!=lot.get("prior",{}): return false
			if r.get("joint_kind")!="flight" or r.get("generation",0)<1 or r.source[0]>=r.effect[0]: return false
			var expected := {}
			for label in r.division.get("pass",{}): expected[r.prefix+label] = label
			for label in r.division.get("children",{}): expected[r.prefix+label] = label
			for label in r.get("departures",{}): expected[r.prefix+label] = label
			if r.remainder>0: expected[r.prefix+"balance"] = "balance"
			if expected!=r.labels: return false
			if r.division.has("structures"):
				var restored := _material_receipt(key,r,lot,row)
				if restored.get("exits")!=r.get("departures") or restored.has("error"): return false
				var actual := {}
				for label in r.division.get("children",{}):
					var child: Dictionary = r.division.children[label]
					if r.division.structures.has(child.face): actual[label] = child
				if actual!=restored.forks: return false
			elif r.has("departures"): return false
			for handoff in r.division.get("pass",{}).values():
				var contact: Dictionary = handoff.contact
				var measure: Dictionary = r.span.get("regions",{}).get(contact.face,{})
				if measure.get("owner")!="H3" or measure.point!=contact.point or contact.normal!=measure.direction or contact.surface_normal!=measure.normal: return false
				var handled := []
				for face in lot.get("continuous",[]):
					if face in measure.continuous: handled.append(face)
				if contact.continuous!=handled or contact.lifetime>lot.until or contact.hard>contact.lifetime or contact.window>contact.hard: return false
		elif r.role!="H3" or lot.get("replaces","")!=r.get("corrects",""): return false
		elif row.result.intent.front().owner!="H3" or row.result.intent.front().subject!=r.root: return false
		elif r.division.get("pass",{}).has("outside"):
			var exit: Dictionary = r.division["pass"].outside.contact
			var origin := _origin_branch(r.source,r.slot)
			if origin.is_empty() or exit.parent!=origin or exit.lifetime!=origin.lifetime or exit.hard!=origin.hard: return false
	var correction := ""
	if r.has("corrects"):
		var old: Dictionary = _requests.get(r.corrects,{})
		var prior := _result(r.corrects)
		if old.get("role")!=r.role or not prior.has("effect") or prior.effect[0]>=reply.effect[0]: return false
		if r.role=="H3" and r.has("joint") and (not old.has("joint") or old.root!=r.root): return false
		for event in _world.entry(prior.effect[0]).effects:
			if _world.result(event).result.ref==prior.effect: correction = event
		if correction=="": return false

	var matched := false
	var due := {}
	for token in r.division.shares:
		var share: Dictionary = r.division.shares[token]
		if r.role=="H3" and (not share.has("original") or not share.has("zone")): return false
		var part := JSON.stringify([key,share.subject,"portion",token])
		var payload: Dictionary
		if prior_contact:
			payload = _share(key,token,r,lot,share)
			var proof: Dictionary = lot.get("coverage",{})
			if proof.get("subject")==share.subject and proof.at==r.at and proof.point==share.basis.point:
				payload.coverage = proof
		else:
			payload = _delivery(key,token,r,lot,share)
		due[part] = [{"recipient":share.to,"data":payload}]
	for item in row.result.intent:
		if item.key==parent:
			if lot.get("carrier")!=r.get("carrier"): return false
			for name in ["carrier","endpoint","skin","approach"]:
				if item.record.get(name)!=r.get(name): return false
			if matched or item.owner!=r.role or item.get("correction","")!=correction: return false
			if lot.has("delivery") and (lot.delivery not in item.ack or _world.entry(reply.effect[0]).ack.count(lot.delivery)!=1): return false
			if r.get("joint_kind")=="flight":
				if r.get("revision") not in [1,2] or item.record.get("revision")!=r.revision: return false
				if item.record.get("generation")!=r.generation or item.record.get("span")!=r.span or item.record.get("labels")!=r.labels: return false
				if item.record.get("meetings",{})!=r.division.get("meetings",{}): return false
				if item.record.get("shares")!=r.division.shares.keys() or not item.sources.has(r.source[0]): return false
			if r.has("joint") and r.role=="H3" and not item.sources.has(r.source[0]): return false
			if not r.has("joint") and (item.origin!=r.source or item.record.get("generation",1)!=reply.generation): return false
			if item.record.get("parent")!=r.source or item.record.get("slot")!=r.slot or item.record.get("unit")!=lot.unit: return false
			if item.record.get("stopped")!=r.division.get("stopped",0): return false
			var issued := {}
			if prior_contact:
				if r.remainder>0: issued[r.prefix+"balance"] = _balance(key,r,lot)
			else:
				issued = _issues(key,r,lot,r.get("prefix",""))
			if item.record.get("issues",{})!=issued: return false
			matched = true
		elif due.has(item.key):
			if item.owner!=r.role or item.letters!=due[item.key]: return false
			due.erase(item.key)
		else:
			for letter in item.letters:
				if letter.data.get("allocation")==key: return false
	return matched and due.is_empty()

# First-generation H3 joint receipts used the original issuer as the
# contribution subject. Decode the spent budget, never issue it again.
func _original_contact(r: Dictionary) -> Dictionary:
	if not r.has_all(["joint","effect","prefix","visited","root"]): return {}
	var lot: Dictionary
	if r.slot.begins_with("mail/"):
		lot = _lot(r.source,r.slot,"H3")
		lot.erase("incident")
	else:
		lot = _world.prior_contact(r.source,r.slot)
		if not lot.has("residual") and not lot.has("continuation"): return {}
	if lot.has("layers") or lot.has("incident") or lot.has("fragment"): return {}
	return lot

# Pre-H5 pages have no resume anchor. Empty allocations alone cannot
# disprove a launch, a handoff, or an unclaimed return.
static func _prior_effect(effect: Dictionary) -> bool:
	if effect.get("releases",{})!={}: return false
	if effect.get("physical",{}).has("stopped"): return true
	for part in effect.intent:
		if part.owner=="H5": return false
		var issues: Dictionary = part.record.get("issues",{})
		if part.owner=="E5" and (part.record.has("emission") or part.record.has("projectile_output") or issues.has("emission")):
			return false
		for issue in issues.values():
			if issue.get("delegate")=="H5" or issue.has("delegate_key"): return false
	return true

# Intent alone cannot prove the staged letter survived publication.
func _portion_mail(event: Dictionary,seq: int) -> bool:
	var expected := {}
	for group in event.effects:
		var effect: Dictionary = event.effects[group]
		if effect.get("physical",{}).has("stopped"): continue
		var ordinal := 0
		for i in effect.intent.size():
			var part: Dictionary = effect.intent[i]
			for letter in part.letters:
				if part.owner in ["H3","H5"] and letter.data.has("allocation"):
					var key: String = letter.data.allocation
					if not _requests.has(key) or _result(key).get("effect")!=effect.ref: return false
					var mail := preload("publication.gd").envelope(group,part.owner,part.subject,i,ordinal,letter,seq,event.at)
					mail.effect = effect.ref
					mail.root = effect.root
					mail.branch = [i,ordinal]
					expected[mail.id] = mail
				ordinal += 1
	for letter in event.mail:
		if letter.from not in ["H3","H5"] or not letter.data.has("allocation"): continue
		if expected.get(letter.id)!=letter: return false
		expected.erase(letter.id)
	return expected.is_empty()

var legacy := false
func restore(data: Dictionary) -> bool:
	if data.get("version") not in [1,2,3,4] or not data.get("requests") is Dictionary: return false
	legacy = legacy or data.version!=4
	return _recover_allocations(data,legacy)

func _recover_allocations(data: Dictionary, prior: bool) -> bool:
	if prior and data.get("extensions",{})!={}: return false
	_requests = data.requests.duplicate(true)
	for key in data.get("extensions",{}):
		var item: Dictionary = data.extensions[key]
		if key!=JSON.stringify([item.source,item.slot]) or not item.until is int: return false
		if item.origin!=_origin_branch(item.source,item.slot) or item.origin.is_empty(): return false
		var raw: Dictionary = _world.entitlement(item.source,item.slot,"H3")
		if raw.is_empty() or raw.until>=item.until or item.until>item.origin.hard: return false
		_extensions[key] = item.duplicate(true)
	for key in _requests:
		var r: Dictionary = _requests[key]
		if key!=JSON.stringify([r.source,r.slot]): return false
		if prior and (r.role!="H3" or r.division.get("pass",{})!={} or r.division.has("transit") or r.has("carrier")): return false
		var original: bool = r.role=="H3" and not r.has("retained")
		var lot := _original_contact(r) if original else _lot(r.source,r.slot,r.role)
		if lot.is_empty(): return false
		var reply := _result(key)
		if reply.status=="absent": return false
		if (reply.has("effect") or reply.status in ["applied","already_applied"]) and not _published(key,r,lot,original): return false
	# A missing entire receipt cannot be detected by traversing the saved
	# requests. Start at each committed partition at this recovery point.
	for seq in range(1,_world.cursor().seq+1):
		var event: Dictionary = _world.entry(seq)
		if event.is_empty() or not _portion_mail(event,seq): return false
		if prior:
			for letter in event.get("mail",[]):
				if letter.from=="H5" or letter.recipient=="H5": return false
		for effect in event.get("effects",{}).values():
			if not terminals_match(effect.intent,seq,event.at): return false
			if prior and not _prior_effect(effect): return false
			for item in effect.intent:
				if not item.record.has("parent") or not item.record.has("slot") or not item.record.has("stopped"): continue
				var key := JSON.stringify([item.record.parent,item.record.slot])
				if item.key!=JSON.stringify([key,item.subject,"partition",""]): return false
				if not _requests.has(key) or _result(key).get("effect")!=effect.ref: return false
	return true

func close() -> void:
	_cabin = Callable()
	_renewal = Callable()
	_conditions = Callable()
	_delegation = Callable()
	_wake = Callable()
	_receivers.clear()
	_world = null

# W17. Derive the budget from immutable mail. A notice number alone
# never grants the caller the rest of a physical publication.
func _lot(source: Array,slot: String,role: String) -> Dictionary:
	if role!="H3" or not slot.begins_with("mail/"):
		var raw: Dictionary = _world.entitlement(source,slot,role)
		var key := JSON.stringify([source,slot])
		if raw.has("residual") and not raw.has("fragment"):
			var allocation: Dictionary = _requests.get(raw.residual.key,{})
			if allocation.has("carrier"):
				raw.carrier = allocation.carrier
				if allocation.get("approach",false): raw.approach = true
		elif raw.has("rule_version") and not raw.has("carrier") and not raw.has("fragment"):
			var original: Dictionary = _world.confirmed_release(source,slot)
			if original.get("rule_version")==_field_specs.revision and _field_specs.profiles.has(original.get("profile")):
				raw.carrier = {"source":source.duplicate(),"slot":slot}
		if not raw.is_empty() and role=="H3" and _extensions.has(key): raw.until = _extensions[key].until
		if role=="H5" and raw.has("prior"):
			var previous: String = JSON.stringify([raw.prior.source,raw.prior.slot])
			var parent: Dictionary = _requests.get(previous,{})
			if parent.get("role")=="H5" and parent.has("effect") and parent.effect[0]<source[0]:
				raw.replaces = previous
		return raw
	if source.size()!=2 or not source[0] is int: return {}
	for m in _world.entry(source[0]).get("mail",[]):
		if m.effect!=source or m.from not in ["E3","H2"] or m.recipient!=role or slot!="mail/"+m.id: continue
		if m.data.get("type")!="impact": return {}
		var amount: float = m.data.basis.get("work",0)
		if amount<=0 or not is_finite(amount): return {}
		return {"delivery":m.id,"incident":[m.from,m.at,m.subject,m.data.basis,m.branch],"subject":m.subject,"amount":amount,"kind":"contact","unit":"J","until":m.at}
	return {}

func _result(key: String) -> Dictionary:
	var r: Dictionary = _requests.get(key,{})
	if r.has("joint"):
		return {"status":"applied","effect":r.effect.duplicate(),"at":r.at,"generation":r.get("generation",1),"run":_world.run}
	return _channel.result(key)

# Resolve amendments on the actual settled partition lineage. Do not
# mutate already delivered mail or assume the new share kept its label.
func amended_shares(recipient: String) -> Dictionary:
	var replaced := {}
	for key in _requests:
		var change: Dictionary = _requests[key]
		if not change.has("corrects") or not _result(key).has("effect"): continue
		var prior: Dictionary = _requests[change.corrects]
		for token in prior.division.shares:
			var share: Dictionary = prior.division.shares[token]
			if share.to!=recipient: continue
			var newer := []
			for next in change.division.shares:
				var item: Dictionary = change.division.shares[next]
				if item.to==recipient and item.subject==share.subject: newer.append(next)
			replaced.get_or_add(share.subject,[]).append({"allocation":change.corrects,"share":token,
				"replacement":key,"tokens":newer,"effect":_result(key).effect.duplicate(),"at":_result(key).at})
	return replaced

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
		if role=="H5" and branch.role=="H3":
			var granted := _lot(branch.source,branch.slot,"H3")
			if granted.has("fragment") or _divides(branch): report.fragmented = true
			if branch.has("skin") and branch.get("carrier")==r.get("carrier") and (_divides(branch) or branch.division.shares.is_empty()):
				report.external_stop = {"point":branch.skin,"at":branch.at,"effect":reply.effect}
		report.at = maxi(report.at,branch.at)
		report.stopped += branch.division.get("stopped",0.0)
		var slots: Dictionary = branch.division.get("pass",{}).duplicate()
		slots.merge(branch.division.get("children",{}))
		slots.merge(branch.get("departures",{}))
		if branch.remainder>0: slots.balance = {"amount":branch.remainder}
		for name in slots:
			var descendant := JSON.stringify([reply.effect,branch.get("prefix","")+name])
			if name!="balance": report.forwarded = true
			# A confirmed return to the issuer ends this delegation, even
			# when its outside movement enters a different vehicle.
			if role=="H5" and branch.role=="H3" and name=="outside": report.transferred += 1
			elif _requests.has(descendant): pending.append(descendant)
			else:
				if name=="balance" and branch.division.has("transit") and _withdrawn(branch.division):
					report.terminated = report.get("terminated",0.0)+slots[name].amount
					continue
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
			if left<=0:
				if role=="H5" and branch.role=="H3" and branch.has("skin") and not _divides(branch) and branch.get("carrier")==r.get("carrier"):
					if answer.get("at")!=branch.at or answer.get("point")!=branch.division.shares[token].basis.point: return {"status":"invalid_skin_receipt"}
					report.external_stop = {"point":branch.skin,"at":branch.at,"effect":answer.confirmed}
				continue
			var residual := JSON.stringify([answer.confirmed,answer.slot])
			if _requests.has(residual): pending.append(residual)
			else:
				report.balance += left
				report.awaiting += 1
	report.complete = report.awaiting+report.in_transit+report.transferred==0
	return report

func _withdrawn(lot: Dictionary) -> bool:
	return lot.has("transit") and not _world.subject_present(lot.transit.root)

# W17. The receipt references a still-open slot. The world event supplies
# its final sequence and time. No second allocation or absorption is made.
func _terminals(root: String, seq: int, at: int) -> Dictionary:
	var result := {}
	for work in _requests.values():
		var path: Dictionary = work.division.get("transit",{})
		if work.role!="H3" or path.get("root")!=root or not work.has("effect") or work.effect[0]>=seq: continue
		var slot: String = work.prefix+"balance"
		var key := JSON.stringify([work.effect,slot])
		if _requests.has(key):
			var consumed := _result(key)
			if not consumed.has("effect") or consumed.effect[0]>=seq: return {"error":"reused_transit"}
			continue
		var lot := _lot(work.effect,slot,"H3")
		var owner := _origin_branch(work.effect,slot)
		if path.start>at or path.due<=at or lot.get("transit")!=path or lot.get("amount",0)<=0 or owner.is_empty():
			return {"error":"unpaid_transit"}
		result[key] = {"version":1,"source":work.effect.duplicate(),"slot":slot,"amount":lot.amount,
			"unit":lot.unit,"start":path.start,"due":path.due,"at":at,"delegation":owner}
	return result

func withdrawal(root: String, tracks: Array, cut: Dictionary) -> Dictionary:
	if _world.cursor()!=cut or not _world.subject_present(root): return {"error":"obsolete_hull"}
	if _world.fields.exchange.flush(root,cut.at):
		_wake.call(true)
		return {"error":"pending_intake"}
	var closed := _terminals(root,cut.seq+1,cut.at)
	if closed.has("error") or tracks.size()!=closed.size(): return {"error":"different_vehicle_transit"}
	var seen := {}
	for track in tracks:
		var key := JSON.stringify([track.source,track.slot])
		if seen.has(key) or not closed.has(key) or not transit(root,track): return {"error":"unknown_vehicle_transit"}
		if not _delegation.is_valid() or not _delegation.call(closed[key].delegation.duplicate(true)): return {"error":"unclaimed_delegation"}
		seen[key] = true
	return closed

func terminals_match(parts: Array, seq: int, at: int) -> bool:
	for part in parts:
		if part.owner!="H3" or part.retired.is_empty(): continue
		var source: Dictionary = _world.row_at(part.subject,{"run":_world.run,"seq":seq-1,"at":at})
		if source.get("kind")!="vehicle": continue
		var expected := _terminals(part.subject,seq,at)
		if expected.has("error") or expected!=part.record.get("terminated"): return false
	return true

# X4 requests both projections from the same point. No new claim is
# issued here. A split branch can leave several tracks for one delegate.
func cabin_balance(cut: Dictionary) -> Dictionary:
	var live := {}
	var owners := {}
	var exits := {}
	if _world==null or _world.cursor()!=cut: return {"error":"obsolete_balance"}
	for work in _requests.values():
		if work.role!="H3" or not work.division.has("transit"): continue
		var slot: String = work.prefix+"balance"
		var key := JSON.stringify([work.effect,slot])
		if _requests.has(key): continue
		var lot := _lot(work.effect,slot,"H3")
		var t: Dictionary = work.division.transit
		if lot.get("transit")!=t or lot.get("exit")!=t.point or lot.until<t.due: return {"error":"missing_balance"}
		if _withdrawn(lot):
			if not exits.has(t.root):
				var receipt: Dictionary = _world.departure(t.root,cut)
				if receipt.get("ids",{}).get(t.root)!="H3": return {"error":"missing_vehicle_exit"}
				var event: Dictionary = _world.entry(receipt.seq)
				var original: Dictionary = event.effects.values()[receipt.effect[1]]
				for part in original.intent:
					if part.owner=="H3" and part.record.has("terminated"):
						exits[part.subject] = part.record.terminated
			if not exits.get(t.root,{}).has(key): return {"error":"missing_vehicle_terminal"}
			continue
		var parent := _origin_branch(work.effect,slot)
		if parent.is_empty(): return {"error":"missing_delegation"}
		var token := JSON.stringify([parent.source,parent.slot,parent.label,parent.generation])
		owners[token] = {"source":parent.source,"slot":parent.slot,"label":parent.label,"generation":parent.generation,
			"hard":parent.hard,"profile":parent.profile}
		if not t.has("start") or not t.has("origin"): return {"error":"missing_transit_origin"}
		live[key] = {"start":t.start,"origin":t.origin,"root":t.root,"due":t.due,"hit":{"normal":t.direction,"point":t.point,"speed":t.speed},
			"kind":lot.kind,"visited":t.visited,"exterior":true,"slot":slot,"source":work.effect}
	return {"tracks":live,"delegations":owners}

func vehicle_port() -> Dictionary:
	var result := for_owner("H3")
	result.erase("submit")
	result.erase("correct")
	result.withdrawal = withdrawal
	result.extend = extend
	result.compose = compose
	result.contact = contact
	result.complete = complete
	return result

var _preparing := {}

# Only E2 creates the portion contributions. Keep each independent
# causal sequence and identify every outgoing slot within the group.
static func _approach(lot: Dictionary) -> bool:
	return lot.has("carrier") and (lot.has("delegate_key") or lot.get("approach",false))

func approaching(source: Array,slot: String) -> bool:
	return _approach(_lot(source,slot,"H3"))

func transit(root: String,track: Dictionary) -> bool:
	var lot := _lot(track.source,track.slot,"H3")
	var t: Dictionary = lot.get("transit",{})
	return not _withdrawn(lot) and t.get("root")==root and t.origin==track.origin and t.start==track.start and t.direction==track.hit.normal and t.speed==track.hit.speed and t.due==track.due and t.visited==track.visited and not _requests.has(JSON.stringify([track.source,track.slot]))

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
		if _withdrawn(lot): return {"error":"terminated_transit"}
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
		var request: Dictionary = _requests.get(lot.get("delegate_key",""),{})
		if request.get("role")!="H5" or request.at!=cut.at: return {"error":"missing_vehicle_source"}
		var label: String = request.get("labels",{}).get(slot,slot if not request.has("joint") else "")
		var pass_to: Dictionary = request.division.get("pass",{}).get(label,{})
		if pass_to.get("to")!="H3" or _result(lot.delegate_key).get("effect")!=source: return {"error":"wrong_assignment"}
		hit = pass_to.contact
		visited = hit.continuous.duplicate()
		cut.seq = source[0]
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
		if _approach(offer.lot) and not context.path.get("inside_room",false):
			var reached: float = context.epsilon+context.hit.speed*0.000001
			var front: Array = context.path.layers.filter(func(face):return face.start<=reached)
			# A touched panel or an exposed receiver does not itself prove
			# entry. Only follow actually reached faces of this assignment.
			var visited: Array = front.filter(func(face):return face.token in entry.visited)
			var last := {}
			for face in visited:
				if last.is_empty() or face.start>last.start+context.epsilon: last = face
			var outside: bool = last.is_empty() or last.get("exterior",false)
			if outside and not _divides(offer.request) and (entry.division.has("transit") or not entry.division.shares.is_empty()):
				offer.request.approach = true
			if entry.has("skin"):
				var location = context.hit.point if last.is_empty() else last.exit
				if not outside or location!=entry.skin: return "unconfirmed_skin"
				if not _divides(offer.request) and (offer.request.remainder>0 or not entry.division["pass"].is_empty() or front.is_empty() and not entry.division.shares.is_empty()):
					return "unspent_surface_contact"
				offer.request.skin = entry.skin
		elif entry.has("skin"): return "unconfirmed_skin"
		var leaves: bool = entry.division.get("pass",{}).has("outside")
		if leaves or entry.division.has("transit"):
			var grant := available(entry.source,entry.slot,"H3")
			if grant.has("error"): return grant.error
			if grant.get("halt",true) or entry.division.get("transit",{}).get("due",cut.at)>grant.edge:
				return "outside_vehicle_window"
		if leaves:
			var origin := _origin_branch(entry.source,entry.slot)
			var outside: Dictionary = offer.request.division["pass"].outside.contact
			if origin.is_empty() or outside.get("version")!=2 or outside.point!=context.path.exit or outside.at!=cut.at or outside.subject!=group.subject:
				return "missing_outside_basis"
			if outside.direction!=context.hit.normal or outside.speed!=context.hit.speed or cut.at>=origin.hard: return "invalid_outside_motion"
			outside.parent = origin
			outside.hard = origin.hard
			outside.lifetime = origin.lifetime
			outside.profile = origin.profile
			outside.quantum = origin.quantum
			outside.continuous = context.path.get("departing",[]).duplicate()
			outside.continuous.append(JSON.stringify([group.subject,"cabin"]))
		if entry.division.get("carry",false):
			offer.request.incident = context.hit.duplicate(true)
			offer.request.scene = context.cut.seq
		offer.request.root = group.subject
		offer.request.speed = context.hit.get("speed",0.0)
		offer.request.visited = entry.visited
		offer.request.retained = context.visited.duplicate()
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

# Flight uses the same allocation and delivery rule as the other issuers.
# Linked inputs have one publication with separately indexed contributions.
var _flight_batch := {}

func _amendment(offer: Dictionary, proof: Dictionary) -> String:
	var earlier: String = offer.lot.get("replaces","")
	if earlier=="":
		return "" if proof.is_empty() else "missing_amendment"
	var old: Dictionary = _requests.get(earlier,{})
	if old.get("role")!="H5" or old.source!=proof.get("source") or old.slot!=proof.get("slot") or old.effect[0]>=offer.request.source[0] or old.get("effect")!=proof.get("effect") or old.get("generation")!=proof.get("generation"):
		return "unconfirmed_amendment"
	var original := _lot(old.source,old.slot,"H5")
	for field in ["kind","unit","subject"]:
		if original.get(field)!=offer.lot.get(field): return "changed_origin"
	for prior in _requests.values():
		if prior.get("corrects")==earlier: return "already_corrected"
	offer.request.corrects = earlier
	return ""

func compose_flight(requests: Dictionary, cut: Dictionary) -> Dictionary:
	_flight_batch.clear()
	var keys := requests.keys()
	keys.sort()
	var groups := {}
	var amendments := {}
	var sequence := 0
	for key in keys:
		sequence += 1
		var packet: Dictionary = requests[key]
		var offer := _allocate(packet.source,packet.slot,cut.at,packet.division,"H5")
		if offer.status!="ready" or key!=offer.key: return {"error":"flight/"+offer.status}
		if offer.lot.has("profile") and offer.lot.profile!=packet.profile: return {"error":"wrong_flight_profile"}
		var amendment := _amendment(offer,packet.get("amendment",{}))
		if amendment!="": return {"error":amendment}
		if offer.request.has("corrects"):
			if amendments.has(offer.request.corrects): return {"error":"conflicting_supplement"}
			amendments[offer.request.corrects] = true
		var request: Dictionary = offer.request
		for transfer in request.division.get("pass",{}).values():
			var contact: Dictionary = transfer.contact
			if contact.lifetime>offer.lot.until or contact.hard>contact.lifetime: return {"error":"excess_vehicle_authority"}
			var region: Dictionary = packet.evidence.regions[contact.face]
			contact.continuous = []
			# Only prior signed coverage surviving G3's departure check and
			# regions actually paid directly at this front can be excluded.
			for face in offer.lot.get("continuous",[]):
				if face in region.continuous: contact.continuous.append(face)
		var joint: String = packet.division.get("encounter",key)
		var prefix := str(sequence)+"/"
		request.prefix = prefix
		request.generation = packet.generation
		request.joint_kind = "flight"
		request.span = packet.evidence.duplicate(true)
		if request.has("carrier"): request.endpoint = packet.point
		request.revision = packet.revision
		request.labels = {}
		for label in request.division.get("pass",{}): request.labels[prefix+label] = label
		for label in request.division.get("children",{}): request.labels[prefix+label] = label
		if request.remainder>0: request.labels[prefix+"balance"] = "balance"
		var result := _draft(key,request,offer.lot,cut.at,prefix,packet.generation)
		if not result.has("group"): return {"error":result.result.status}
		var part = result.group
		part.record.span = request.span
		part.record.revision = request.revision
		part.record.labels = request.labels
		part.record.shares = request.division.shares.keys()
		if not packet.division.has("encounter"): part.derive(packet.source)
		else: part.record.meetings = packet.division.meetings.duplicate(true)
		for flash in packet.get("flashes",[]):
			for sense in flash.signals:
				var signal_rule: Dictionary = flash.signals[sense]
				part.stimulate(JSON.stringify([part.key,"encounter",part.pulses.size()]),sense,flash.at,signal_rule.radius,signal_rule.data,cut.at,cut.at)
				part.pulses.back().collision = true
		if groups.has(joint):
			var primary = groups[joint]
			for child in part.others: primary.include(child)
			part.others.clear()
			primary.include(part)
		else:
			groups[joint] = part
		var group = groups[joint]
		request.joint = group.key
		_flight_batch.get_or_add(group,{})[key] = request
	return {"groups":groups.values()}

func complete_flight(group, reply: Dictionary) -> Dictionary:
	var results := {}
	for key in _flight_batch[group]:
		var request: Dictionary = _flight_batch[group][key]
		request.effect = reply.effect.duplicate()
		_requests[key] = request
		results[key] = {"effect":request.effect.duplicate(),"division":request.division.duplicate(true),
			"prefix":request.prefix,"balance":request.remainder,"departures":request.get("departures",{}).duplicate(true),
			"materials":request.get("materials",{}).duplicate(true)}
		if request.has("carrier"): results[key].carrier = request.carrier.duplicate(true)
		request.erase("materials")
	_flight_batch.erase(group)
	return results

# P09b. This frontier exists only while a common instant is open. Each
# obligation names an actual output. No actor can declare a whole wave done.
var _instant := -1
var _closed_parents := {}
var _due_slots := {}
var _airborne := {}
var _vehicles_due := false

func pending_vehicle_distribution(at: int) -> bool:
	return _instant==at and _vehicles_due

func receiving_vehicles(at: int, required: bool) -> void:
	_begin_layer(at)
	_vehicles_due = required

func open_prior(at: int, ref: Array, role: String) -> bool:
	var key := JSON.stringify(ref)
	return at==_instant and _closed_parents.has(key) and _requests[key].role==role

func _begin_layer(at: int) -> void:
	if _instant==at: return
	_instant = at
	_closed_parents.clear()
	_due_slots.clear()
	_airborne.clear()
	_vehicles_due = false
	for key in _requests:
		var work: Dictionary = _requests[key]
		if work.at>=at or not work.division.has("children"): continue
		for name in work.division.children:
			if work.division.children[name].at==at:
				_due_slots[JSON.stringify([work.effect,work.prefix+name])] = "H5"

func departed(key: String, at: int) -> void:
	_begin_layer(at)
	_airborne[key] = true

func _accounted(key: String) -> bool:
	if _airborne.has(key): return true
	return _requests.has(key) and _result(key).has("effect")

func layer_ready(at: int, role: String, stage: String) -> bool:
	if _world==null or _world.now!=at or not _flight_batch.is_empty(): return false
	_begin_layer(at)
	# Vehicle cross-sections are produced after incident arrivals, before
	# receiving direct shares. A vehicle cannot wait on its own interior.
	if stage=="incoming":
		for key in _due_slots:
			if _due_slots[key]=="H5" and not _accounted(key): return false
		return role=="H3"
	var outstanding := {}
	for key in _due_slots:
		if not _accounted(key): outstanding[_due_slots[key]] = true
	if not outstanding.is_empty():
		return stage=="next" and role==("H5" if outstanding.has("H5") else "H3")
	if _vehicles_due: return false
	var here := {}
	var following := {}
	for key in _requests:
		var work: Dictionary = _requests[key]
		if work.at!=at or _closed_parents.has(key): continue
		var result := _result(key)
		if not result.has("effect"): return false
		here[key] = true
		var prefix: String = work.get("prefix","")
		for label in work.division.get("pass",{}):
			var ref := JSON.stringify([result.effect,prefix+label])
			var to: String = work.division["pass"][label].to
			if to=="H3":
				if not _accounted(ref): return false
			else: following[ref] = to
		if stage=="receive": continue
		for name in work.get("departures",{}): following[JSON.stringify([result.effect,prefix+name])] = work.role
		for name in work.division.get("children",{}):
			if work.division.children[name].at==at:
				following[JSON.stringify([result.effect,prefix+name])] = work.role
		if work.remainder>0 and not work.division.has("transit"):
			following[JSON.stringify([result.effect,prefix+"balance"])] = work.role
		for label in work.division.shares:
			var response := receipt(work.source,work.slot,label,work.role)
			if not response.has("confirmed"): return false
			if response.get("remaining",0)>0:
				following[JSON.stringify([response.confirmed,response.slot])] = work.role
	if stage=="receive": return true
	if stage=="sample": return following.is_empty() or following.keys().all(func(slot):return _accounted(slot))
	_closed_parents.merge(here)
	_due_slots = following
	return role=="H5" or not following.values().has("H5")

# A response is not a spendable balance. Only the same E2 publication can
# turn a measured remainder into a slot of that particular input.
static func _material_result(key: String, request: Dictionary, lot: Dictionary, answers: Array, intervals: Dictionary) -> Dictionary:
	var event := JSON.stringify([key,lot.subject,"partition",""])
	var exits := {}
	var forks := {}
	var materials := {}
	var index := 0
	for face in request.division.get("structures",{}):
		var item: Dictionary = request.division.structures[face]
		var id := JSON.stringify([event,index])
		index += 1
		var rows := answers.filter(func(r):return r.id==id)
		var observed: Dictionary = intervals.get(id,{})
		if rows.size()!=1 or observed.get("target")!=item.target or observed.get("source",{}).get("key")!=event:
			return {"error":"missing_material_response"}
		var response: Dictionary = rows.front()
		for field in ["remaining","spent","lost","reached"]:
			if response.get(field)!=observed.get(field): return {"error":"different_material_response"}
		var amount: float = response.remaining
		if response.reached!=item.segment.end or amount<0 or amount>item.amount or response.spent<0 or response.lost<0:
			return {"error":"unrelated_material_response"}
		var solid: bool = not observed.intervals.is_empty()
		var portion: float = item.local if solid else item.amount
		if absf(amount+response.spent+response.lost-portion)>lot.quantum*0.0000001:
			return {"error":"unbalanced_material_response"}
		var name := JSON.stringify(["material",face])
		var status := "no_contact"
		if not solid:
			if response.exit!=null or response.spent!=0 or (not item.segment.terminal and amount!=item.amount):
				return {"error":"unsupported_material_loss"}
		else:
			if item.segment.has("area"):
				if response.exit!=null or amount>0: return {"error":"area_escape"}
			elif not response.exit is Vector3 or response.exit!=observed.exit: return {"error":"missing_material_exit"}
			var stock := Measure.units(item.amount,lot.quantum)-Measure.units(portion,lot.quantum)-Measure.units(item.retired,lot.quantum)
			for label in item.conditional:
				var child: Dictionary = item.conditional[label]
				var count := Measure.units(child.amount,lot.quantum)
				if count<=0 or count>stock or child.at<request.at or child.at>=lot.until or forks.has(label): return {"error":"invalid_material_split"}
				stock -= count
				forks[label] = child
			if stock!=0: return {"error":"unbalanced_material_split"}
			status = "through" if amount>0 else "absorbed"
		materials[face] = {"status":status,"slot":name,"remaining":amount,"spent":response.spent,
			"lost":response.lost+(item.retired if solid else 0.0),"terminal":item.segment.terminal,
			"exit":response.exit,"reached":response.reached,
			"intervals":observed.intervals.map(func(cell):return cell.segment.duplicate())}
		if amount<=0:
			if request.has("carrier") and request.span.regions.size()==1:
				if not solid or observed.remaining==0 and response.lost>=lot.quantum and not item.segment.has("area"):
					request.endpoint = item.segment.end
				elif observed.has("last_spent"):
					request.endpoint = preload("../spatial/flight_span.gd").spent_point(item.segment,observed.last_spent)
			continue
		if item.segment.terminal or Measure.units(amount,lot.quantum)<=0: return {"error":"invalid_material_balance"}
		exits[name] = {"amount":amount,"unit":lot.unit,"kind":lot.kind,"quantum":lot.quantum,
			"delegate":"H5","incident":lot.incident+[face],"profile":lot.profile,"parent_key":key,"until":lot.until,
			"exit":response.reached,"material_exit":response.exit,"segment":id,
			"continuous":_continuous(lot,request.span,face)}
		for layer in lot.get("layers",{}):
			if lot.layers[layer].face in request.span.regions[face].continuous: exits[name].get_or_add("layers",{})[layer] = lot.layers[layer]
		if item.segment.has("tail"): exits[name].tail = item.segment.tail.duplicate(true)
	return {"exits":exits,"forks":forks,"materials":materials}

func materialize(changes: Dictionary, joint: Dictionary) -> String:
	for group in _flight_batch:
		for key in _flight_batch[group]:
			var request: Dictionary = _flight_batch[group][key]
			if not request.division.has("structures"): continue
			if not changes.has(group) or not joint.has("draft"): return "missing_material_cut"
			var lot := _lot(request.source,request.slot,"H5")
			var result := _material_result(key,request,lot,joint.responses.get(group.key,[]),joint.draft.record.intervals)
			if result.has("error"): return result.error
			request.departures = result.exits
			request.materials = result.materials
			for label in result.forks:
				request.division.get_or_add("children",{})[label] = result.forks[label]
				request.labels[request.prefix+label] = label
			for name in result.exits: request.labels[request.prefix+name] = name
			var parent := JSON.stringify([key,lot.subject,"partition",""])
			var records: Array = changes[group].intent.filter(func(item):return item.key==parent)
			if records.size()!=1: return "missing_material_owner"
			# Only H2's confirmed exits continue the original carrier. Staged
			# mail and the intent share the same signed letter payload.
			for letter in changes[group].mail:
				if letter.data.get("allocation")==key:
					_mark_fragment(letter.data,lot,request,"delivery",letter.data.share)
			var record: Dictionary = records.front().record
			record.labels = request.labels.duplicate()
			if request.has("endpoint"): record.endpoint = request.endpoint
			var issues := _issues(key,request,lot,request.prefix)
			if not issues.is_empty(): record.issues = issues
	return ""


# Reconstruct from actual emissions and granted slots, including those
# which never reached a receiver. A missing request alone proves nothing.
func flight_balance(cut: Dictionary, history := false) -> Dictionary:
	var result := {"releases":{},"open":{},"assignments":0,"last":0,"instruments":{}}
	var delivered := {}
	if history: result.events = []
	for seq in range(1,cut.seq+1):
		var event: Dictionary = _world.entry(seq)
		if event.is_empty(): return {"error":"missing_flight_segment"}
		if history:
			for mail in event.mail:
				if mail.from not in ["H3","H5"] or not mail.data.has("allocation"): continue
				if mail.from=="H3" and _origin_branch(mail.data.parent,mail.data.slot).is_empty(): continue
				delivered[mail.id] = mail
		for effect in event.effects.values():
			if effect.get("physical",{}).has("stopped"): continue
			var grants: Dictionary = effect.get("releases",{}).duplicate()
			for slot in grants:
				var output: Dictionary = grants[slot]
				var id := JSON.stringify([effect.ref,slot])
				result.last = seq
				result.releases[id] = {"item":output.subject,"at":event.at,"start":output.exit,"direction":output.direction,
					"ordinal":output.ordinal,"mode":output.mode,"unit":output.unit,"kind":output.kind}
				if history: result.events.append({"stage":"release","at":event.at,"source":effect.ref,"slot":slot,"point":output.exit,"profile":output.profile})
			for part in effect.intent:
				var record: Dictionary = part.record
				for slot in record.get("issues",{}):
					var item: Dictionary = record.issues[slot]
					if item.get("delegate")!="H5": continue
					if grants.has(slot): return {"error":"duplicate_flight_slot"}
					grants[slot] = item
				if part.owner=="H5" and record.has("sampling"):
					var line := JSON.stringify([record.parent,record.slot])
					if record.sampling!=result.instruments.get(line,0): return {"error":"different_probe_sequence"}
					result.instruments[line] = record.sampling+1
				if history:
					var issue := _history_part(result.events,part,effect.ref,event.at,delivered)
					if issue!="": return {"error":issue}
				if history and part.owner=="H3" and not record.get("terminated",{}).is_empty():
					result.events.append({"stage":"departure","at":event.at,"effect":effect.ref,"vehicle":part.subject,"slots":record.terminated.keys()})
				if history and record.has("field"):
					var field: Dictionary = record.field
					result.events.append({"stage":"field","at":event.at,"effect":effect.ref,"id":field.key,"closed":field.closed})
			for slot in grants:
				var id := JSON.stringify([effect.ref,slot])
				if _requests.has(id):
					if not _result(id).has("effect"): return {"error":"unsettled_flight_slot"}
					continue
				var lot := _lot(effect.ref,slot,"H5")
				if lot.is_empty(): return {"error":"unproven_flight_slot"}
				result.open[id] = {"amount":lot.amount,"until":lot.until,"profile":lot.get("profile",""),
					"at":event.at,"scheduled":lot.get("motion",{}).get("at",event.at),"origin":lot.get("exit"),"order":JSON.stringify(lot.incident).sha256_text()}
	for key in _requests:
		var request: Dictionary = _requests[key]
		var reply := _result(key)
		if not reply.has("effect"): continue
		var division: Dictionary = request.division
		for transfer in division.get("pass",{}).values():
			if transfer.to=="H5": result.assignments += 1
	if not delivered.is_empty(): return {"error":"missing_flight_receipt"}
	return result

# Walk original journal order, including several branches within one
# physical contribution. No present receiver is consulted during replay.
func _history_part(events: Array,part: Dictionary,effect: Array,at: int,delivered: Dictionary) -> String:
	var record: Dictionary = part.record
	if part.owner in ["H3","H5"] and record.has_all(["parent","slot","stopped"]) and (part.owner=="H5" or not _origin_branch(record.parent,record.slot).is_empty()):
		var successors := []
		for slot in record.get("issues",{}):
			var child: Dictionary = record.issues[slot]
			successors.append({"source":effect,"slot":slot,"owner":child.delegate,"amount":child.amount,
				"exit":child.get("exit"),"due":maxi(at,child.get("transit",{}).get("due",child.get("motion",{}).get("at",at)))})
		var shares := []
		for letter in delivered.values():
			if letter.effect==effect and letter.data.parent==record.parent and letter.data.slot==record.slot: shares.append(letter.data.share)
		var materials := {}
		var key := JSON.stringify([record.parent,record.slot])
		var request: Dictionary = _requests.get(key,{})
		if request.get("division",{}).has("structures"):
			var local := _material_receipt(key,request,_lot(record.parent,record.slot,part.owner),_world.result(request.joint))
			if local.has("error"): return local.error
			materials = local.materials
		events.append({"stage":"partition","materials":materials,"at":at,"owner":part.owner,"source":record.parent,"slot":record.slot,
			"effect":effect,"stopped":record.stopped,"unit":record.unit,"shares":shares,"successors":successors})
	for id in part.ack:
		if not delivered.has(id): continue
		var mail: Dictionary = delivered[id]
		if part.owner!=mail.recipient: continue
		var next := []
		var remaining := 0.0
		for slot in record.get("issues",{}):
			var child: Dictionary = record.issues[slot]
			if child.get("residual")!={"key":mail.data.allocation,"share":mail.data.share}: continue
			remaining += child.amount
			next.append({"source":effect,"slot":slot,"owner":child.delegate,"amount":child.amount})
		var local := {"stage":"receipt","owner":part.owner,"at":at,"subject":part.subject,"source":mail.data.parent,
			"slot":mail.data.slot,"partition":mail.effect,"share":mail.data.share,"effect":effect,"successors":next}
		if mail.data.basis.has("work"):
			local.applied = mail.data.basis.work-remaining
			local.unit = mail.data.unit
		events.append(local)
		delivered.erase(id)
	return ""

func _material_receipt(key: String,r: Dictionary,lot: Dictionary,row: Dictionary) -> Dictionary:
	var physical: Dictionary = row.result.get("physical",{})
	var signed := {}
	for authority in _world.entry(r.effect[0]).effects.values():
		if authority.ref!=physical.get("effect"): continue
		for part in authority.intent:
			if part.owner=="H2" and part.record.has("intervals"): signed = part.record.intervals
	return _material_result(key,r.duplicate(true),lot,physical.get("remaining",[]),signed)
