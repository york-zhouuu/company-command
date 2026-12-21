extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"G3","after":["E2"],
		"needs":["E2.read","G6.geometry"],
		"schema":schema,"refresh":refresh,
		"give":{"sync":[["B2"],refresh],"review":[["E2"],query.review],
			"observe":[["E2"],observe],
			"geometry":[["E4"],geometry],
			"sweep":[["E3","E4"],query.body_sweep],
			"basis":[["E3"],query.local_basis],
			"reach":[["H3","E5","E3"],query.reachable],
			"device":[["E5"],query.device_measure]}}

const Queries = preload("queries.gd")
var query = Queries.new()

func mount(content: Dictionary) -> String:
	parts.G3 = query
	return query.install(_read,queue.bind("G3",query),content.get("modules",{}).get("G3",{}),restoring)

func _read(scope: Dictionary):
	var permit = Queries.authorize(scope)
	return take("E2.read",[permit]) if permit is Dictionary else null

func ready() -> String:
	return query.connect_owners({"G6":take("G6.geometry")})

func phase(next: String) -> void:
	super.phase(next)
	query.set_phase(next)

func observe(check: Callable, request: Dictionary):
	return query.scope("B2",check,request)

func geometry(purpose: String,check: Callable,request: Dictionary):
	if purpose not in ["E4","E3","D2"]: return null
	return query.scope(purpose,check,request)

func refresh() -> String:
	return query.synchronize()

func schema() -> Dictionary:
	return S.grant({"version":2},{"spatial":true,"read":S.SPACE})
