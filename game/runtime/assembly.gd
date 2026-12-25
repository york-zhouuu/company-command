extends RefCounted
## One isolated graph per candidate. Construction dependencies are distinct from runtime imports.
const Participant = preload("participant.gd")
var _entries := {}
var _order := []
var _deployment := []
var _specs := {}
var _exports := {}
var _active := true
var _roles := {}
var _registers := {}
var _version := {}
var _queue
var _started := []
var _identity: Dictionary

func register(build: Array, identity: Dictionary, agenda, required: Dictionary) -> String:
	_queue = agenda
	_identity = identity
	for script in build:
		var owner = script.new()
		var spec: Dictionary = owner.manifest()
		var id: String = spec.id
		if id == "" or id.contains(".") or _entries.has(id):
			return "duplicate_owner/" + id
		_entries[id] = owner
		_specs[id] = spec
		_version[id] = spec.get("version",1)
		var declarations = spec.get("registrations",{})
		if not declarations is Dictionary or spec.has("register") or spec.has("seal"): return "invalid_register/"+id
		for target in declarations:
			var declaration = declarations[target]
			if required.get(target)!=id or not declaration is Dictionary or declaration.get("version")!=1:
				return "invalid_register/"+id
			if _registers.has(target): return "duplicate_register/"+target
			for operation in ["scope","seal"]:
				if not declaration.get(operation) is Callable or not declaration[operation].is_valid():
					return "missing_register_operation/"+target+"/"+operation
			_registers[target] = declaration.seal
		for role in spec.get("roles",[]):
			if _roles.has(role): return "duplicate_role/" + role
			_roles[role] = id
		for label in spec.get("give",{}):
			var name: String = id + "." + label
			var offer: Array = spec.give[label]
			if _exports.has(name) or offer.size()<2 or not offer[0] is Array or not offer[1] is Callable or not offer[1].is_valid(): return "invalid_offer/" + name
			_exports[name] = offer
	for target in required:
		if not _registers.has(target): return "missing_register/" + target
	var waiting := _entries.keys()
	while not waiting.is_empty():
		var count := waiting.size()
		for id in waiting.duplicate():
			var dependencies: Array = _specs[id].get("after",[])
			for dependency in dependencies:
				if not _entries.has(dependency): return "missing_predecessor/" + id + "/" + dependency
			if dependencies.all(func(key): return _order.has(key)):
				_order.append(id)
				waiting.erase(id)
		if waiting.size() == count: return "preparation_cycle/" + ",".join(waiting)
	waiting = _order.duplicate()
	while not waiting.is_empty():
		var size := waiting.size()
		for id in waiting.duplicate():
			if _specs[id].get("deploy_after",[]).all(func(key): return key in _deployment):
				_deployment.append(id)
				waiting.erase(id)
		if waiting.size()==size: return "deployment_dependency/" + ",".join(waiting)
	return ""

func _connect_requests(id: String, requests: Array, links: Dictionary, spec: Dictionary) -> String:
	for request in requests:
		var name: String = request if request is String else request.name
		var version: int = 1 if request is String else request.get("version",1)
		if links.has(name): return "duplicate_request/" + id + "/" + name
		if not _exports.has(name):
			if request is Dictionary and request.get("optional",false): continue
			return "missing_operation/" + id + "/" + name
		var offer: Array = _exports[name]
		if id not in offer[0]: return "forbidden/" + id + "/" + name
		if version != (offer[2] if offer.size()>2 else 1): return "version/" + name
		var source = name.get_slice(".",0)
		var operation: Callable = offer[1]
		if offer.size()>3 and offer[3]: operation = operation.bind(id)
		links[name] = operation
		_entries[source].supplied.get_or_add(name,[]).append(id)
		if spec.has("authorize") and name in spec.get("proof_for",[]):
			_specs[source].get_or_add("approvals",{})[id] = spec.authorize
	return ""

func connect_clients(declarations: Dictionary, clients: Dictionary) -> String:
	for owner in declarations:
		if _entries.has(owner): return "device_owner_collision"
		var links := {}
		var issue := _connect_requests(owner,declarations[owner],links,{})
		if issue!="": return issue
		clients[owner] = links
	return ""

func connect_all(saved: Dictionary) -> String:
	_active = true
	for id in _order:
		var spec: Dictionary = _specs[id]
		var links := {}
		var issue := _connect_requests(id,spec.get("needs",[]),links,spec)
		if issue!="": return issue
		var selected := {}
		for need in spec.get("check",[]):
			if not need is String:
				if not need is Dictionary or not need.has_all(["source","use","fields","version"]): return "incomplete_proof_request/"+id
				if not need.source is String or not need.use is String or not need.fields is Array or not need.version is int: return "invalid_proof_request/"+id
			var origin: String = need if need is String else need.source
			if selected.has(origin) or not _specs.has(origin): return "invalid_proof_source/"+id+"/"+origin
			var offers: Dictionary = _specs[origin].get("projections",{})
			if need is String:
				if not offers.is_empty(): return "missing_proof_purpose/"+id+"/"+origin
			else:
				var grant: Dictionary = offers.get(need.use,{})
				if grant.has("select") and (not grant.select is Callable or not grant.select.is_valid()): return "invalid_selector/"+origin
				if grant.has("select") and (not need.get("request") is Callable or not need.request.is_valid()): return "missing_proof_request/"+id+"/"+origin
				if grant.get("version")!=need.version or id not in grant.get("to",[]) or grant.get("fields",[])!=need.fields or need.fields.is_empty():
					return "unapproved_proof/"+id+"/"+origin
			selected[origin] = need
		spec.selected = selected
		spec.links = links
	# Pass only immutable instance facts. Sealed records are scoped separately.
	var identity := _identity.duplicate()
	identity.erase("admissions")
	identity.erase("prior_opening")
	identity.erase("empty_evidence")
	for id in _order:
		var spec: Dictionary = _specs[id]
		var own := Participant.fragments(id,saved)
		var own_identity := identity.duplicate()
		own_identity.admission = _identity.get("admissions",{}).get(id,"")
		if spec.get("opening_guard",false):
			own_identity.prior_opening = _identity.get("prior_opening",false)
		var empty := Participant.fragments(id,_identity.get("empty_evidence",{}))
		for key in empty:
			if spec.get("empty_from",{}).get(key)!=empty[key]: return "unproven_empty/"+key
		own_identity.empty_parts = empty.keys()
		own_identity.make_read_only()
		_entries[id].attach(own_identity,_queue.scope(id),spec.links,spec.get("approvals",{}),own)
	return ""

func start(content: Dictionary, storage) -> String:
	for id in _order:
		_started.append(id)
		var error: String = _entries[id].begin(content,storage.scope(id,_specs[id].get("registrations",{})))
		if error != "": return id + "/" + error
	return ""

func advance(amount: int) -> String:
	for id in _order:
		var problem: String = _entries[id].progress(amount)
		if problem == "preparing": return problem
		if problem != "": return id + "/" + problem
	return ""

func open(plan: Dictionary) -> String:
	for id in _deployment:
		var problem: String = _entries[id].deploy(plan)
		if problem != "": return id + "/" + problem
	return ""

func mount(content: Dictionary) -> String:
	for id in _order:
		var problem: String = _entries[id].mount(content)
		if problem != "": return id + "/" + problem
		if _queue.issue != "": return _queue.issue
	return ""

func role(name: String):
	return _entries.get(_roles.get(name))

func versions() -> Dictionary:
	return _version.duplicate()

func registers() -> Dictionary:
	return _registers.duplicate()

func contributors(label: String) -> Dictionary:
	var result := {}
	for id in _order:
		if _specs[id].has(label):
			result[id] = _specs[id][label]
	return result

func restore_all(states: Dictionary) -> String:
	var pending := states.duplicate()
	for id in _order:
		var error: String = _entries[id].restore_parts()
		if error != "": return id + "/" + error
		for name in _entries[id].parts: pending.erase(name)
	return "" if pending.is_empty() else "unclaimed_fragment/" + str(pending.keys())

func ready_all() -> String:
	for id in _order:
		var error: String = _entries[id].ready()
		if error != "": return id + "/" + error
	return ""

func capture() -> Dictionary:
	var result := {}
	for id in _order:
		var fragment: Dictionary = _entries[id].capture()
		for key in fragment:
			if key.get_slice(".",0) != id or result.has(key): return {}
			result[key] = fragment[key]
	return result

func evidence(states: Dictionary, point: Dictionary) -> Dictionary:
	var result := _collect_evidence(states,point)
	for id in _order: _entries[id].end_evidence()
	return result

func _collect_evidence(states: Dictionary, point: Dictionary) -> Dictionary:
	var records := {}
	for id in _order:
		var own := Participant.fragments(id,states)
		_entries[id].begin_evidence(point,own)
		var record: Dictionary = _entries[id].proof(own)
		if record.has("error"): return {"error":id + "/" + record.error}
		records[id] = record
	for id in _order:
		var receipts := {}
		for source in _specs[id].selected:
			if not records.has(source): return {"error":"missing_proof/" + source}
			var need = _specs[id].selected[source]
			if need is String:
				receipts[source] = records[source]
				continue
			var grant: Dictionary = _specs[source].projections[need.use]
			var public := {}
			if grant.has("select"):
				var requested: Dictionary = need.request.call()
				public = grant.select.call(records[source],id,requested)
			else:
				for field in grant.fields:
					if records[source].has(field): public[field] = records[source][field]
			if public.size()!=need.fields.size() or not public.has_all(need.fields):
				return {"error":"incomplete_projection/"+source+"/"+id}
			receipts[source] = public.duplicate(true)
		var error: String = _entries[id].reconcile(receipts,point)
		if error != "": return {"error":id + "/" + error}
	return {"records":records}

func stage(next: String) -> void:
	for id in _started: _entries[id].phase(next)

func collect() -> void:
	for id in _order: _entries[id].collect()

func close() -> void:
	if not _active: return
	_active = false
	stage("closed")
	if _queue != null: _queue.close()
	var reverse := _order.duplicate()
	reverse.reverse()
	for id in reverse: _entries[id].close()
	_entries.clear()
	_roles.clear()
	_registers.clear()
	_identity.clear()
	_exports.clear()
	_specs.clear()
	_started.clear()
	_queue = null
