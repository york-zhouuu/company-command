extends RefCounted
## Owner-local agenda client. A work reference never carries an object or a port.
var facts
var clock

func bind(reader, channel) -> void:
	facts = reader
	clock = channel

func submit(id: String, at: int, payload: Dictionary, previous := 0, continuous := false) -> Dictionary:
	var origin: Dictionary = facts.cursor()
	if not origin.has("seq"):
		return {"status": "obsolete"}
	var data := payload.duplicate(true)
	data.origin = [origin.seq, origin.at]
	return clock.plan(id, previous, at, data, continuous)

func cancel(ticket: Dictionary) -> String:
	return clock.cancel(ticket)

func result(id: String) -> Dictionary:
	return clock.result(id)

func basis(job: Dictionary) -> Dictionary:
	return {"run": facts.cursor().run, "seq": job.data.origin[0], "at": job.data.origin[1]}

func reject(reason: String) -> Dictionary:
	return {"result": {"status": reason}}

func capture() -> Dictionary:
	return {}

func restore(state: Dictionary) -> bool:
	return state.is_empty()
