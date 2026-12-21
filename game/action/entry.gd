extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"E3","after":["B1","H3","E4"],
		"needs":["E2.read","D1.agreement","D1.personal","D1.work","D1.decision","D2.media","D2.movement","D2.resources","D2.assistance","E4.position","E4.vehicle","E4.motion","B2.profile","B2.register","C2.actors","C2.people","C2.files","E5.medical","E5.endpoint","E5.profiles","E5.fieldwork","H3.hosts","H3.profiles","H3.constraints","H3.fieldwork","H4.care","H2.constraints","G3.basis","G3.sweep","G3.reach","G6.channels"],
		"schema":schema,
		"import_prior":import_prior,
		"give":{"continue":[["B3"],after_memory],"changed":[["D1"],movement.joint_changed],
			"feedback":[["B2"],feedback],
			"reading":[["B3"],reading],"media":[["C2"],file_access],
			"focus":[["C1","C3"],focus,1,true],
			"rescue":[["C1","C3"],rescue,1,true],
			"equipment":[["C1","C3"],equipment,1,true],
			"vehicle":[["C1","C3"],vehicle,1,true]}}

const Occupancy = preload("occupancy.gd")
var movement = Occupancy.new()
var _reading = preload("reading_work.gd").new()
var _focus = preload("observation.gd").new()
var _book = preload("../runtime/credentials.gd").new()

func mount(content: Dictionary) -> String:
	parts.E3 = movement
	movement.bind(take("E2.read",[{}]),queue.bind("E3",movement))
	var methods: Dictionary = content.get("modules",{}).get("E3",{}).get("methods",{})
	var error: String = movement.configure(methods,take("D1.agreement"),take("D2.movement",[movement.movement_released]))
	if error != "": return error
	parts["E3.attention"] = _focus
	_focus.bind(take("E2.read",[{}]),queue.bind("E3.attention",_focus))
	_focus.configure(ports["B2.profile"])
	parts["E3.reading"] = _reading
	error = _configure_reading(_reading,"B3")
	if error != "": return error
	if supplied.has("E3.media"):
		parts["E3.media"] = preload("reading_work.gd").new()
		error = _configure_reading(parts["E3.media"],"C2")
		if error != "": return error
	var falling = preload("falling.gd").new()
	parts["E3.gravity"] = falling
	var profiles: Dictionary = take("E5.profiles")
	profiles.merge(take("H3.profiles"))
	var hosts: Dictionary = take("H3.hosts")
	var ids: Array = take("C2.actors").keys() + profiles.keys() + hosts.keys()
	falling.install(queue,take("E2.read",[{"ids":ids}]),ports["G3.sweep"],take("C2.people"),profiles)
	falling.vehicle_parts(hosts)
	var care = preload("rescue.gd").new()
	parts["E3.rescue"] = care
	care.install(take("E2.read",[{}]),queue,take("C2.people").medical,ports["H4.care"],take("E5.medical").supply,
		take("D1.work"),take("D2.assistance"),_constraints,ports["G3.reach"])
	_install_work("E3.equipment",take("E5.fieldwork"),Callable())
	_install_work("E3.vehicle",take("H3.fieldwork"),take("E4.vehicle"))
	return ""

func _install_work(key: String, purpose: Dictionary, path: Callable) -> void:
	var job = preload("equipment_work.gd").new()
	parts[key] = job
	job.install(take("E2.read",[{}]),queue,take("D1.work"),take("D2.resources"),purpose,ports["E4.position"],path)

func ready() -> String:
	var passage = take("E4.motion")
	movement.bind_motion(passage,ports["G3.basis"],_constraints)
	parts["E3.rescue"].bind_motion(passage)
	return ""

func after_memory(cut: Dictionary, serial: int) -> String:
	return movement.continue_joint(cut,serial)

func _constraints(actor: String) -> Array:
	return take("H2.constraints",[actor])+take("H3.constraints",[actor])

func feedback():
	return movement.feedback

func _configure_reading(worker, owner: String) -> String:
	return worker.configure(owner,take("E2.read",[{}]),queue,take("D2.media",[owner]),ports["B2.register"],
		take("C2.files"),take("D1.personal"),take("E5.endpoint"),take("G6.channels"))

func file_access() -> Dictionary:
	return parts["E3.media"].file_access()

func reading() -> Dictionary:
	return {"accessible":_reading.accessible,"cancel":_reading.cancel,"quote":_reading.quote,"submit":_reading.submit,
		"bind_permits":_reading.bind_permits,"take_results":_reading.take_results}

func focus(proof: Dictionary,caller: String) -> Callable:
	var current: Callable = ports["D1.decision"].bind(proof.duplicate(true),caller)
	var grant: Dictionary = current.call()
	var permit = _book.issue("E3",caller,1,grant,["attention"],current)
	if permit == null: return Callable()
	return _direct.bind(permit)

func _direct(id: String,intent: Dictionary,previous_revision: int,permit) -> Dictionary:
	if not permit.current(): return {"status":"obsolete"}
	return _focus.direct(permit.scope.actor,id,intent,previous_revision)

func rescue(proof: Dictionary,caller: String) -> Callable:
	return parts["E3.rescue"].input_for(proof,caller)

func equipment(proof: Dictionary,caller: String) -> Callable:
	return parts["E3.equipment"].input_for(proof,caller)

func vehicle(proof: Dictionary,caller: String) -> Callable:
	return parts["E3.vehicle"].input_for(proof,caller)

func proof(saved: Dictionary) -> Dictionary:
	for key in ["E3.vehicle","E3.equipment","E3.gravity","E3.rescue"]:
		for job in queue.pending(key).values():
			if key == "E3.rescue":
				if saved[key].actions.get(job.data.id,{}).get("ticket")!=job.id: return {"error":"rescue_ticket"}
			elif key == "E3.gravity":
				if saved[key].get(job.data.actor)!=job.id: return {"error":"gravity_ticket"}
			else:
				var work: Dictionary = saved[key].jobs.get(job.data.job,{})
				if work.get("status")!="working" or work.ticket.id!=job.id: return {"error":"execution_ticket"}
	var reading := []
	for row in saved["E3.reading"].work.values():
		reading.append({"actor":row.actor,"term":row.term,"id":row.id})
	return {"reading":reading}

func close() -> void:
	_book.close()
	super.close()

func schema() -> Dictionary:
	var fields: Dictionary = Occupancy.declaration()
	fields.fields.carriers = {"type":TYPE_ARRAY}
	fields.fields.attention = {"type":TYPE_DICTIONARY}
	return S.grant(fields,{"read":S.SPACE+S.LIMITS+["identity","capacity","reservation","hull","skills","mass","carriers","stock","mobility","attention"],
		"write":["placement","pose","carriers","attention"],"propose":true,"receive":true,"issue":true,"emit":S.SIGNALS,"partition":true,
		"deliver":["D3","C2","D4","H3","E3","H4","E5"],"relations":["occupant"],"contact_source":true,"motion_receipts":true,"spatial_writes":true})

func import_prior(saved: Dictionary, _versions: Dictionary, _storage) -> Dictionary:
	for id in ["E3","E5"]:
		var name: String = id+".material"
		if not saved.owners.has(name): continue
		if saved.owners[name]!=preload("structural_contact.gd").record(id): return {}
		saved.owners.erase(name)
	if not saved.owners.has("E3.vehicle"):
		if saved.owners.get("H3",{}).get("role")!="H3": return {}
		saved.approved_empty.append("E3.vehicle")
	return saved

func collect() -> void:
	movement.collect()
