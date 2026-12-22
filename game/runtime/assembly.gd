extends RefCounted
## One isolated graph per candidate. Construction dependencies are distinct from runtime imports.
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

func register(build: Array, identity: Dictionary, agenda) -> String:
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
		if spec.has("seal"):
			var target: String = spec.register
			if _registers.has(target): return "duplicate_register/" + target
			_registers[target] = spec.seal
		for role in spec.get("roles",[]):
			if _roles.has(role): return "duplicate_role/" + role
			_roles[role] = id
		for label in spec.get("give",{}):
			var name: String = id + "." + label
			var offer: Array = spec.give[label]
			if _exports.has(name) or offer.size()<2 or not offer[0] is Array or not offer[1] is Callable or not offer[1].is_valid(): return "invalid_offer/" + name
			_exports[name] = offer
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

func connect_all(saved: Dictionary) -> String:
	_active = true
	for id in _order:
		var spec: Dictionary = _specs[id]
		var links := {}
		for request in spec.get("needs",[]):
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
		spec.links = links
	# Pass only immutable instance facts. Sealed records are scoped separately.
	var identity := _identity.duplicate()
	identity.erase("sealed")
	identity.erase("admissions")
	identity.erase("prior_opening")
	identity.erase("empty_evidence")
	for id in _order:
		var spec: Dictionary = _specs[id]
		var own := {}
		for key in saved:
			if key.get_slice(".",0) == id: own[key] = saved[key]
		if spec.has("register"):
			_entries[id].sealed_info = _identity.get("sealed",{}).get(spec.register,{})
		var own_identity := identity.duplicate()
		own_identity.admission = _identity.get("admissions",{}).get(id,"")
		if spec.get("opening_guard",false):
			own_identity.prior_opening = _identity.get("prior_opening",false)
			own_identity.empty_evidence = _identity.get("empty_evidence",{}).get(id,{}).duplicate()
		own_identity.make_read_only()
		_entries[id].attach(own_identity,_queue.scope(id),spec.links,spec.get("approvals",{}),own)
	return ""

func legacy_defaults(keys: Array) -> void:
	for id in _order:
		_entries[id].restore_defaults(keys)

func start(content: Dictionary, storage) -> String:
	for id in _order:
		_started.append(id)
		var error: String = _entries[id].begin(content,storage.scope(id))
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
		var own := {}
		for key in states:
			if key.get_slice(".",0) == id: own[key] = states[key]
		_entries[id].begin_evidence(point,own)
		var record: Dictionary = _entries[id].proof(own)
		if record.has("error"): return {"error":id + "/" + record.error}
		records[id] = record
	for id in _order:
		var receipts := {}
		for source in _specs[id].get("check",[]):
			if not records.has(source): return {"error":"missing_proof/" + source}
			receipts[source] = records[source]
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
