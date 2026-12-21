extends RefCounted
const Fixed = preload("structure.gd")
const Local = preload("contact.gd")
const Exposure = preload("environment.gd")
const Catalog = preload("../resources/vehicle_catalog.gd")
const Scene = preload("../spatial/vehicle_contact.gd")
var _ledger = preload("continuity.gd").new()
var _models := {}
var _facts
var _ids := []
var _ports := {}
var _measure
var _station: Callable
var _capacity: Callable
var _material := {}
var _deadline := -1
var _awaiting := {}
var _travel := {}
var _preparing := {}
var _member := {}
var _active := false
var _work = preload("intervention.gd").new()

func deploy(content: Dictionary,address: Dictionary,store,saved: Dictionary) -> String:
	var kit: Dictionary = content.get("modules",{}).get("G6",{})
	_models = kit.get("vehicles",{}).duplicate(true)
	var issue := Catalog.freeze(_models,kit.get("sensory",{}).get("materials",{}))
	if issue!="": return issue
	var problem: String = _ledger.deploy(content,address,store,saved,_models)
	if problem!="": return problem
	problem = Catalog.objectives(content.get("modules",{}),_ledger.roots,_models)
	if problem!="": return problem
	_ids = _ledger.ids.duplicate()
	_ids.append_array(content.entities.get("C2",{}).keys())
	_ids.append_array(content.get("modules",{}).get("C2",{}).get("reinforcements",{}).keys())
	for root in _ledger.roots:
		_member[root] = root
		for k in _models[_ledger.roots[root]].parts: _member[Fixed.identity(root,k)] = root
	return ""

func subjects(equipment: Array) -> Array:
	_ids.append_array(equipment)
	return _ids.duplicate()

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
	_measure = Scene.new(dependencies.catalog,dependencies.body,dependencies.device)
	_capacity = dependencies.capacity
	_station = dependencies.station
	_material = dependencies.material
	_work.install(_models,_facts,dependencies)
	for id in _ledger.ids:
		var initial: Dictionary = facts.read(id,["kind","hull","placement"],{"run":facts.cursor().run,"seq":1,"at":0}).get("facts",{})
		var seed: Dictionary = _ledger.opening.rows[id]
		if seed.hull!=initial.get("hull") or seed.placement!=initial.get("placement"): return "opening/"+id
	if not _ledger.roots.is_empty(): _deadline = facts.cursor().at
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

func constraints(actor: String) -> Array:
	var out := []
	if not _active: return out
	var binding: Dictionary = _facts.read(actor,["placement"]).get("facts",{}).get("placement",{})
	var host: String = binding.get("host","")
	if _member.has(host):
		var seat: Dictionary = _facts.read(host,["hull"]).get("facts",{}).get("hull",{})
		if seat.get("trapped",false): out.append_array([Vector3.LEFT,Vector3.RIGHT,Vector3.UP,Vector3.DOWN,Vector3.FORWARD,Vector3.BACK])
	for root in _ledger.roots:
		var state: Dictionary = _facts.read(root,["hull"]).get("facts",{}).get("hull",{})
		for hit in state.get("loads",{}).values():
			if hit.subject==actor and hit.medium=="pressure": out.append(hit.normal)
	return out

func next_at() -> int:
	return _deadline

func _scene(root: String,point: Dictionary,full := true) -> Dictionary:
	var spec: Dictionary = _models[_ledger.roots[root]]
	if full: return _measure.measure(_facts,root,spec,_ids,point)
	# Most updates need only the installed equipment and actual operators.
	# Free bodies and loose equipment enter through the geometry query when
	# an impact or an active exposure calls for physical coverage.
	var current: Dictionary = _facts.read(root,["hull"],point).get("facts",{})
	if not current.has("hull"): return {"error":"missing_hull"}
	if not current.hull.sources.is_empty() or not current.hull.pressure.is_empty():
		return _measure.measure(_facts,root,spec,_ids,point)
	var rows := {root:current}
	for k in spec.parts:
		var id := Fixed.identity(root,k)
		var node: Dictionary = _facts.read(id,["hull","geometry","support","passage","members"],point)
		if node.status!="present": return {"error":"missing_component/"+k}
		rows[id] = node.facts
		for child in node.facts.get("members",[]):
			var found: Dictionary = _facts.read(child,["kind"],point)
			if found.status!="present": return {"error":"missing_member"}
			rows[child] = found.facts
	return {"rows":rows,"cut":point,"inside":{}}

func _collect(cut: Dictionary) -> Dictionary:
	var work := {}
	for m in _facts.inbox():
		var proof: Dictionary = _facts.delivered(m.id)
		if proof.get("letter")!=m or m.at!=cut.at or not _member.has(m.subject): return {"error":"delivery_context"}
		var root: String = _member[m.subject]
		var item: Dictionary = work.get_or_add(root,{"mail":[],"contacts":[]})
		if m.data.type!="impact" or m.data.basis.get("work",0)==0:
			item.mail.append(m)
			continue
		var location := _scene(root,proof.cut)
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
			if lot.is_empty(): return {"error":"contact_grant"}
			if lot.claimed: continue
			var root: String = _member.get(packet.contact.get("subject"),"")
			if root=="" or not packet.contact.get("normal") is Vector3: return {"error":"missing_contact"}
			if packet.at!=cut.at: return {"error":"expired_vehicle_contact"}
			var scene := _scene(root,{"run":cut.run,"at":packet.at,"seq":packet.seq})
			if scene.has("error"): return scene
			work.get_or_add(root,{"mail":[],"contacts":[]}).contacts.append({"source":packet.source,"slot":packet.slot,
				"hit":packet.contact,"kind":lot.kind,"exterior":true,"visited":[],"scene":scene})
	for root in _awaiting.keys():
		for track in _awaiting[root]:
			var response: Dictionary = _ports.receipt.call(track.source,track.slot,track.token)
			if not response.has("confirmed"): return {"error":"recipient/"+response.status}
			if response.get("remaining",0)<=0: continue
			var scene := _scene(root,{"run":cut.run,"at":track.basis[1],"seq":track.basis[0]})
			if scene.has("error"): return scene
			work.get_or_add(root,{"mail":[],"contacts":[]}).contacts.append({"source":response.confirmed,"slot":response.slot,
				"kind":track.kind,"visited":track.visited,"exterior":track.exterior,"scene":scene,
				"hit":{"point":response.exit,"normal":track.direction,"speed":track.speed}})
	for root in _travel:
		for track in _travel[root]:
			if track.due>cut.at: continue
			var scene := _scene(root,cut)
			if scene.has("error"): return scene
			var resumed: Dictionary = track.duplicate(true)
			resumed.scene = scene
			work.get_or_add(root,{"mail":[],"contacts":[]}).contacts.append(resumed)
	return {"work":work}

func _project(root: String,state: Dictionary,scene: Dictionary,spec: Dictionary,group,cut: Dictionary) -> void:
	for k in spec.parts:
		var id := Fixed.identity(root,k)
		var prior: Dictionary = scene.rows[id]
		var next := Fixed.projection(root,k,spec,state)
		var part = _facts.begin(group.key,id,"fixed",cut)
		for field in next:
			if prior.get(field)!=next[field]: part.set_fact(id,field,next[field])
		if part.edits.is_empty(): continue
		if prior.hull.usable and not next.hull.usable:
			var cancellation = _work.invalidate(group.key,id,cut)
			if cancellation!=null: group.include(cancellation)
		if prior.hull.interface.mounted and not next.hull.interface.mounted:
			for child in prior.get("members",[]):
				if scene.rows.get(child,{}).get("kind")!="device": continue
				var release = _facts.begin(group.key,child,"detachment",cut,id)
				for role in ["E3","E5"]: release.deliver(role,{"type":"mount_lost","basis":{"mount":id,"at":cut.at}})
				group.include(release)
		if not next.hull.usable and not next.hull.trapped and (prior.hull.usable or prior.hull.trapped):
			for child in prior.get("members",[]):
				if scene.rows.get(child,{}).get("kind")!="person" or next.hull.trapped: continue
				var lost = _facts.begin(group.key,child,"seat_loss",cut,id)
				lost.deliver("E3",{"type":"seat_loss","basis":{"mount":id}})
				group.include(lost)
		if prior.hull.revision!=next.hull.revision and state.parts[k].remaining<scene.rows[root].hull.parts[k].remaining:
			part.emit_here(spec.parts[k].get("signals",{}),cut.at)
		group.include(part)

func _resolve(root: String,work: Dictionary,cut: Dictionary) -> Dictionary:
	var spec: Dictionary = _models[_ledger.roots[root]]
	var scene := _scene(root,cut,not work.contacts.is_empty() or not work.mail.is_empty())
	if scene.has("error"): return scene
	var prior: Dictionary = scene.rows[root].hull
	var state := prior.duplicate(true)
	var group = _facts.begin("vehicle/"+str(cut.seq+1),root,"condition",cut)
	Exposure.advance(state,spec,cut.at)
	var changing: bool = not work.contacts.is_empty() or work.mail.any(func(m):return m.data.type=="pressure")
	if changing: Exposure.settle_loads(state,spec,cut.at)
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
	if not work.contacts.is_empty(): Exposure.accrue(state,spec,cut.at)
	var returned := []
	for input in work.contacts:
		if input.hit.get("returned",0)>0 and input.slot.begins_with("mail/"):
			returned.append({"target":input.hit.b,"slot":input.slot,"measure":{"work":input.hit.returned,"region":input.hit.region}})
	var response := Local.divide(root,spec,state,work.contacts,_ports)
	if response.has("error"): return response
	if changing: Exposure.reschedule(state,spec,cut.at)
	for k in state.sources:
		var fire: Dictionary = state.sources[k]
		if prior.sources.get(k,{}).get("due")==fire.due: continue
		var profiles: Dictionary = spec.parts[k].release.get("signals",{})
		if profiles.is_empty(): continue
		var sign = _facts.begin(group.key,Fixed.identity(root,k),"hazard",cut)
		sign.emit_here(profiles,cut.at)
		group.include(sign)
	var current := Exposure.loads(root,state,spec,scene)
	for value in Exposure.changes(state.loads,current,cut.at):
		var envelope = _facts.begin(group.key,value.subject,"exposure",cut,value.part)
		envelope.deliver(value.to,{"type":"pressure","basis":value})
		group.include(envelope)
	state.loads = current
	state.occupancy = {}
	for k in spec.parts:
		if not spec.parts[k].get("seat",false): continue
		for member in scene.rows[Fixed.identity(root,k)].get("members",[]):
			if scene.rows.get(member,{}).get("kind")=="person":
				state.occupancy[k] = member
	state.next = Exposure.deadline(state)
	var conditions := Fixed.uses_for(root,spec,state,scene.rows,_capacity,_station,cut)
	if conditions.has("error"): return conditions
	state.uses = conditions["values"]
	_project(root,state,scene,spec,group,cut)
	if state==prior and group.others.is_empty() and work.contacts.is_empty(): return {"deadline":state.next}
	state.revision += 1
	group.set_fact(root,"hull",state)
	group.record = {"returned":returned,"contact":response.consumed,"revision":state.revision,"inputs":work.contacts.map(func(c):return [c.source,c.slot])}
	if not response.allocations.is_empty():
		var problem: String = _ports.compose.call(group,response.allocations,cut)
		if problem!="": return {"error":problem}
	_preparing[group] = {"root":root,"pending":response.pending,"travel":response.travel,"deadline":state.next}
	return {"group":group,"deadline":state.next}

func collect_due(cut: Dictionary) -> Dictionary:
	var jobs := _collect(cut)
	if jobs.has("error"): return jobs
	var groups := []
	_deadline = -1
	for root in _ledger.roots:
		var value := _resolve(root,jobs.work.get(root,{"contacts":[],"mail":[]}),cut)
		if value.has("error"):
			for pending in groups: _ports.complete.call(pending)
			_preparing.clear()
			return {"error":value.error+"/"+root}
		if value.has("group"): groups.append(value.group)
		else: _awaiting.erase(root)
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
			var ticket: Dictionary = _material.submit.call(receipts[group].effect,action.root,transfer.slot,transfer.target,transfer.measure,receipts[group].at)
			if ticket.status not in ["scheduled","pending","applied","already_applied"]: failure = "material/"+ticket.status
		var keep: Array = _travel.get(action.root,[]).filter(func(t):return t.due>receipts[group].at)
		for item in action.travel:
			item.source = receipts[group].effect.duplicate()
			keep.append(item)
		if keep.is_empty(): _travel.erase(action.root)
		else: _travel[action.root] = keep
		_awaiting.erase(action.root)
		if not action.pending.is_empty(): _awaiting[action.root] = action.pending
	_preparing.clear()
	return failure

func capture() -> Dictionary:
	return {"version":1,"opening":_ledger.opening.duplicate(true),"travel":_travel.duplicate(true),"awaiting":_awaiting.duplicate(true),
		"at":_facts.cursor().at,"seq":_facts.cursor().seq,"deadline":_deadline}

func restore(saved: Dictionary) -> bool:
	if saved.get("version")!=1 or saved.get("opening")!=_ledger.opening or saved.get("seq")!=_facts.cursor().seq or saved.get("at")!=_facts.cursor().at: return false
	_awaiting = saved.awaiting.duplicate(true)
	_travel = saved.travel.duplicate(true)
	_deadline = saved.deadline
	var expected := -1
	if not _facts.inbox().is_empty() or not _awaiting.is_empty(): return false
	var outstanding: Dictionary = _ports.continuing.call()
	for root in _travel:
		if not _ledger.roots.has(root): return false
		for track in _travel[root]:
			if track.due<=saved.at or not track.hit.get("point") is Vector3 or not track.hit.get("normal") is Vector3: return false
			var key := JSON.stringify([track.source,track.slot])
			var proof: Dictionary = outstanding.get(key,{})
			if proof.get("root")!=root: return false
			proof.erase("root")
			if proof!=track: return false
			outstanding.erase(key)
			expected = Fixed.earlier(expected,track.due)
	if not outstanding.is_empty(): return false
	for root in _ledger.roots:
		var row: Dictionary = _facts.read(root,["hull"]).get("facts",{})
		if row.get("hull",{}).get("model")!=_ledger.roots[root]: return false
		if Exposure.deadline(row.hull)!=row.hull.next: return false
		expected = Fixed.earlier(expected,row.hull.next)
		for k in _models[row.hull.model].parts:
			if not row.hull.parts.has(k): return false
			var id := Fixed.identity(root,k)
			var actual: Dictionary = _facts.read(id,["placement","geometry","support","passage","hull"]).get("facts",{})
			if actual.get("placement",{}).get("host")!=root: return false
			var projected := Fixed.projection(root,k,_models[row.hull.model],row.hull)
			for field in projected:
				if projected[field]!=actual.get(field): return false
	return expected==_deadline

func before_end() -> String:
	return "H3/pending_contact" if not _awaiting.is_empty() or not _preparing.is_empty() or not _travel.is_empty() else ""

func seal(world,proof: Dictionary) -> Dictionary:
	var pending := before_end()
	if pending != "": return {"error":pending}
	return _ledger.seal(world,proof)

func close() -> void:
	_active = false
	_work.close()
	_ports.clear()
	_measure = null
	_material.clear()
	_station = Callable()
	_capacity = Callable()
	_facts = null
