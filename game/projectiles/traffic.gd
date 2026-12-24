extends RefCounted
## The cursor covers complete journal entries. A pending group is never
## advanced past a missing issuer proof, even when other releases are valid.
var support: Callable
var fields = preload("exterior_fields.gd").new()
var _samples := {}
var _instruments := {}
var _content := {}
var _flight := {}
var _portions := {}
var _equipment: Callable
var _through := 0
var _moving := {}
const Motion = preload("motion.gd")
var _measure: Callable
var _channel
var _request_round: Callable
var _proof := []
var _planned := {}
var _prepared := {}
var _blocked := ""
var _receiving := {}
var _layer: Callable
var _new := {}
var _batch := {}
var _debt := -1
var _following := {}
var _delegated := {}
var _assignments := 0
var _delayed := {}
var _uncollected := {}

func install(queue, content: Dictionary, flight: Dictionary, portions: Dictionary, equipment: Callable, measure: Callable, layer: Callable) -> String:
	if not flight.has("origins") or not portions.has("available") or not equipment.is_valid():
		return "missing_release_port"
	_content = content
	_flight = flight
	fields.install(flight.field,content)
	_portions = portions
	_equipment = equipment
	_measure = measure
	_layer = layer
	_request_round = queue.request_round
	_channel = queue.bind("H5",self)
	if _channel==null or not _flight.bind.call(resolve_span): return "missing_flight_authority"
	if not _portions.bind_renewal.call(_renew,_conditions,_has_delegation): return "missing_renewal_authority"
	queue.bound_interval(_boundary)
	queue.bound_interval(flight.field.boundary)
	queue.before_reception(self)
	queue.before_observation(self)
	return ""

static func key(ref: Array, slot: String) -> String:
	return JSON.stringify([ref,slot])

func distribute(cut: Dictionary) -> Dictionary:
	for id in _uncollected.keys():
		settled(_uncollected[id],{})
	if not _uncollected.is_empty(): return {"error":"unsettled_span"}
	if not _batch.is_empty():
		if not _batch.get("handles",[]).is_empty(): return {"groups":_batch.handles,"again":true}
		var pending := _received(_batch.cut)
		if pending!="": return {"error":pending}
	for id in _delayed.keys():
		if _delayed[id].cursor==cut.at:
			_new[id] = _delayed[id]
			_delayed.erase(id)
	if _through==cut.seq and _new.is_empty(): return {}
	var page: Dictionary = _flight.origins.call(_through,cut)
	if page.has("error"): return page
	var accepted := {}
	for output in page.outputs:
		var proof: Dictionary = _equipment.call(output.source,output.slot)
		if proof.is_empty() or proof.version!=_content.revision:
			return {"error":"unconfirmed_emitter"}
		var rule: Dictionary = _content.profiles.get(proof.profile,{})
		if rule.is_empty() or proof.kind!=rule.kind or proof.unit!=rule.unit:
			return {"error":"unknown_emission_rule"}
		var lot: Dictionary = _portions.available.call(output.source,output.slot)
		if lot.is_empty() or lot.claimed or lot.amount!=proof.amount or lot.until!=proof.until or lot.origin!=output.start:
			return {"error":"release_entitlement"}
		var id := key(output.source,output.slot)
		if output.at!=cut.at or accepted.has(id) or _moving.has(id):
			return {"error":"release_boundary"}
		accepted[id] = Motion.launch(output,proof,rule)
	_new.merge(accepted)
	_through = page.through
	if _new.is_empty(): return {}
	var spans := {}
	var tickets := {}
	for id in _new:
		var branch: Dictionary = _new[id]
		var grant: Dictionary = _portions.available.call(branch.source,branch.slot)
		if grant.is_empty() or grant.claimed or grant.amount!=branch.amount: return {"error":"unavailable_successor"}
		if not branch.get("held",false):
			if grant.origin!=branch.get("tail",Motion.sample(branch,branch.cursor)).point: return {"error":"unavailable_successor"}
			branch.inside.clear()
			for face in grant.continuous: branch.inside[face] = true
		if grant.has("fragment"):
			_passive(branch,_content.profiles[branch.profile])
			branch.signal = grant.fragment
		branch.order = grant.order
		if not branch.has("signal"): branch.signal = grant.order
		if grant.replaces!="":
			branch.amendment = grant.amendment
		spans[id] = Motion.span(branch,_content.profiles[branch.profile],cut.at)
		tickets[id] = {"owner":"H5","id":id,"start":cut.at,"generation":branch.get("generation",1),"data":_payload(branch)}
	# A newly paid output may overlap a segment already scheduled at this
	# endpoint. Its original ticket survives unless a meeting is confirmed.
	for id in _moving:
		var airborne: Dictionary = _moving[id]
		if airborne.cursor!=cut.at: return {"error":"stale_endpoint"}
		spans[id] = Motion.span(airborne,_content.profiles[airborne.profile],cut.at)
		spans[id].passing = true
		tickets[id] = {"owner":"H5","id":id,"start":cut.at,"generation":airborne.generation,"data":_payload(airborne)}
	var certificate: Dictionary = _measure.call(cut,cut.at,spans)
	if certificate.has("error"): return certificate
	_proof = certificate.id
	_batch = {"tickets":tickets,"cut":cut.duplicate(),"proof":_proof}
	var result: Dictionary = _flight.immediate.call(cut,_proof,tickets)
	if result.has("error"):
		_batch.clear()
		return result
	_batch.handles = result.groups
	if result.groups.is_empty():
		var issue := _received(cut)
		return {} if issue=="" else {"error":issue}
	return {"groups":result.groups,"again":true}

func applied(receipts: Dictionary) -> String:
	if not _samples.is_empty(): return _read_samples()
	for handle in _batch.handles:
		var result: Dictionary = receipts.get(handle,{})
		if result.get("status")!="applied": return result.get("status","missing_flight_application")
	_batch.handles = []
	return _received(_batch.cut)

func _received(cut: Dictionary) -> String:
	var results := {}
	for id in _batch.tickets:
		results[id] = _flight.span_result.call(_batch.tickets[id],_batch.proof)
		if results[id].status=="pending": return "missing_initial_contact"
	for id in results:
		var answer: Dictionary = results[id]
		var branch: Dictionary = _new.get(id,_moving.get(id,{}))
		var hit: Dictionary = answer.get("hit",{})
		if _moving.has(id):
			if answer.status=="clear":
				_flight.ack.call(_batch.tickets[id],_batch.proof)
				_batch.tickets.erase(id)
				continue
			var ticket: Dictionary = _channel.result(id)
			if ticket.get("generation")!=branch.generation or _channel.cancel(ticket)!="cancelled": return "obsolete_meeting"
			_moving.erase(id)
		_touch(branch,hit)
		if answer.status=="clear" and hit.has("hold"):
			_wait_for_layer(id,branch,hit,cut.at)
			_flight.ack.call(_batch.tickets[id],_batch.proof)
			_batch.tickets.erase(id)
			_new.erase(id)
			continue
		if answer.status=="clear":
			if branch.has("tail"):
				branch.erase("tail")
				Motion.advance(branch,_content.profiles[branch.profile],cut.at)
			branch.erase("held")
			var issue := _schedule(id,branch,branch.get("generation",0))
			if issue!="": return issue
		else:
			_resolved(id,branch,answer)
		_flight.ack.call(_batch.tickets[id],_batch.proof)
		_batch.tickets.erase(id)
		_new.erase(id)
	if not _flight.receive.call(cut): return "obsolete_origin"
	# Distributors skipped before this batch was accepted need one chance
	# to collect, even when every arrival was booked into the future.
	if not results.is_empty() and results.values().all(func(value): return value.status=="clear"):
		_request_round.call(true)
	_batch.clear()
	return ""

static func _payload(branch: Dictionary) -> Dictionary:
	return {"source":branch.source,"slot":branch.slot,"amendment":branch.get("amendment",{}).duplicate(true)}

func _schedule(id: String, branch: Dictionary, previous: int) -> String:
	var due := Motion.until_change(branch,_content.profiles[branch.profile])
	var ticket: Dictionary = _channel.plan(id,previous,due,_payload(branch),true)
	if ticket.status!="scheduled": return "flight_work/"+ticket.status
	branch.generation = ticket.generation
	_moving[id] = branch
	return ""

func limit(ticket: Dictionary, _start: int, through: int, _same: Array) -> int:
	return mini(ticket.due,through)

func _boundary(cut: Dictionary, through: int) -> Dictionary:
	if _blocked!="": return {"error":_blocked}
	if _moving.is_empty(): return {"edge":through}
	var spans := {}
	for id in _moving:
		var branch: Dictionary = _moving[id]
		if branch.cursor!=cut.at: return {"error":"flight_cursor"}
		spans[id] = Motion.span(branch,_content.profiles[branch.profile],through)
	var candidate: Dictionary = _measure.call(cut,through,spans)
	_proof = candidate.get("id",[])
	_planned = candidate.get("planned",{})
	return candidate

func prepare(ticket: Dictionary, _at: int) -> Dictionary:
	_prepared[ticket.id] = _proof.duplicate()
	var request := ticket.duplicate(true)
	request.prediction = _planned.get(ticket.id,{})
	request.revision = 1
	var issue: String = _flight.prepare.call(request,_proof)
	if issue!="": _blocked = issue
	return {"after_physics":true}

func resolve_span(measured: Dictionary) -> Dictionary:
	if measured.id!=_proof or _blocked!="": return {"error":"unbound_span"}
	var choices := {}
	var events := preload("encounters.gd").allocate(measured.tracks,measured.hits,measured.crossings,_content.profiles)
	var amendments := {}
	var exhausted := {}
	for id in measured.tracks:
		var track: Dictionary = measured.tracks[id]
		var branch: Dictionary = _new.get(id,_moving.get(id,{}))
		var hit: Dictionary = measured.hits.get(id,{})
		if measured.candidates.has(id) and measured.candidates[id].prediction!=hit:
			amendments[id] = {"previous":measured.candidates[id].revision,"replacement":hit}
		var event: Dictionary = events.get(id,{})
		var remaining: float = event.get("remaining",branch.amount)
		var division := {}
		if remaining>0:
			if hit.is_empty() or hit.leaving:
				if track.terminal and not hit.has("hold"): division.stopped = remaining
				elif not event.is_empty(): division.resume = {"amount":remaining,"point":hit.get("hold",track.end),"inside":track.inside}
			else:
				var reached := branch.duplicate()
				reached.amount = remaining
				division = _partition(reached,hit,track,measured.id[3])
				if division.has("error"): return division
		if not event.is_empty():
			if event.remaining==0: exhausted[id] = true
			division.encounter = event.group
			division.meetings = event.links
			division.stopped = division.get("stopped",0.0)+event.cost
		if not division.is_empty(): choices[id] = division
	return {"choices":choices,"amendments":amendments,"exhausted":exhausted}

func _partition(branch: Dictionary, hit: Dictionary, track: Dictionary, at: int) -> Dictionary:
	var rules: Dictionary = _content.profiles[branch.profile]
	var weights := {}
	for face in hit.regions: weights[face] = hit.regions[face].weight
	var apportioned := Motion.front(branch.amount,rules,weights,hit.regions,track.terminal)
	var portions: Dictionary = apportioned.portions
	var division := {}
	var stopped := 0
	for face in portions:
		var units: int = roundi(portions[face]/rules.quantum)
		if units<=0: continue
		var region: Dictionary = hit.regions[face]
		var children: Array = [] if track.terminal or region.kind=="vehicle" else rules.get("children",[])
		var amounts: Dictionary = apportioned.by_face[face]
		var structure := {}
		if region.owner=="H2":
			# Subdivision remains conditional until H2 confirms solid contact.
			structure = {"target":region.subject,"amount":portions[face],"segment":region.material.duplicate(true),
				"local":amounts.direct,"retired":0.0,"conditional":{}}
			division.get_or_add("structures",{})[face] = structure
		elif amounts.direct>0:
			if region.owner=="stop": stopped += roundi(amounts.direct/rules.quantum)
			else:
				var issue := _contact(division,amounts.direct,region,branch,at,track.terminal)
				if issue!="": return {"error":issue}
		var remainder: float = Motion.sample(branch,at).range
		for index in children.size():
			var child: Dictionary = children[index]
			var amount: float = amounts[str(index)]
			if amount<=0: continue
			var birth: int = at+child.get("delay",0)
			if birth>=branch.end or remainder<=0:
				if structure.is_empty(): stopped += roundi(amount/rules.quantum)
				else: structure.retired += amount
				continue
			var direction: Vector3 = child.get("rotate",Basis.IDENTITY)*region.direction
			var name := JSON.stringify(["child",face,index])
			var family: Dictionary = division.get_or_add("children",{}) if structure.is_empty() else structure.conditional
			family[name] = {"profile":child.profile,
				"credits":_content.profiles[child.profile].get("sensor",{}).get("budget",0),
				"point":region.point,"at":birth,"amount":amount,"direction":direction.normalized(),
				"range":minf(remainder,_content.profiles[child.profile].range),"face":face}
	if stopped>0: division.stopped = stopped*rules.quantum
	return division

func _contact(division: Dictionary, amount: float, hit: Dictionary, branch: Dictionary, at: int, terminal: bool) -> String:
	var measure := {"subject":hit.subject,"point":hit.point,"normal":hit.normal,"direction":hit.direction,
		"speed":hit.speed,"error":hit.uncertainty,"zone":hit.zone,"face":hit.face,"seconds":hit.seconds,"frame":hit.frame}
	match hit.owner:
		"H3":
			var remaining: float = maxf(0,Motion.sample(branch,at).range)
			var hard := branch.end if hit.speed<=0 else mini(branch.end,at+ceili(1000000.0*remaining/hit.speed))
			if Motion.stops_at(branch,_content.profiles[branch.profile],at): hard = at
			measure.version = 2
			measure.surface_normal = hit.normal
			measure.normal = hit.direction
			measure.hard = hard
			measure.lifetime = branch.end
			measure.window = mini(hard,Motion.until_change(branch,_content.profiles[branch.profile]))
			measure.profile = branch.profile
			division.get_or_add("pass",{})[hit.face] = {"to":"H3","contact":measure,"amount":amount}
		"H4","E5":
			measure.work = amount
			if not terminal or hit.has("tail"): measure.exit = hit.center
			if hit.owner=="E5": measure.worn = hit.worn.duplicate()
			division.get_or_add("shares",{})[hit.face] = {"to":hit.owner,"subject":hit.subject,"basis":measure,"zone":hit.zone}
		_: return "missing_contact_owner/"+hit.owner
	return ""

static func _touch(branch: Dictionary, hit: Dictionary) -> void:
	for face in hit.get("departing",[]): branch.inside.erase(face)

func settled(ticket: Dictionary, reply: Dictionary) -> void:
	var answer: Dictionary = _flight.span_result.call(ticket,_prepared[ticket.id])
	if answer.status=="pending":
		_uncollected[ticket.id] = ticket
		return
	_uncollected.erase(ticket.id)
	_flight.ack.call(ticket,_prepared[ticket.id])
	_prepared.erase(ticket.id)
	var branch: Dictionary = _moving[ticket.id]
	var hit: Dictionary = answer.get("hit",{})
	_touch(branch,hit)
	reply.merge({"status":"applied","at":answer.at},true)
	if answer.status=="clear":
		if hit.has("hold"):
			_moving.erase(ticket.id)
			_wait_for_layer(ticket.id,branch,hit,answer.at)
			return
		Motion.advance(branch,_content.profiles[branch.profile],answer.at)
		var issue := _schedule(ticket.id,branch,ticket.generation)
		if issue!="": _blocked = issue
		return
	reply.effect = answer.effect.duplicate()
	_moving.erase(ticket.id)
	_resolved(ticket.id,branch,answer)

func _wait_for_layer(id: String, branch: Dictionary, hit: Dictionary, at: int) -> void:
	branch.cursor = at
	branch.held = true
	if hit.has("tail"): branch.tail = hit.tail
	_following[id] = branch
	_debt = at

func _resolved(id: String, branch: Dictionary, answer: Dictionary) -> void:
	branch.erase("held")
	branch.erase("generation")
	for peer in answer.division.get("meetings",{}).values():
		branch.met[peer.line] = true
	if answer.division.has("resume"):
		var slot: String = answer.prefix+"balance"
		var successor := branch.duplicate(true)
		successor.erase("amendment")
		successor.erase("tail")
		if answer.get("hit",{}).has("tail"):
			successor.cursor = answer.at
			successor.tail = answer.hit.tail
		else: Motion.advance(successor,_content.profiles[branch.profile],answer.at)
		successor.merge({"source":answer.effect,"slot":slot,"amount":answer.balance},true)
		_following[key(answer.effect,slot)] = successor
	for face in answer.division.get("structures",{}):
		var material: Dictionary = answer.materials[face]
		if material.status=="through" or material.status=="no_contact" and material.remaining>0:
			if not answer.departures.has(material.slot):
				_blocked = "missing_material_departure"
				return
	for name in answer.get("departures",{}):
		var exit: Dictionary = answer.departures[name]
		var slot: String = answer.prefix+name
		var release: Dictionary = _portions.available.call(answer.effect,slot)
		if release.get("amount")!=exit.amount or release.origin!=exit.exit or release.claimed:
			_blocked = "unconfirmed_material_departure"
			return
		var successor := branch.duplicate(true)
		successor.erase("amendment")
		successor.erase("tail")
		if exit.has("tail"):
			successor.tail = exit.tail.duplicate(true)
			successor.cursor = answer.at
		else: Motion.advance(successor,_content.profiles[branch.profile],answer.at)
		successor.merge({"source":answer.effect,"slot":slot,"amount":exit.amount},true)
		_following[key(answer.effect,slot)] = successor
	for label in answer.division.get("pass",{}):
		var contact: Dictionary = answer.division["pass"][label].contact
		var token := JSON.stringify([branch.source,branch.slot,label,answer.generation])
		_delegated[token] = {"label":label,"branch":branch.duplicate(true),"at":answer.at,"hard":contact.hard,
			"range":Motion.sample(branch,answer.at).range,"edge":contact.window,"speed":contact.speed}
		if answer.has("carrier"): _delegated[token].carrier = answer.carrier
	for name in answer.division.get("children",{}):
		var edge: Dictionary = answer.division.children[name].duplicate(true)
		edge.source = answer.effect
		edge.slot = answer.prefix+name
		edge.start = edge.point
		var lot: Dictionary = _portions.available.call(edge.source,edge.slot)
		if lot.get("amount")!=edge.amount or lot.claimed or lot.origin!=edge.start:
			_blocked = "unconfirmed_successor"
			return
		edge.until = lot.until
		var successor := Motion.launch(edge,edge,_content.profiles[edge.profile])
		successor.range = edge.range
		var label := key(edge.source,edge.slot)
		if edge.at>answer.at: _delayed[label] = successor
		else: _following[label] = successor
	if not _following.is_empty(): _debt = answer.at
	if not answer.division.shares.is_empty() or not answer.division.get("pass",{}).is_empty():
		_receiving[id] = {"branch":branch,"answer":answer}
	else:
		fields.resolve(id,answer)

func next_at() -> int:
	var due := _debt
	for branch in _delayed.values():
		if due<0 or branch.cursor<due: due = branch.cursor
	for branch in _new.values():
		if due<0 or branch.cursor<due: due = branch.cursor
	return due

func collect_due(cut: Dictionary) -> Dictionary:
	if _blocked!="": return {"error":_blocked}
	_debt = -1
	if _receiving.is_empty() and _following.is_empty() and _delegated.is_empty(): return distribute(cut) if not _new.is_empty() else {}
	if _layer.call(cut,"next")!="ready":
		_debt = cut.at
		return {}
	var collected := []
	var launched := []
	var exits := _outside(cut)
	if exits!="": return {"error":exits}
	for id in _receiving.keys():
		var work: Dictionary = _receiving[id]
		var branch: Dictionary = work.branch
		var complete := true
		for label in work.answer.division.shares:
			var receipt: Dictionary = _portions.receipt.call(branch.source,branch.slot,label)
			if receipt.status=="pending":
				complete = false
				continue
			if not receipt.has("confirmed"): return {"error":"missing_local_receipt"}
			if receipt.get("remaining",0)>0 and not work.get("returned",{}).has(label):
				launched.append({"work":work,"receipt":receipt,"label":label})
		for label in work.answer.division.get("pass",{}):
			var progress: Dictionary = _portions.progress.call(branch.source,branch.slot,label)
			if progress.status=="accepted" and progress.awaiting==0 and (progress.complete or progress.in_transit>0 or progress.transferred>0):
				continue
			if progress.status not in ["pending","assigned","accepted"]: return {"error":"invalid_transfer"}
			complete = false
		if complete: collected.append(id)
		else: _debt = cut.at
	for item in launched:
		var issue := _residual(item.work,item.receipt,cut)
		if issue!="": return {"error":issue}
		item.work.get_or_add("returned",{})[item.label] = true
	for id in collected:
		fields.resolve(id,_receiving[id].answer)
		_receiving.erase(id)
	_new.merge(_following)
	_following.clear()
	if not _new.is_empty(): return distribute(cut)
	return {}

func _residual(work: Dictionary, receipt: Dictionary, cut: Dictionary) -> String:
	var source: Array = receipt.confirmed
	var id := key(source,receipt.slot)
	if _moving.has(id) or _new.has(id): return ""
	var lot: Dictionary = _portions.available.call(source,receipt.slot)
	if lot.get("amount")!=receipt.remaining or lot.claimed or not lot.origin is Vector3: return "missing_residual"
	var prior: Dictionary = work.branch
	var current := Motion.sample(prior,cut.at)
	var branch := prior.duplicate(true)
	var region: Dictionary = work.answer.hit.regions[receipt.share]
	if region.has("tail"):
		branch.merge({"source":source,"slot":receipt.slot,"cursor":cut.at,"amount":lot.amount,
			"tail":region.tail.duplicate(true)},true)
		branch.erase("amendment")
		_new[id] = branch
		return ""
	Motion.advance(branch,_content.profiles[branch.profile],cut.at)
	branch.merge({"source":source,"slot":receipt.slot,"at":cut.at,"cursor":cut.at,"amount":lot.amount,
		"point":lot.origin,"velocity":Motion.sample(branch,cut.at).velocity,"range":current.range,"end":mini(branch.end,lot.until)},true)
	branch.erase("amendment")
	branch.erase("tail")
	_new[id] = branch
	return ""

func close() -> void:
	# X4 has stopped dispatch. Discard this candidate's work, never the
	# catalog or the owner's ports which can still belong to another reader.
	_blocked = "expired_flight"
	fields.close()
	support = Callable()
	_layer = Callable()
	_request_round = Callable()
	_measure = Callable()
	_equipment = Callable()
	_channel = null
	_content = {}
	_flight = {}
	_portions = {}
	_proof = []
	_planned = {}
	_batch = {}
	_debt = -1
	for work in [_moving,_prepared,_receiving,_new,_following,_delayed,_uncollected,_delegated,_samples,_instruments]:
		work.clear()

static func _delegation_key(parent: Dictionary) -> String:
	return JSON.stringify([parent.source,parent.slot,parent.label,parent.generation])

# Loss on division applies at the confirmed contact. A sub-clock tail
# begins there, not at the extrapolated end of the sweep.
static func _passive(branch: Dictionary,rule: Dictionary) -> void:
	if not branch.has("seed") or branch.get("control",{}).get("lost",false): return
	var at: int = branch.cursor
	if branch.has("tail"):
		var tail: Dictionary = branch.tail
		var remaining: float = maxf(0.0,Motion.sample(branch,at).range)+Motion.distance(tail.velocity,branch.acceleration,tail.seconds)
		branch.merge({"point":tail.point,"at":at,"velocity":tail.velocity,"range":remaining},true)
	Motion.steer(branch,rule,{"lost":true,"at":at,"usable":at,"until":at})
	if branch.has("tail"):
		if branch.end<=at: branch.erase("tail")
		else:
			var dt: float = branch.tail.seconds
			var v: Vector3 = branch.velocity
			var a: Vector3 = branch.acceleration
			branch.point += (v+a*(0.5*dt))*dt
			branch.range -= Motion.distance(v,a,dt)
			branch.velocity += a*dt

# H3 owns position and direction inside. The branch projection advances
# only paid inputs and changes of law. No fresh onboard observation.
func _cabin(owner: Dictionary,cut: Dictionary,fragmented: bool) -> Dictionary:
	if owner.is_empty() or owner.at>cut.at: return {"error":"missing_vehicle_flight"}
	var branch: Dictionary = owner.branch.duplicate(true)
	var rule: Dictionary = _content.profiles[branch.profile]
	branch.erase("tail")
	Motion.advance(branch,rule,cut.at)
	if fragmented: _passive(branch,rule)
	var edge: int = owner.hard
	if branch.has("seed") and not branch.get("control",{}).get("lost",false):
		if rule.support.source=="device":
			var window: Dictionary = support.call(branch.seed.source,branch.seed.slot,cut)
			if window.has("error"): return window
			var input: Dictionary = window.reading
			if not input.is_empty() and input!=branch.get("control") and input!=branch.get("incoming"):
				Motion.steer(branch,rule,input)
			if not branch.get("control",{}).get("lost",false): edge = mini(edge,window.edge)
		if branch.has("expiry"): _passive(branch,rule)
	edge = mini(edge,branch.end)
	if branch.phase<rule.get("segments",[]).size(): edge = mini(edge,branch.origin+rule.segments[branch.phase].at)
	if branch.has("guidance_end"): edge = mini(edge,branch.guidance_end)
	if branch.has("incoming"): edge = mini(edge,branch.incoming.usable)
	return {"halt":branch.end<=cut.at or owner.hard<=cut.at,"edge":edge,"branch":branch}

func _conditions(parent: Dictionary,cut: Dictionary,fragmented: bool) -> Dictionary:
	var owner: Dictionary = _delegated.get(_delegation_key(parent),{})
	var result := _cabin(owner,cut,fragmented)
	if result.has("error"): return result
	# Cache only the projection of this same cut for a confirmed return.
	# A later support change must not invalidate a completed exit.
	owner.projection = result.branch
	return {"edge":result.edge,"halt":result.halt}

# E2 already limits the request to the current slot's projected edge.
func _renew(parent: Dictionary, at: int, needed: int) -> int:
	var owner: Dictionary = _delegated.get(_delegation_key(parent),{})
	if owner.is_empty() or at<owner.at or at>=owner.hard: return -1
	return mini(needed,owner.hard)

func _has_delegation(parent: Dictionary) -> bool:
	var owner: Dictionary = _delegated.get(_delegation_key(parent),{})
	return not owner.is_empty() and owner.hard==parent.hard and owner.branch.profile==parent.profile

func delegations_match(expected: Dictionary) -> bool:
	if expected.size()!=_delegated.size(): return false
	for token in expected:
		var parent: Dictionary = expected[token]
		if _delegation_key(parent)!=token or not _has_delegation(parent): return false
		var owner: Dictionary = _delegated[token]
		if owner.branch.source!=parent.source or owner.branch.slot!=parent.slot or owner.label!=parent.label: return false
	return true

func _update_cabins(cut: Dictionary) -> String:
	for owner in _delegated.values():
		var result := _cabin(owner,cut,owner.get("fragmented",false))
		if result.has("error"): return result.error
		owner.branch = result.branch
		owner.erase("projection")
		if result.edge<owner.edge or result.halt: _request_round.call(true)
		owner.edge = result.edge
	return ""

func _outside(cut: Dictionary) -> String:
	while true:
		var page: Dictionary = _portions.assigned.call(_assignments,64)
		if page.status!="ok": return page.status
		if page.items.is_empty(): break
		for item in page.items:
			var exit: Dictionary = item.contact
			if exit.get("version")!=2 or exit.at!=cut.at or item.at!=cut.at: return "expired_vehicle_exit"
			var lot: Dictionary = _portions.available.call(item.source,item.slot)
			var token := _delegation_key(exit.parent)
			var owner: Dictionary = _delegated.get(token,{})
			if owner.is_empty() or lot.is_empty() or lot.claimed or lot.origin!=exit.point: return "unconfirmed_vehicle_exit"
			var branch: Dictionary = owner.get("projection",{}).duplicate(true)
			if branch.get("cursor")!=cut.at or branch.profile!=exit.profile or exit.speed<=0 or owner.hard!=exit.hard or branch.end!=exit.lifetime: return "unrelated_vehicle_motion"
			var distance: float = (cut.at-owner.at)*0.000001*owner.speed
			var remaining: float = owner.range-distance
			var rule: Dictionary = _content.profiles[branch.profile]
			if remaining<=0 or branch.end<=cut.at: return "expired_vehicle_motion"
			branch.merge({"source":item.source,"slot":item.slot,"point":exit.point,"at":cut.at,"cursor":cut.at,
				"amount":lot.amount,"velocity":exit.direction*exit.speed,"end":exit.lifetime,"range":remaining,"inside":{}},true)
			branch.erase("amendment")
			branch.erase("tail")
			for face in exit.continuous: branch.inside[face] = true
			if branch.has("scan") and branch.scan<=cut.at:
				branch.scan += ((cut.at-branch.scan)/rule.sensor.period+1)*rule.sensor.period
			_new[key(item.source,item.slot)] = branch
			_assignments += 1
	for token in _delegated.keys():
		var owner: Dictionary = _delegated[token]
		var progress: Dictionary = _portions.progress.call(owner.branch.source,owner.branch.slot,owner.label)
		if progress.get("fragmented",false): owner.fragmented = true
		if progress.status=="accepted" and progress.awaiting==0:
			if progress.has("external_stop") and owner.has("carrier"):
				fields.resolve(key(owner.branch.source,owner.branch.slot),owner)
				owner.erase("carrier")
			if progress.in_transit==0: _delegated.erase(token)
	return ""


# Only G3 has this port. The sensor receives no track identifier or
# future positions. Processing order cannot disclose an emitter.
func contours(cut: Dictionary,own: String) -> Dictionary:
	if not _exposed(cut): return {"waiting":true}
	var tracks := []
	for id in _moving:
		var branch: Dictionary = _moving[id]
		if branch.cursor!=cut.at: return {"error":"incomplete_sweep"}
		var point := Motion.sample(branch,cut.at)
		var record := {"id":id,"signal":branch.signal,"point":point.point,"velocity":point.velocity,"profile":branch.profile}
		if own=="":
			tracks.append(record)
		elif own==id:
			if not branch.has("scan") or branch.scan!=cut.at: return {"error":"not_measuring"}
			record.seed = branch.seed.duplicate(true)
			record.seed.sequence = _instruments.get(branch.line,0)
			record.signal_lock = branch.get("signal_lock","")
			return record
	return {"tracks":tracks} if own=="" else {}

func _guidance(cut: Dictionary) -> Dictionary:
	if not _samples.is_empty():
		var issue := _read_samples()
		if issue=="unconfirmed_observation": return {"groups":_samples.keys(),"again":true}
		if issue!="": return {"error":issue}
	if not _exposed(cut): return {}
	var issue_cabin := _update_cabins(cut)
	if issue_cabin!="": return {"error":issue_cabin}
	var selected := _moving.keys()
	selected.sort_custom(func(a,b):return _moving[a].order<_moving[b].order)
	var reserved := {}
	var ready := {}
	for id in selected:
		var branch: Dictionary = _moving[id]
		if not branch.has("seed") or branch.get("control",{}).get("lost",false): continue
		var rule: Dictionary = _content.profiles[branch.profile]
		var reading: Dictionary
		if rule.support.source=="device":
			var window: Dictionary = support.call(branch.seed.source,branch.seed.slot,cut)
			if window.has("error"): return window
			reading = window.reading
			if reading.is_empty() or reading==branch.get("incoming") or reading==branch.get("control"): continue
		else:
			if branch.get("scan",-1)!=cut.at: continue
			if reserved.has(branch.line): continue
			reading = _flight.observe.call(cut,branch.source,branch.slot)
			if reading.has("error"): return reading
			if reading.has("handle"):
				reserved[branch.line] = true
				_samples[reading.handle] = id
				continue
		ready[id] = reading
	# Keep the entire sample batch on one immutable set of contours.
	if not _samples.is_empty(): return {"groups":_samples.keys(),"again":true}
	for id in ready:
		var issue := _adopt(id,ready[id])
		if issue!="": return {"error":issue}
	for id in _moving.keys():
		var branch: Dictionary = _moving[id]
		if not branch.has("expiry"): continue
		var lost := {"lost":true,"at":branch.expiry,"usable":branch.cursor,"until":branch.cursor}
		var issue := _adopt(id,lost)
		if issue!="": return {"error":issue}
	return {}

func _read_samples() -> String:
	var pending := false
	for handle in _samples.keys():
		var reading: Dictionary = _flight.reading.call(handle)
		if reading.is_empty():
			pending = true
			continue
		var id: String = _samples[handle]
		var branch: Dictionary = _moving[id]
		_instruments[branch.line] = _instruments.get(branch.line,0)+1
		branch.scan += _content.profiles[branch.profile].sensor.period
		_samples.erase(handle)
		var issue := _adopt(id,reading)
		if issue!="": return issue
	return "unconfirmed_observation" if pending else ""

func _adopt(id: String,reading: Dictionary) -> String:
	var branch: Dictionary = _moving[id]
	var rule: Dictionary = _content.profiles[branch.profile]
	Motion.steer(branch,rule,reading)
	if branch.end<=branch.cursor:
		var ticket: Dictionary = _channel.result(id)
		if ticket.generation!=branch.generation or _channel.cancel(ticket)!="cancelled": return "obsolete_end"
		_moving.erase(id)
		branch.held = true
		_new[id] = branch
		_debt = branch.cursor
		_request_round.call(true)
		return ""
	return _schedule(id,branch,branch.generation)

# Measurement is a later consumer of the same physical cut. It can only
# act after all owners, including same-cut successors, have settled.
func _exposed(cut: Dictionary) -> bool:
	return _channel!=null and _debt<0 and _new.is_empty() and _receiving.is_empty() and _following.is_empty() and _batch.is_empty() and _layer.call(cut,"sample")=="ready"

func instrument_phase():
	return Instruments.new(self)

class Instruments:
	var _source: WeakRef
	func _init(source) -> void:
		_source = weakref(source)
	func next_at() -> int:
		var due := -1
		var owner = _source.get_ref()
		if owner==null: return -1
		for branch in owner._moving.values():
			for field in ["scan","expiry"]:
				if branch.has(field) and (due<0 or branch[field]<due): due = branch[field]
		return due
	func collect_due(cut: Dictionary) -> Dictionary:
		var owner = _source.get_ref()
		return owner._guidance(cut) if owner!=null and owner._exposed(cut) else {}
	func applied(results: Dictionary) -> String:
		var owner = _source.get_ref()
		return owner._read_samples() if owner!=null and owner._channel!=null else "expired_flight"

# A reservation is recovered by its own owner and generation. No worker,
# candidate prediction or capability from the previous instance crosses S4.
func capture() -> Dictionary:
	var delegated := _delegated.duplicate(true)
	for row in delegated.values(): row.erase("projection")
	return {"version":1,"revision":_content.revision,"through":_through,"assignments":_assignments,
		"moving":_moving.duplicate(true),"delayed":_delayed.duplicate(true),"delegated":delegated,
		"instruments":_instruments.duplicate()}

var _legacy_origin := false

func restore(data: Dictionary) -> bool:
	if not data.get("through") is int or not _flight.recover.call(data.through): return false
	_through = data.through
	if data.get("absent",false):
		_legacy_origin = true
		return data.size()==2
	if data.get("version")!=1 or data.get("revision")!=_content.revision or not data.get("assignments") is int: return false
	for field in ["moving","delayed","delegated","instruments"]:
		if not data.get(field) is Dictionary: return false
	_assignments = data.assignments
	_moving = data.moving.duplicate(true)
	_delayed = data.delayed.duplicate(true)
	_delegated = data.delegated.duplicate(true)
	_instruments = data.instruments.duplicate()
	for counter in _instruments.values():
		if not counter is int or counter<0: return false
	for owner in _delegated.values():
		if not owner is Dictionary or owner.has("projection") or not owner.get("branch") is Dictionary: return false
	return true

func before_end() -> String:
	if _blocked!="": return _blocked
	if _debt>=0 or not fields.drained(): return "unsettled_effects"
	for pending in [_samples,_prepared,_receiving,_new,_batch,_following,_uncollected]:
		if not pending.is_empty(): return "unsettled_flight"
	return ""

func matches(balance: Dictionary,cut: Dictionary) -> bool:
	if _instruments!=balance.instruments or _through>cut.seq or _through<balance.last or _assignments!=balance.assignments: return false
	if balance.prior!=_legacy_origin or (_legacy_origin and not balance.releases.is_empty()): return false
	var tickets: Dictionary = _channel.pending_work()
	if _moving.size()!=tickets.size() or balance.open.size()!=_moving.size()+_delayed.size(): return false
	for id in balance.open:
		var reserved := _moving.has(id)
		if reserved==_delayed.has(id): return false
		var branch: Dictionary = _moving[id] if reserved else _delayed[id]
		var lot: Dictionary = balance.open[id]
		if not branch.get("source") is Array or not branch.get("slot") is String or key(branch.source,branch.slot)!=id: return false
		if branch.get("amount")!=lot.amount or not _content.profiles.has(branch.get("profile")): return false
		if lot.profile!="" and branch.profile!=lot.profile: return false
		if branch.end>lot.until or branch.cursor>=branch.end or branch.cursor<lot.at: return false
		if not reserved:
			if branch.cursor!=lot.scheduled or branch.cursor<=cut.at or branch.point!=lot.origin: return false
			continue
		if lot.scheduled>cut.at or branch.cursor!=cut.at or branch.get("order")!=lot.order: return false
		var ticket: Dictionary = tickets.get(id,{})
		if ticket.get("generation")!=branch.get("generation") or ticket.get("start")!=cut.at or ticket.data!=_payload(branch): return false
		if not ticket.continuous or ticket.due<=cut.at or ticket.due!=Motion.until_change(branch,_content.profiles[branch.profile]): return false
	_legacy_origin = false
	return true

func history(source: Dictionary) -> Dictionary:
	var events: Array = source.events.duplicate(true)
	for id in _moving:
		var branch: Dictionary = _moving[id]
		events.append({"stage":"cutoff","at":source.point.at,"source":branch.source.duplicate(),"slot":branch.slot,"state":"flight"})
	for id in _delayed:
		var branch: Dictionary = _delayed[id]
		events.append({"stage":"cutoff","at":source.point.at,"source":branch.source.duplicate(),"slot":branch.slot,"state":"scheduled"})
	for owner in _delegated.values():
		events.append({"stage":"cutoff","at":source.point.at,"source":owner.branch.source.duplicate(),"slot":owner.branch.slot,"state":"cabin","label":owner.label})
	return {"status":"recorded","version":1,"revision":_content.revision,"at":source.point.at,"events":events}
