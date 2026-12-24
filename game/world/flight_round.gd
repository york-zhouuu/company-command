extends RefCounted
## Only E2 holds both physical evidence and the publication authority.
## The work set is transient and cannot escape a publication boundary.
const SignalPath = preload("../spatial/signal_path.gd")
var onboard: Callable
var _observations := {}
var _world: WeakRef
var _split
var _verify: Callable
var _resolve: Callable
var _tickets := {}
var _answers := {}
var _pending := {}
var _proof := []
var _instant := false
var _offers := {}
var _opening := {}

# X4 carries opaque identities. No partition port, grant or mutable
# proposal crosses into H5, even for an immediate arrival.
func publishing(groups: Array) -> bool:
	return groups.any(func(handle):return _observations.has(handle)) or not _offers.is_empty() and groups.any(func(handle): return _offers.has(handle))

func immediate_batch(groups: Array) -> bool:
	return _instant and not _offers.is_empty() and groups.all(func(group):return group in _offers.values())

func publish(groups: Array, publication) -> Dictionary:
	var result := {}
	if groups.any(func(handle):return _observations.has(handle)):
		if groups.any(func(handle):return not _observations.has(handle)): return {}
		var staged := groups.map(func(handle):return _observations[handle])
		var confirmed: Dictionary = publication.settle(staged)
		for handle in groups:
			var part = _observations[handle]
			var reply: Dictionary = confirmed.get(part,{})
			if reply.get("status")=="applied":
				result[handle] = {"status":"applied","effect":reply.effect.duplicate()}
			else: result[handle] = reply
		return result
	if groups.size()!=_offers.size() or groups.any(func(handle):return not _offers.has(handle)):
		for handle in groups: result[handle] = {"status":"incomplete_flight"}
		return result
	var receipts: Dictionary = publication.settle(_offers.values())
	for handle in _offers:
		var answer: Dictionary = receipts.get(_offers[handle],{})
		if answer.get("status")!="applied":
			result[handle] = {"status":answer.get("status","missing_publication")}
			continue
		var row: Dictionary = _world.get_ref().result(_offers[handle].key)
		if row.get("result",{}).get("ref")!=answer.effect:
			result[handle] = {"status":"unconfirmed_publication"}
			continue
		result[handle] = {"status":"applied"}
	if result.values().all(func(r):return r.status=="applied"):
		accept(_offers.values(),receipts)
		_offers.clear()
	return result

func _init(world, portions, verify: Callable) -> void:
	_world = weakref(world)
	_split = portions
	_verify = verify

func bind(resolver: Callable) -> bool:
	var world = _world.get_ref()
	if world==null or world.running or _resolve.is_valid() or not resolver.is_valid(): return false
	_resolve = resolver
	return true

func prepare(ticket: Dictionary, proof: Array) -> String:
	var world = _world.get_ref()
	if world==null or not world.running or not _resolve.is_valid(): return "expired_span"
	if proof.size()!=5 or proof[0]!=world.run or proof[3]!=world.now or ticket.start!=proof[2]: return "wrong_interval"
	if not _proof.is_empty() and proof!=_proof: return "different_interval"
	var lot: Dictionary = _split.available(ticket.data.source,ticket.data.slot,"H5")
	if lot.is_empty() or lot.claimed or lot.until<world.now: return "invalid_origin"
	var id := JSON.stringify([ticket.data.source,ticket.data.slot])
	if id!=ticket.id or ticket.owner!="H5": return "unrelated_flight"
	if _tickets.has(id): return "duplicate_flight_ticket"
	if not _instant and ticket.get("revision")!=1: return "invalid_initial_prediction"
	_proof = proof.duplicate()
	_tickets[id] = ticket.duplicate(true)
	return ""

func active() -> bool:
	return not _instant and not _tickets.is_empty()

func immediate(cut: Dictionary, proof: Array, sources: Dictionary) -> Dictionary:
	var world = _world.get_ref()
	if world==null or world.cursor()!=cut or active() or not _answers.is_empty(): return {"error":"busy_flight"}
	_instant = true
	_tickets.clear()
	_proof.clear()
	for key in sources:
		var ticket: Dictionary = sources[key]
		if ticket.generation<1 or ticket.id!=key: return {"error":"unexpected_origin"}
		var issue := prepare(ticket,proof)
		if issue!="": return {"error":issue}
	var value := resolve(cut,{})
	if value.has("error"): return value
	_opening = cut.duplicate()
	_offers.clear()
	for group in value.groups: _offers[RefCounted.new()] = group
	if _offers.is_empty(): accept([], {})
	return {"groups":_offers.keys()}

func receive(cut: Dictionary, releases) -> bool:
	if not _offers.is_empty() or _instant or cut!=_opening or not _answers.is_empty(): return false
	if not releases.receive(cut): return false
	_opening.clear()
	return true

func resolve(cut: Dictionary, paths: Dictionary) -> Dictionary:
	_pending.clear()
	var measured: Dictionary = _verify.call(_proof,cut,paths)
	if measured.has("error"): return measured
	if measured.tracks.size()!=_tickets.size(): return {"error":"missing_flight_ticket"}
	var candidates := {}
	if not _instant:
		for id in _tickets:
			var ticket: Dictionary = _tickets[id]
			if ticket.prediction!=measured.planned.get(id,{}): return {"error":"different_prediction"}
			candidates[id] = {"prediction":ticket.prediction,"revision":ticket.revision}
	measured.candidates = candidates
	var response: Dictionary = _resolve.call(measured.duplicate(true))
	if response.has("error"): return response
	var choices: Dictionary = response.choices
	var conflict := _links(choices,measured)
	if conflict!="": return {"error":conflict}
	for id in response.amendments:
		var before: Dictionary = candidates.get(id,{})
		var update: Dictionary = response.amendments[id]
		if before.get("revision")!=update.previous or update.replacement!=measured.hits.get(id,{}) or update.replacement==before.prediction:
			return {"error":"obsolete_prediction"}
		before.prediction = update.replacement
		before.revision += 1
	var requests := {}
	for key in _tickets:
		if not measured.tracks.has(key): return {"error":"unexpected_flight_ticket"}
		var ticket: Dictionary = _tickets[key]
		var track: Dictionary = measured.tracks[key]
		var hit: Dictionary = measured.hits.get(key,{})
		if not _instant and candidates[key].prediction!=hit: return {"error":"stale_prediction"}
		var answer := {"revision":candidates.get(key,{}).get("revision",1),"status":"clear","generation":ticket.generation,"at":cut.at,"proof":_proof.duplicate()}
		if not hit.is_empty(): answer.hit = hit.duplicate(true)
		if choices.has(key):
			var division: Dictionary = choices[key]
			if (hit.is_empty() or hit.leaving) and not track.terminal and not division.has("encounter"):
				return {"error":"unmeasured_disposition"}
			var issue := _evidence(division,hit,track)
			if issue!="": return {"error":issue}
			requests[key] = {"source":ticket.data.source,"slot":ticket.data.slot,"generation":ticket.generation,
				"division":division,"evidence":hit,"revision":answer.revision,"profile":track.profile,"amendment":ticket.data.get("amendment",{})}
			answer.status = "resolved"
		elif (track.terminal and not hit.has("hold")) or (not hit.is_empty() and not hit.leaving):
			return {"error":"unresolved_contact"}
		_pending[key] = answer
	# Only a side which really spent its share can contribute its own
	# collision signature. A geometrical crossing by itself emits nothing.
	var terminal := {}
	for pair in measured.crossings:
		for id in [pair.a,pair.b]:
			var peer: String = pair.b if id==pair.a else pair.a
			var link: Dictionary = choices.get(id,{}).get("meetings",{}).get(peer,{})
			if link.get("limit",0.0)<=0: continue
			var track: Dictionary = measured.tracks[id]
			var dt: float = pair.first if id==pair.a else pair.second
			if response.exhausted.has(id): terminal[id] = dt
			if track.encounter_signals.is_empty(): continue
			var point: Vector3 = track.point+(track.velocity+0.5*dt*track.acceleration)*dt
			requests[id].get_or_add("flashes",[]).append({"at":point,"signals":track.encounter_signals})
	for id in requests:
		var track: Dictionary = measured.tracks[id]
		var hit: Dictionary = requests[id].evidence
		if terminal.has(id):
			var dt: float = terminal[id]
			requests[id].point = track.point+(track.velocity+0.5*dt*track.acceleration)*dt
		elif not hit.get("regions",{}).is_empty():
			# All accepted faces share the same time, independent of traversal.
			requests[id].point = hit.point if hit.regions.size()==1 else hit.center
		else:
			requests[id].point = track.end
	var batch: Dictionary = {"groups":[]} if requests.is_empty() else _split.compose_flight(requests,cut)
	if batch.has("error") or _instant: return batch
	# Only the verified positive-time prefix can emit. Instant re-contact,
	# sub-tick tails and predicted future trajectories earn no extra time.
	for key in measured.tracks:
		var track: Dictionary = measured.tracks[key]
		if track.signals.is_empty(): continue
		var curve := SignalPath.measured(track,measured.from,measured.hits.get(key,{}))
		if terminal.has(key): curve.seconds = minf(curve.seconds,terminal[key])
		var signal_group := _passage(_tickets[key].data,track,measured.from,cut,curve)
		if signal_group.has("error"): return signal_group
		if signal_group.has("part"): batch.groups.append(signal_group.part)
	return batch

func _passage(data: Dictionary,track: Dictionary,start: Dictionary,cut: Dictionary,curve: Dictionary) -> Dictionary:
	if cut.at<=start.at or curve.seconds<=0.0: return {}
	var world = _world.get_ref()
	var lot: Dictionary = world.entitlement(data.source,data.slot,"H5")
	if lot.is_empty(): return {"error":"expired_signal_origin"}
	var port = world.partition_access(_split,"H5",[lot.subject],cut.at)
	if port==null: return {"error":"missing_signal_permission"}
	var key := SignalPath.passage_key(data.source,data.slot,start)
	var part = port.begin(key,lot.subject,"passage",cut)
	part.derive(data.source)
	curve.basis = preload("point.gd").saved(start)
	part.record = {"parent":data.source,"slot":data.slot,"passage":curve.basis}
	var first: int = start.at+1
	for sense in track.signals:
		var profile: Dictionary = track.signals[sense]
		part.stimulate(key+"/"+sense,sense,SignalPath.position(curve,first),profile.radius,profile.data,first,cut.at)
		var pulse: Dictionary = part.pulses.back()
		pulse.motion = curve
		pulse.flow = JSON.stringify([track.trace,sense]).sha256_text()
	return {"part":part}

# Only measured pairs can share an E2 commit. A terminal or arrived
# branch cannot use the same energy a second time to resume.
static func _links(choices: Dictionary, measured: Dictionary) -> String:
	var evidence := {}
	for pair in measured.crossings:
		evidence.get_or_add(pair.a,{})[pair.b] = pair
		evidence.get_or_add(pair.b,{})[pair.a] = pair
	for id in choices:
		var division: Dictionary = choices[id]
		var track: Dictionary = measured.tracks[id]
		var links: Dictionary = division.get("meetings",{})
		if division.has("encounter")!=(not links.is_empty()): return "incomplete_encounter"
		if division.has("resume"):
			var contact: Dictionary = measured.hits.get(id,{})
			if not division.has("encounter") or (track.terminal and not contact.has("hold")) or division.resume.point!=contact.get("hold",track.end) or division.resume.inside!=track.inside or not contact.get("regions",{}).is_empty():
				return "invalid_meeting_exit"
		for peer in links:
			var other: Dictionary = choices.get(peer,{})
			var witness: Dictionary = evidence.get(id,{}).get(peer,{})
			var link: Dictionary = links[peer]
			if witness.is_empty() or other.get("encounter")!=division.encounter or other.get("meetings",{}).get(id,{}).get("at")!=witness.seconds:
				return "unpaired_meeting"
			if link.at!=witness.seconds or link.line!=measured.tracks[peer].line: return "unconfirmed_meeting"
			var time: float = witness.first if id==witness.a else witness.second
			var arrival: Dictionary = measured.hits.get(id,{})
			if not arrival.get("regions",{}).is_empty() and (arrival.seconds<time or (time>=arrival.get("earliest",arrival.seconds) and link.limit>0)):
				return "late_interception"
	return ""

static func _evidence(division: Dictionary, hit: Dictionary, track: Dictionary) -> String:
	var used := {}
	for route in ["shares","pass"]:
		for item in division.get(route,{}).values():
			var measure: Dictionary = item.basis if route=="shares" else item.contact
			var face: String = measure.get("face","")
			var region: Dictionary = hit.get("regions",{}).get(face,{})
			if region.get("owner")!=item.to or used.has(face): return "unmeasured_contact"
			used[face] = true
			if route=="shares" and (item.subject!=region.subject or item.zone!=region.zone): return "unmeasured_share"
			if route=="pass":
				if measure.get("version")!=2 or measure.normal!=region.direction or measure.get("surface_normal")!=region.normal:
					return "unconfirmed_incidence"
				if measure.get("profile")!=track.profile or measure.window>measure.hard or measure.window<region.at: return "invalid_vehicle_window"
			elif measure.normal!=region.normal: return "unmeasured_normal"
			elif measure.has("exit") and ((track.terminal and not region.has("tail")) or measure.exit!=region.center): return "unmeasured_resumption"
			elif item.to=="E5" and measure.get("worn")!=region.worn: return "unmeasured_wearer"
			for field in ["subject","point","direction","speed","frame","zone","seconds"]:
				if measure.get(field)!=region[field]: return "unmeasured_"+field
			if measure.get("error")!=region.uncertainty: return "unmeasured_precision"
	for face in division.get("structures",{}):
		var structure: Dictionary = division.structures[face]
		var region: Dictionary = hit.get("regions",{}).get(face,{})
		if region.get("owner")!="H2" or region.subject!=structure.target or structure.segment!=region.material or used.has(face):
			return "unmeasured_structure"
		for child in structure.conditional.values():
			if child.face!=face or child.point!=region.point: return "unmeasured_material_successor"
	for child in division.get("children",{}).values():
		var parent: Dictionary = hit.get("regions",{}).get(child.face,{})
		if parent.get("point")!=child.point: return "unmeasured_successor"
	return ""

func materialize(changes: Dictionary, joint: Dictionary) -> String:
	return _split.materialize(changes,joint)

func accept(groups: Array, results: Dictionary) -> void:
	for group in groups:
		var reply: Dictionary = results.get(group,{})
		if reply.get("status")!="applied": return
	for group in groups:
		if group.record.has("passage"): continue
		var issued: Dictionary = _split.complete_flight(group,results[group])
		for key in issued: _pending[key].merge(issued[key])
	_instant = false
	_answers.merge(_pending)
	_pending.clear()
	_tickets.clear()
	_proof.clear()

func result(ticket: Dictionary, proof: Array) -> Dictionary:
	var answer: Dictionary = _answers.get(ticket.id,{})
	if answer.get("generation")!=ticket.generation or answer.get("proof")!=proof: return {"status":"pending"}
	return answer.duplicate(true)

func acknowledge(ticket: Dictionary, proof: Array) -> bool:
	if result(ticket,proof).status=="pending": return false
	if _answers[ticket.id].status=="clear": _split.departed(ticket.id,_answers[ticket.id].at)
	_answers.erase(ticket.id)
	return true

func closed_layer(at: int, role: String, stage: String) -> bool:
	return _tickets.is_empty() and _answers.is_empty() and _split.layer_ready(at,role,stage)

func close() -> void:
	onboard = Callable()
	_observations.clear()
	_split = null
	_tickets.clear()
	_answers.clear()
	_pending.clear()
	_verify = Callable()
	_resolve = Callable()

# The only data returned before publication is an opaque claim. Multiple
# residual branches share their original, finite instrument entitlement.
func observe(cut: Dictionary,source: Array,slot: String) -> Dictionary:
	var world = _world.get_ref()
	if world==null or not world.running or cut!=world.cursor(): return {"error":"expired_probe"}
	var lot: Dictionary = _split.available(source,slot,"H5")
	if lot.is_empty() or lot.claimed or lot.has("fragment"): return {"error":"missing_sensor_entitlement"}
	var id := JSON.stringify([source,slot])
	var result: Dictionary = onboard.call(cut,id)
	if result.has("error"): return result
	var seed: Dictionary = result.seed
	var origin: Dictionary = world.entitlement(seed.source,seed.slot,"H5")
	if origin.get("profile")!=seed.profile or origin.get("until",0)<cut.at: return {"error":"missing_sensor_origin"}
	var budget: int = origin.get("credits",0)
	var n: int = seed.sequence
	if n>=budget: return {"lost":true,"at":cut.at,"usable":cut.at,"until":cut.at}
	var token := JSON.stringify(["sensing",seed.source,seed.slot])
	var port = world.partition_access(_split,"H5",[origin.subject],cut.at)
	if port==null: return {"error":"missing_detector_permission"}
	var part = port.begin(token,origin.subject,"sample",cut,str(n))
	if n>0 and world.result(JSON.stringify([token,origin.subject,"sample",str(n-1)])).is_empty(): return {"error":"missing_prior_sample"}
	if not world.result(part.key).is_empty(): return {"error":"repeated_probe"}
	for claim in _observations.values():
		if claim.key==part.key: return {"error":"unsettled_probe"}
	var observation: Dictionary = onboard.call(cut,id,seed)
	if observation.has("error"): return observation
	part.derive(seed.source)
	part.record = {"sampling":n,"carrier":id,"parent":seed.source,"slot":seed.slot,"reading":observation}
	var handle := RefCounted.new()
	_observations[handle] = part
	return {"handle":handle}

func reading(handle) -> Dictionary:
	var part = _observations.get(handle)
	var world = _world.get_ref()
	if world==null or part==null: return {}
	var receipt: Dictionary = world.result(part.key)
	if receipt.is_empty(): return {}
	var record: Dictionary = part.record.reading.duplicate(true)
	record.receipt = receipt.result.ref.duplicate()
	_observations.erase(handle)
	return record
