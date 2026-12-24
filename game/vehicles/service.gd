extends RefCounted
const Fixed = preload("structure.gd")
const Local = preload("contact.gd")
const Exposure = preload("environment.gd")
const Catalog = preload("../resources/vehicle_catalog.gd")
const Scene = preload("../spatial/vehicle_contact.gd")
var _ledger = preload("continuity.gd").new()
var _models := {}
var _facts
var _authority
var _ports := {}
var layer: Callable
var _waiting_for_origins := -1
var _station: Callable
var _capacity: Callable
var _material := {}
var _deadline := -1
var _crossings := {}
var _edge := -1
var _returns := {}
var _awaiting := {}
var _travel := {}
var _preparing := {}
var _member := {}
var _active := false
var _work = preload("intervention.gd").new()
var _intake = preload("intake.gd").new()

func deploy(content: Dictionary,targets: Dictionary,address: Dictionary,store,saved: Dictionary) -> String:
	var kit: Dictionary = content.get("modules",{}).get("G6",{})
	_models = kit.get("vehicles",{}).duplicate(true)
	var issue := Catalog.freeze(_models,kit.get("sensory",{}).get("materials",{}),kit.get("medical",{}).get("bodies",{}),content.get("equipment",{}))
	if issue!="": return issue
	var problem: String = _ledger.deploy(content,address,store,saved,_models)
	if problem!="": return problem
	if not saved.is_empty() and _ledger.opening.get("targets",{})!=targets.bindings:
		if targets.migrated or _ledger.opening.has("targets"): return "ambiguous_prior_objective"
	if saved.is_empty() and not targets.bindings.is_empty(): _ledger.opening.targets = targets.bindings.duplicate(true)
	problem = Catalog.objectives(targets.bindings,_ledger.roots,_models)
	if problem!="": return problem
	for root in _ledger.roots:
		_member[root] = root
		for k in _models[_ledger.roots[root]].parts: _member[Fixed.identity(root,k)] = root
	return ""

func component_hosts() -> Dictionary:
	var result := _member.duplicate()
	for root in _ledger.roots: result.erase(root)
	return result

func falling_profiles() -> Dictionary:
	var out := {}
	for root in _ledger.roots:
		var spec: Dictionary = _models[_ledger.roots[root]]
		out[root] = {"vehicle":true,"transmit":spec.get("transmit",0.0),"gravity":spec.gravity,"tolerance":spec.tolerance}
	return out

func install(facts,queue,ports: Dictionary,dependencies: Dictionary) -> String:
	_facts = facts
	_ports = ports
	_authority = dependencies.authority
	_capacity = dependencies.capacity
	_station = dependencies.station
	_material = dependencies.material
	if not _intake.install(facts,_models,dependencies.profiles,dependencies.field): return "missing_vehicle_intake"
	_work.install(_models,_facts,dependencies)
	for id in _ledger.ids:
		var initial: Dictionary = facts.read(id,["kind","hull","placement"],{"run":facts.cursor().run,"seq":1,"at":0}).get("facts",{})
		var seed: Dictionary = _ledger.opening.rows[id]
		if seed.hull!=initial.get("hull") or seed.placement!=initial.get("placement"): return "opening/"+id
	if not _ledger.roots.is_empty(): _deadline = facts.cursor().at
	queue.bound_interval(bound_interval)
	queue.before_reception(self)
	queue.before_observation(self)
	_active = true
	return ""

func fieldwork() -> Dictionary:
	return _work.port()

func options(known: Dictionary) -> Array:
	return Catalog.options(_models,known) if _active else []

func requirements(root: String,operation: String,cut: Dictionary) -> Dictionary:
	if not _active or cut!=_facts.cursor(): return {"status":"obsolete"}
	if not _ledger.roots.has(root): return {"status":"forbidden"}
	var data: Dictionary = _facts.read(root,["hull"],cut).get("facts",{}).get("hull",{})
	if not data.get("uses",{}).has(operation): return {"status":"unsupported"}
	return {"status":"ok","conditions":data.uses[operation].duplicate(true),"revision":data.revision,"point":cut.duplicate()}

func constraints(actor: String) -> Dictionary:
	var out := []
	var trapped := false
	if not _active: return {"error":"inactive_vehicle_constraints"}
	var host: String = _authority.seat(actor)
	if _member.has(host):
		var seat: Dictionary = _facts.read(host,["hull"]).get("facts",{}).get("hull",{})
		trapped = seat.get("trapped",false)
		if trapped: out.append_array([Vector3.LEFT,Vector3.RIGHT,Vector3.UP,Vector3.DOWN,Vector3.FORWARD,Vector3.BACK])
	for root in _ledger.roots:
		var state: Dictionary = _facts.read(root,["hull"]).get("facts",{}).get("hull",{})
		for hit in state.get("loads",{}).values():
			# Pressure travels away from its source. E3 needs the direction
			# of further intrusion, as for direct H2 contacts.
			if hit.subject==actor and hit.medium=="pressure": out.append(-hit.normal)
	return {"normals":out,"trapped":trapped}

func bound_interval(cut: Dictionary,through: int) -> Dictionary:
	_crossings.clear()
	_edge = -1
	var edge := through
	for root in _ledger.roots:
		var tracks: Array = _travel.get(root,[])
		var state: Dictionary = _facts.read(root,["hull"],cut).get("facts",{}).get("hull",{})
		if state.is_empty():
			if tracks.is_empty() and _facts.read(root,[],cut).status=="retired": continue
			return {"error":"missing_hull"}
		if tracks.is_empty() and state.sources.is_empty() and state.pressure.is_empty(): continue
		var span: Dictionary = _authority.measure(root,cut,through,tracks)
		if span.has("error"): return span
		edge = mini(edge,span.edge)
		for index in span.hit:
			var track: Dictionary = tracks[index]
			_crossings[JSON.stringify([track.source,track.slot])] = span.hit[index]
			_edge = Fixed.earlier(_edge,span.hit[index])
		_edge = Fixed.earlier(_edge,span.exposure)
	return {"edge":edge}

func next_at() -> int:
	return Fixed.earlier(_waiting_for_origins,Fixed.earlier(_deadline,_edge))

func _scene(root: String,point: Dictionary,full := true) -> Dictionary:
	var spec: Dictionary = _models[_ledger.roots[root]]
	var current: Dictionary = _facts.read(root,["hull"],point).get("facts",{})
	if not current.has("hull"): return {"error":"missing_hull"}
	var state: Dictionary = current.hull
	var scene := {"rows":{},"cut":point,"inside":{}}
	if full or not state.sources.is_empty() or not state.pressure.is_empty():
		scene = _authority.measure(root,point)
		if scene.has("error"): return scene
	scene.rows[root] = current
	for k in spec.parts:
		var id := Fixed.identity(root,k)
		var node: Dictionary = _facts.read(id,["hull","geometry","support","passage","members"],point)
		if node.status!="present": return {"error":"missing_component/"+k}
		scene.rows[id] = node.facts
		for child in node.facts.get("members",[]):
			var kind: String = _authority.member(id,child,point)
			if kind=="": return {"error":"missing_member"}
			scene.rows[child] = {"kind":kind}
	return scene

func _collect(cut: Dictionary,initial: bool) -> Dictionary:
	var work := {}
	if not initial: return _successors(cut)
	for key in _returns.keys():
		var receipt: Dictionary = _material.receipt.call(key)
		if receipt.status in ["applied","already_applied"]:
			_returns.erase(key)
		elif receipt.status!="pending" or receipt.due!=cut.at:
			return {"error":"material/"+receipt.status}
	for m in _facts.inbox():
		var proof: Dictionary = _facts.delivered(m.id)
		if proof.get("letter")!=m or m.at!=cut.at or not _member.has(m.subject): return {"error":"delivery_context"}
		var root: String = _member[m.subject]
		var item: Dictionary = work.get_or_add(root,{"mail":[],"contacts":[]})
		if m.data.type!="impact" or m.data.basis.get("work",0)==0:
			item.mail.append(m)
			continue
		var location: Dictionary = _ports.contact.call(root,m.effect,"mail/"+m.id)
		if location.has("error"): return location
		item.contacts.append({"source":m.effect,"slot":"mail/"+m.id,"hit":m.data.basis,"scene":location,
			"visited":[],"kind":"contact","exterior":false})
	var cursor := 0
	while true:
		var page: Dictionary = _ports.assigned.call(cursor,64)
		if page.status!="ok": return {"error":page.status}
		if page.items.is_empty(): break
		cursor = page.next
		for packet in page.items:
			var lot: Dictionary = _ports.available.call(packet.source,packet.slot)
			if lot.has("error"): return lot
			if lot.is_empty(): return {"error":"contact_grant"}
			if lot.claimed: continue
			var root: String = _member.get(packet.contact.get("subject"),"")
			if root=="" or not packet.contact.get("normal") is Vector3: return {"error":"missing_contact"}
			if packet.at!=cut.at: return {"error":"expired_vehicle_contact"}
			var scene: Dictionary = _ports.contact.call(root,packet.source,packet.slot)
			if scene.has("error"): return scene
			work.get_or_add(root,{"mail":[],"contacts":[]}).contacts.append({"source":packet.source,"slot":packet.slot,
				"hit":scene.hit,"kind":lot.kind,"exterior":true,"visited":scene.visited,"scene":scene})
	for root in _travel:
		for track in _travel[root]:
			var grant: Dictionary = _ports.available.call(track.source,track.slot)
			if grant.has("error"): return grant
			if not grant.has("edge"): return {"error":"missing_travel_basis"}
			if not _arrived(track,cut.at) and not grant.halt and grant.edge>=track.due: continue
			var scene: Dictionary = _ports.contact.call(root,track.source,track.slot)
			if scene.has("error"): return scene
			var resumed: Dictionary = track.duplicate(true)
			resumed.hit.point = Scene.location(track,cut.at)
			resumed.scene = scene
			resumed.visited = scene.visited
			work.get_or_add(root,{"mail":[],"contacts":[]}).contacts.append(resumed)
	# A newly arrived exterior pass can share the next material layer
	# with confirmed interior returns. Resolve both in one vehicle cut.
	var previous := _successors(cut)
	if previous.has("error"): return previous
	for root in previous.work:
		var batch: Dictionary = work.get_or_add(root,{"mail":[],"contacts":[]})
		batch.contacts.append_array(previous.work[root].contacts)
	return {"work":work,"answered":previous.answered}

func _arrived(track: Dictionary,at: int) -> bool:
	return track.due<=at or _crossings.get(JSON.stringify([track.source,track.slot]),-1)==at

func _successors(cut: Dictionary) -> Dictionary:
	var work := {}
	var answered := {}
	for root in _awaiting.keys():
		for track in _awaiting[root]:
			if layer.call(cut,[track.source,track.slot])!="ready": continue
			answered.get_or_add(root,[]).append(track)
			var response: Dictionary = _ports.receipt.call(track.source,track.slot,track.token)
			if track.token=="" and response.status=="applied":
				response = {"confirmed":response.effect,"slot":response.slot,"remaining":response.balance}
			if not response.has("confirmed"): return {"error":"recipient/"+response.status}
			if response.get("remaining",0)<=0: continue
			var scene: Dictionary = _ports.contact.call(root,response.confirmed,response.slot)
			if scene.has("error"): return scene
			work.get_or_add(root,{"mail":[],"contacts":[]}).contacts.append({"source":response.confirmed,"slot":response.slot,
				"kind":track.kind,"visited":scene.visited,"exterior":track.exterior,"scene":scene,
				"hit":scene.hit})
	return {"work":work,"answered":answered}

func _retire(root: String, answered: Array) -> void:
	if not _awaiting.has(root): return
	for track in answered: _awaiting[root].erase(track)
	if _awaiting[root].is_empty(): _awaiting.erase(root)

func _project(root: String,state: Dictionary,scene: Dictionary,spec: Dictionary,group,cut: Dictionary) -> String:
	for k in spec.parts:
		var id := Fixed.identity(root,k)
		var prior: Dictionary = scene.rows[id]
		var next := Fixed.projection(root,k,spec,state)
		var part = _facts.begin(group.key,id,"fixed",cut)
		for field in next:
			if prior.get(field)!=next[field]: part.set_fact(id,field,next[field])
		if part.edits.is_empty(): continue
		if part.edits[id].has("geometry"): part.spatial = {"subject":id,"reshape":"passive"}
		if prior.hull.usable and not next.hull.usable:
			var cancellation = _work.invalidate(group.key,id,cut)
			if cancellation!=null: group.include(cancellation)
		if prior.hull.interface.mounted and not next.hull.interface.mounted:
			for child in prior.get("members",[]):
				if scene.rows.get(child,{}).get("kind")!="device": continue
				if not _authority.notify(group,root,child,"detachment",cut,id): return "lost_mount_basis"
		if not next.hull.usable and not next.hull.trapped and (prior.hull.usable or prior.hull.trapped):
			for child in prior.get("members",[]):
				if scene.rows.get(child,{}).get("kind")!="person" or next.hull.trapped: continue
				if not _authority.notify(group,root,child,"seat_loss",cut,id): return "lost_seat_basis"
		if prior.hull.revision!=next.hull.revision and state.parts[k].remaining<scene.rows[root].hull.parts[k].remaining:
			part.emit_here(Fixed.signals(root,spec.parts[k].get("signals",{})),cut.at)
		group.include(part)
	return ""

func _resolve(root: String,work: Dictionary,cut: Dictionary) -> Dictionary:
	var spec: Dictionary = _models[_ledger.roots[root]]
	var scene := _scene(root,cut,not work.contacts.is_empty() or not work.mail.is_empty())
	if scene.has("error"): return scene
	var prior: Dictionary = scene.rows[root].hull
	var state := prior.duplicate(true)
	if state.recovery.has("operator") and not _authority.current_recovery(root,state.recovery):
		state.recovery = {"completed":""}
	var group = _facts.begin("vehicle/"+str(cut.seq+1),root,"condition",cut)
	Exposure.advance(state,spec,cut.at)
	var previous: Dictionary = state.parts.duplicate(true)
	var affected := {}
	for m in work.mail:
		if m.data.type!="pressure": continue
		var key := JSON.stringify([m.subject,m.data.basis.part])
		if state.pressure.has(key): affected[state.pressure[key].part] = true
		var proposal := {"pressure":state.pressure.duplicate(true)}
		var problem := Local.pressure(proposal,m.subject,m.data.basis,scene,spec,cut.at)
		if problem!="": return {"error":problem}
		if proposal.pressure.has(key): affected[proposal.pressure[key].part] = true
	for hit in work.contacts:
		var trace: Dictionary = hit.scene.path
		for layer in trace.get("layers",[]):
			if layer.kind=="component" and (hit.hit.get("speed",0)<=0 or layer.start<=hit.scene.epsilon+hit.hit.speed/1000000.0):
				affected[layer.zone] = true
	Exposure.settle_loads(state,spec,cut.at,affected)
	for m in work.mail:
		var reply = _facts.begin(group.key,m.subject,"delivery",cut,m.id)
		reply.acknowledge(m.id)
		reply.cause(m.seq)
		if m.data.type=="pressure":
			var problem := Local.pressure(state,m.subject,m.data.basis,scene,spec,cut.at)
			if problem!="": return {"error":problem}
		elif m.data.type not in ["lost_support","support_failed","acquisition_lost","impact"]:
			return {"error":"unknown_contact"}
		group.include(reply)
	var returned := []
	for m in work.mail:
		if m.data.type=="impact" and m.data.basis.get("returned",0)>0:
			var basis: Dictionary = m.data.basis
			returned.append({"target":basis.b,"slot":"mail/"+m.id,"measure":{"work":basis.returned,"region":basis.region}})
	for input in work.contacts:
		if input.hit.get("returned",0)>0 and input.slot.begins_with("mail/"):
			returned.append({"target":input.hit.b,"slot":input.slot,"measure":{"work":input.hit.returned,"region":input.hit.region}})
	var response := Local.divide(root,spec,state,work.contacts,_ports)
	if response.has("error"): return response
	Exposure.settle_support_changes(state,spec,previous,cut.at,affected)
	Exposure.changed(state,spec,previous,cut.at)
	Exposure.reschedule(state,spec,cut.at,affected)
	for k in state.sources:
		var fire: Dictionary = state.sources[k]
		if prior.sources.has(k) or fire.has("external"): continue
		var profiles: Dictionary = spec.parts[k].release.get("signals",{})
		if profiles.is_empty(): continue
		var sign = _facts.begin(group.key,Fixed.identity(root,k),"hazard",cut)
		sign.emit_here(Fixed.signals(root,profiles),cut.at)
		group.include(sign)
	# Publish the changed source first. The next distribution at this
	# same instant obtains exactly its committed occupied regions.
	if prior.sources==state.sources and prior.pressure==state.pressure and prior.parts==state.parts:
		var current := Exposure.loads(root,state,spec,scene)
		for value in Exposure.changes(state.loads,current,cut.at):
			if not _authority.notify(group,root,value.subject,"exposure",cut,value.part,value): return {"error":"exposure_basis"}
		state.loads = current
	state.next = Exposure.deadline(state)
	var conditions := Fixed.uses_for(root,spec,state,scene.rows,_capacity,_station,cut)
	if conditions.has("error"): return conditions
	state.uses = conditions["values"]
	var projected := _project(root,state,scene,spec,group,cut)
	if projected!="": return {"error":projected}
	if state==prior and group.others.is_empty() and work.contacts.is_empty(): return {"deadline":state.next}
	state.revision += 1
	group.set_fact(root,"hull",state)
	group.record = {"returned":returned,"contact":response.consumed,"revision":state.revision,"inputs":work.contacts.map(func(c):return [c.source,c.slot])}
	if not response.allocations.is_empty():
		var problem: String = _ports.compose.call(group,response.allocations,cut)
		if problem!="": return {"error":problem}
	_preparing[group] = {"root":root,"pending":response.pending,"travel":response.travel,"deadline":state.next}
	return {"group":group,"deadline":state.next}

func distribute(cut: Dictionary) -> Dictionary:
	if layer.call(cut,"incoming")!="ready":
		_waiting_for_origins = cut.at
		return {}
	_waiting_for_origins = -1
	var batch := _batch(cut,true)
	if not batch.has("error") and batch.groups.is_empty(): layer.call(cut,"collected")
	return batch

func collect_due(cut: Dictionary) -> Dictionary:
	if _waiting_for_origins==cut.at:
		var first := distribute(cut)
		if first.has("error") or not first.get("groups",[]).is_empty() or _waiting_for_origins>=0: return first
	if _awaiting.is_empty(): return {}
	if layer.call(cut,"next")!="ready":
		_waiting_for_origins = cut.at
		return {}
	return _batch(cut,false)

func _batch(cut: Dictionary,initial: bool) -> Dictionary:
	var jobs := _collect(cut,initial)
	if jobs.has("error"): return jobs
	var groups := []
	if initial:
		_edge = -1
		_deadline = -1
	for root in (_ledger.roots.keys() if initial else jobs.answered.keys()):
		if not jobs.work.has(root) and _facts.read(root,[],cut).status=="retired": continue
		var value := _resolve(root,jobs.work.get(root,{"contacts":[],"mail":[]}),cut)
		if value.has("error"):
			for pending in groups: _ports.complete.call(pending)
			_preparing.clear()
			return {"error":value.error+"/"+root}
		if value.has("group"):
			_preparing[value.group].initial = initial
			_preparing[value.group].answered = jobs.answered.get(root,[])
			groups.append(value.group)
		else: _retire(root,jobs.answered.get(root,[]))
		_deadline = Fixed.earlier(_deadline,value.deadline)
	for tracks in _travel.values():
		for track in tracks: _deadline = Fixed.earlier(_deadline,track.due)
	return {"groups":groups,"again":not groups.is_empty()}

func applied(receipts: Dictionary) -> String:
	var failure := ""
	for group in _preparing:
		_ports.complete.call(group)
		if not receipts.has(group): continue
		if receipts[group].status not in ["applied","already_applied"]:
			failure = receipts[group].status
			continue
		var action: Dictionary = _preparing[group]
		for transfer in group.record.returned:
			var key := JSON.stringify([receipts[group].effect,action.root,transfer.slot])
			_returns[key] = receipts[group].at
			var ticket: Dictionary = _material.submit.call(receipts[group].effect,action.root,transfer.slot,transfer.target,transfer.measure,receipts[group].at)
			if ticket.status in ["applied","already_applied"]: _returns.erase(key)
			elif ticket.status not in ["scheduled","pending"]: failure = "material/"+ticket.status
		var keep: Array = _travel.get(action.root,[]).filter(func(t):return [t.source,t.slot] not in group.record.inputs)
		for item in action.travel:
			item.source = receipts[group].effect.duplicate()
			keep.append(item)
		if keep.is_empty(): _travel.erase(action.root)
		else: _travel[action.root] = keep
		_retire(action.root,action.answered)
		if not action.pending.is_empty(): _awaiting.get_or_add(action.root,[]).append_array(action.pending)
	if failure=="" and _preparing.values().any(func(job):return job.initial):
		layer.call(_facts.cursor(),"collected")
	_preparing.clear()
	return failure

func capture() -> Dictionary:
	if not _returns.is_empty(): return {}
	return {"version":2,"opening":_ledger.opening.duplicate(true),"travel":_travel.duplicate(true),"awaiting":_awaiting.duplicate(true),
		"at":_facts.cursor().at,"seq":_facts.cursor().seq,"deadline":_deadline}

func restore(saved: Dictionary) -> bool:
	if saved.get("version")==1 and not saved.get("travel",{}).is_empty(): return false
	if saved.get("version") not in [1,2] or saved.get("opening")!=_ledger.opening or saved.get("seq")!=_facts.cursor().seq or saved.get("at")!=_facts.cursor().at: return false
	_awaiting = saved.awaiting.duplicate(true)
	_travel = saved.travel.duplicate(true)
	_deadline = saved.deadline
	var expected := -1
	if not _facts.inbox().is_empty() or not _awaiting.is_empty(): return false
	for root in _travel:
		if not _ledger.roots.has(root): return false
		for track in _travel[root]:
			if not track.get("start") is int or track.start>saved.at or track.due<=saved.at or not track.hit.get("point") is Vector3 or not track.hit.get("normal") is Vector3: return false
			expected = Fixed.earlier(expected,track.due)
	for root in _ledger.roots:
		var last: Dictionary = _facts.last_present(root,["hull"])
		var row: Dictionary = last.get("facts",{})
		var retired := last.has("departure")
		if retired and not _travel.get(root,[]).is_empty(): return false
		if row.get("hull",{}).get("model")!=_ledger.roots[root]: return false
		var recovery: Dictionary = row.hull.recovery
		if not _authority.matches_recovery(root,recovery): return false
		if not retired and recovery.has("operator") and not _authority.current_recovery(root,recovery): return false
		if row.hull.progress.values().any(func(done): return not done is Dictionary): return false
		if Exposure.deadline(row.hull)!=row.hull.next: return false
		if not retired: expected = Fixed.earlier(expected,row.hull.next)
		for k in _models[row.hull.model].parts:
			if not row.hull.parts.has(k): return false
			var id := Fixed.identity(root,k)
			var piece: Dictionary = _facts.last_present(id,["placement","geometry","support","passage","hull"])
			if last.get("departure")!=piece.get("departure"): return false
			var actual: Dictionary = piece.get("facts",{})
			if actual.get("placement",{}).get("host")!=root: return false
			var projected := Fixed.projection(root,k,_models[row.hull.model],row.hull)
			for field in projected:
				if projected[field]!=actual.get(field): return false
	return expected==_deadline

func before_end() -> String:
	if not _returns.is_empty() or not _awaiting.is_empty() or not _preparing.is_empty(): return "H3/pending_contact"
	var now: int = _facts.cursor().at
	for tracks in _travel.values():
		for track in tracks:
			if track.due<=now: return "H3/pending_contact"
	return ""

func withdrawal(key: String, members: Array, cut: Dictionary, root: String, effect: Array) -> bool:
	if not _active or _facts.cursor()!=cut or not _preparing.is_empty() or not _returns.is_empty(): return false
	var basis: Dictionary = _work.handoff(root,effect,cut)
	if basis.is_empty(): return false
	var parts := []
	for id in members:
		if not _member.has(id) or _member[id] not in basis.vehicles or _awaiting.has(_member[id]): return false
		var part = _facts.begin(key,id,"leave_fleet",cut)
		if _member[id]==id:
			part.record.recovery = effect.duplicate()
			var balances: Dictionary = _ports.withdrawal.call(id,_travel.get(id,[]),cut)
			if balances.has("error"): return false
			part.record.terminated = balances
		part.retire(id)
		parts.append(part)
	return _facts.deposit_exit(key,parts)

func withdrawn(roots: Array, effect: Array) -> void:
	for root in roots:
		var last: Dictionary = _facts.last_present(root,["kind"])
		if last.get("departure",{}).get("effect")==effect: _travel.erase(root)

func closing_rows() -> Dictionary:
	var rows := {}
	for id in _ledger.ids:
		var last: Dictionary = _facts.last_present(id,["kind","placement","hull"])
		if last.status!="present": continue
		rows[id] = last.facts
		if last.has("departure"): rows[id].departure = last.departure
	return rows

func seal(world,proof: Dictionary) -> Dictionary:
	var pending := before_end()
	if pending != "": return {"error":pending}
	return _ledger.seal(world,proof,closing_rows())

func close() -> void:
	_active = false
	_work.close()
	_ports.clear()
	_authority = null
	_material.clear()
	_station = Callable()
	_capacity = Callable()
	_facts = null
