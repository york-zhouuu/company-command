extends RefCounted
## Physical producers submit an occurrence with a confirmed source. Multiple
## portions of one effect must be allocated by the owner before delivery.
var queue
var _received = {}

func port() -> Dictionary:
	return {"submit":submit,"receipt":queue.result}
var _world
var _role: String

func _init(world, agenda, owner: String) -> void:
	_world = world
	_role = owner
	queue = agenda.bind(owner+".material",self)

func submit(reference: Array, subject: String, portion: String, target: String, measure: Dictionary, at: int, correcting := "") -> Dictionary:
	if _world==null or not _world.running or not _world.physical_source(_role):
		return {"status":"unavailable"}
	if not _world.owned_effect(_role,subject,reference) or portion.is_empty():
		return {"status":"missing_cause"}
	if not _world.accepts(measure):
		return {"status":"invalid_measure"}
	var key = JSON.stringify([reference,subject,portion])
	var prior = queue.result(key)
	var event = {"source":reference,"actor":subject,"target":target,"measure":measure,"correction":correcting}
	if prior.status!="absent":
		if _received.get(key)!=[at,event]:
			return {"status":"effect_conflict"}
		return prior
	var ticket = queue.plan(key,0,at,event)
	if ticket.status=="scheduled":
		_received[key] = [at,event.duplicate(true)]
	return ticket

func prepare(job: Dictionary, at: int) -> Dictionary:
	var data = job.data
	if not _world.owned_effect(_role,data.actor,data.source):
		return {"result":{"status":"obsolete"}}
	var port = _world.access(_role,{"ids":[data.actor,data.target],"until":at})
	var part = port.begin(job.id,data.actor,"delivered_work",port.cursor(),str(job.generation))
	part.derive(data.source)
	part.correction = data.correction
	if data.correction!="":
		var corrected = port.receipt(data.correction)
		if corrected.status!="applied":
			return {"result":{"status":"invalid_correction"}}
		part.cause(corrected.seq)
	part.act_on(data.target,data.measure)
	return {"group":part}

static func record(owner: String, received := {}) -> Dictionary:
	return {"version":1,"owner":owner,"received":received.duplicate(true)}

func receipt(key: String) -> Dictionary:
	return queue.result(key)

func capture() -> Dictionary:
	return record(_role,_received)

func restore(saved: Dictionary) -> bool:
	if saved.get("version")!=1 or saved.get("owner")!=_role or not saved.get("received") is Dictionary:
		return false
	_received = saved.received.duplicate(true)
	return true

func close() -> void:
	_world = null
	queue = null
