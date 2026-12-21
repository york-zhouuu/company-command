extends RefCounted

static func make(run: String, at: int, seq: int) -> Dictionary:
	return {"run":run,"at":at,"seq":seq}

static func same(a: Dictionary, b: Dictionary) -> bool:
	return a.has("run") and a.has("seq") and a.has("at") and a == b

static func precedes(a: Dictionary, b: Dictionary) -> bool:
	return a.run == b.run and (a.at < b.at or (a.at == b.at and a.seq < b.seq))

static func saved(point: Dictionary) -> Dictionary:
	return {"at":point.at,"seq":point.seq}
