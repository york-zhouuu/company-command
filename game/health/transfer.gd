extends RefCounted
## R1-R3. This port belongs to one producer. It allocates a confirmed
## occurrence once. The producer never receives a body reader.
var _world
var _role: String
var _address: Callable
var _queue
var _allocations := {}

func _init(world, queue, role: String, receipt: Callable) -> void:
	_world = world
	_role = role
	_queue = queue.bind(role+".personnel",self)
	_address = receipt

func port() -> Dictionary:
	return {"submit":submit,"receipt":receipt}

func submit(source: Array, producer: String, branch: String, amount: float, at: int, shares: Dictionary, corrects := "") -> Dictionary:
	if _world==null or not _world.running or not _world.owned_effect(_role,producer,source):
		return {"status":"unavailable"}
	if shares.is_empty() or branch=="" or amount<0 or not is_finite(amount) or not _world.persistable(shares):
		return {"status":"invalid_allocation"}
	var allocation := JSON.stringify([_role,source,producer,branch])
	var task := {"allocation":allocation,"source":source,"producer":producer,"shares":shares,"amount":amount,"at":at,"corrects":corrects}
	if _allocations.has(allocation):
		if task!=_allocations[allocation]:
			return {"status":"conflict"}
		return _queue.result(allocation)
	if corrects!="" and (not _allocations.has(corrects) or _queue.result(corrects).status!="applied"):
		return {"status":"missing_original"}
	var total := 0.0
	for token in shares:
		var item: Dictionary = shares[token]
		var hit: Dictionary = item.get("basis",{})
		if not token is String or token=="" or not item.get("subject") is String or not hit.get("point") is Vector3 or not hit.get("normal") is Vector3 or not hit.normal.is_normalized():
			return {"status":"invalid_measure"}
		if not (hit.get("work") is int or hit.get("work") is float) or hit.work<0 or not hit.get("processed",[]) is Array:
			return {"status":"invalid_amount"}
		total += hit.work
	if total>amount:
		return {"status":"overallocated"}
	var ticket: Dictionary = _queue.plan(allocation,0,at,task)
	if ticket.status=="scheduled":
		_allocations[allocation] = task.duplicate(true)
	return ticket

func prepare(job: Dictionary, at: int) -> Dictionary:
	var task: Dictionary = job.data
	var subjects := [task.producer]
	for item in task.shares.values():
		subjects.append(item.subject)
	var port = _world.access(_role,{"ids":subjects,"until":at})
	if port==null or not _world.owned_effect(_role,task.producer,task.source):
		return {"result":{"status":"obsolete"}}
	var cut: Dictionary = port.cursor()
	var draft = port.begin(job.id,task.producer,"allocation",cut)
	draft.derive(task.source)
	if task.corrects!="":
		var old: Dictionary = _allocations[task.corrects]
		draft.correction = JSON.stringify([task.corrects,old.producer,"allocation",""])
		draft.cause(_queue.result(task.corrects).seq)
	draft.record = {"amount":task.amount,"corrects":task.corrects}
	for token in task.shares:
		var item: Dictionary = task.shares[token]
		if port.read(item.subject,["kind"]).get("facts",{}).get("kind")!="person":
			return {"result":{"status":"unavailable_recipient"}}
		var part = port.begin(job.id,item.subject,"contact",cut,token)
		part.deliver("H4",{"type":"impact","basis":item.basis,"allocation":job.id,
			"share":token,"corrects":task.corrects})
		draft.include(part)
	return {"group":draft}

func receipt(allocation: String, token: String) -> Dictionary:
	var part: Dictionary = _allocations.get(allocation,{}).get("shares",{}).get(token,{})
	if _world==null or part.is_empty():
		return {"status":"unknown"}
	var result: Dictionary = _queue.result(allocation)
	if result.status!="applied":
		return {"status":result.status}
	var reply: Dictionary = _address.call(part.subject,allocation,token,_role)
	return {"status":"pending"} if reply.status=="unknown" else reply

func capture() -> Dictionary:
	return _allocations.duplicate(true)

func restore(saved: Dictionary) -> bool:
	for key in saved:
		if saved[key].get("allocation")!=key or _queue.result(key).status=="absent":
			return false
	_allocations = saved.duplicate(true)
	return true

func close() -> void:
	_world = null
	_address = Callable()
