extends RefCounted
## Owner-local agenda client. A work reference never carries an object or a port.
var facts
var clock

# Only the original Work schema used a positional basis in earlier slots.
func import_origin(data: Dictionary) -> bool:
	var old = data.get("origin")
	if not old is Array: return true
	if old.size()!=2 or not old[0] is int or not old[1] is int: return false
	data.origin = {"seq":old[0],"at":old[1]}
	return true

func bind(reader, channel) -> void:
	facts = reader
	clock = channel

func submit(id: String, at: int, payload: Dictionary, previous := 0, continuous := false) -> Dictionary:
	var origin: Dictionary = facts.cursor()
	if not origin.has("seq"):
		return {"status": "obsolete"}
	var data := payload.duplicate(true)
	data.origin = preload("../world/point.gd").saved(origin)
	return clock.plan(id, previous, at, data, continuous)

func cancel(ticket: Dictionary) -> String:
	return clock.cancel(ticket)

func result(id: String) -> Dictionary:
	return clock.result(id)

func basis(job: Dictionary) -> Dictionary:
	return preload("../world/point.gd").make(facts.cursor().run,job.data.origin.at,job.data.origin.seq)

func reject(reason: String) -> Dictionary:
	return {"result": {"status": reason}}

func capture() -> Dictionary:
	return {}

func restore(state: Dictionary) -> bool:
	return state.is_empty()
