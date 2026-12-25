extends RefCounted
## A revocable capability for exactly one use, actor, time and scope.
const Data = preload("../world/contract.gd")
const Attempt = preload("attempt.gd")
const Observation = preload("observation.gd")
const Evidence = preload("basis.gd")
var _service: WeakRef
var _purpose: String
var _scope: Dictionary
var _approve: Callable
var _requested: Dictionary
var _jobs := {}
var _revoked := false

static func permitted(scope: Dictionary, op: String) -> bool:
	if not Data.plain(scope) or scope.get("purpose") != op or not scope.get("actor") is String or scope.actor.is_empty():
		return false
	if not scope.get("since") is int or not scope.get("until") is int or scope.since < 0 or scope.until < scope.since:
		return false
	if not (scope.get("radius") is float or scope.get("radius") is int) or scope.radius <= 0:
		return false
	for field in ["subjects", "exclude", "geometries", "senses"]:
		if not scope.get(field, []) is Array:
			return false
	if op == "observe":
		if scope.get("senses", []).is_empty() or not scope.get("sources", {}) is Dictionary:
			return false
		if not scope.get("offset", Vector3.ZERO) is Vector3:
			return false
		if "physical" in scope.senses:
			return false
		var direction = scope.get("direction", Vector3.FORWARD)
		var angle = scope.get("half_angle", PI)
		if not direction is Vector3 or not direction.is_normalized() or not (angle is float or angle is int) or angle <= 0 or angle > PI:
			return false
	return true

func _init(service, op: String, grant: Dictionary, approve: Callable, request: Dictionary) -> void:
	_service = weakref(service)
	_purpose = op
	_scope = grant
	_approve = approve
	_requested = request.duplicate(true)

func revoke() -> void:
	_revoked = true
	_jobs.clear()
	_approve = Callable()

func _context() -> Dictionary:
	var service = _service.get_ref()
	if _revoked or service == null or not _approve.is_valid():
		return {}
	var ctx: Dictionary = service.context()
	if ctx.is_empty() or not ctx.point.has("at") or ctx.point.at > _scope.until:
		revoke()
		return {}
	# The issuing owner approval can expire before its deadline, e.g. incapacity.
	if _approve.call(_requested.duplicate(true)) != _scope:
		revoke()
		return {}
	return ctx

func _permit_cut(ctx: Dictionary, cut) -> bool:
	return cut is Dictionary and cut.get("at") is int and cut.get("seq") is int \
		and cut.get("run") == ctx.point.run and cut.at >= _scope.since \
		and cut.at <= ctx.point.at and cut.seq <= ctx.point.seq

func _observation(req: Dictionary) -> String:
	if not req.get("sense") in _scope.senses:
		return "forbidden"
	req.offset = _scope.get("offset", Vector3.ZERO)
	var heading: Vector3 = _scope.get("direction", Vector3.FORWARD)
	var cone: float = _scope.get("half_angle", PI)
	req.direction = req.get("direction", heading)
	req.half_angle = req.get("half_angle", cone)
	req.radius = req.get("radius", _scope.radius)
	req.spacing = req.get("spacing", 0.25)
	if not req.direction is Vector3 or not req.direction.is_normalized():
		return "invalid_request"
	for value in [req.radius, req.half_angle, req.spacing]:
		if not (value is float or value is int) or value <= 0:
			return "invalid_request"
	if req.radius > _scope.radius or req.half_angle > PI or (cone < PI and heading.angle_to(req.direction) + req.half_angle > cone + 0.000001):
		return "forbidden"
	if _scope.get("source_only", false) and not req.has("source"):
		return "forbidden"
	if req.has("source"):
		if not req.source is String or not _scope.get("sources", {}).get(req.source) is Dictionary:
			return "forbidden"
		var source: Dictionary = _scope.sources[req.source]
		if source.get("basis") != req.point or source.get("sense") != req.sense or not source.get("position") is Vector3 or req.has("through"):
			return "forbidden"
		req.source = source.position
	return ""

func _validate(ctx: Dictionary, req: Dictionary) -> String:
	if req.get("version") != ctx.version or not req.get("id") is String or req.id.is_empty():
		return "invalid_request"
	if req.get("actor") != _scope.actor or not req.get("exclude", []) is Array:
		return "forbidden"
	for id in req.get("exclude", []):
		if not id in _scope.get("exclude", []):
			return "forbidden"
	if not _permit_cut(ctx, req.get("point")):
		return "obsolete"
	if req.has("through"):
		if _purpose != "observe" or not _permit_cut(ctx, req.through):
			return "forbidden"
		if req.through.at < req.point.at or req.through.seq < req.point.seq:
			return "invalid_request"
	if not req.get("page_size", 128) is int or req.get("page_size", 128) < 1:
		return "invalid_request"
	if _purpose == "observe":
		return _observation(req)
	if not _scope.get("history", false) and req.point != ctx.point:
		return "obsolete"
	return ""

# A single geometry grant names the entire measured interval, not a
# reusable query over arbitrary entities. The scope is revoked by E4.
func operation(request: Dictionary) -> Dictionary:
	var ctx := _context()
	if ctx.is_empty() or _purpose not in ["overlap","sweep"] or request!=_scope.get("operation"): return {}
	if request.point!=ctx.point or request.actor!=_scope.actor or request.to>_scope.until: return {}
	var service = _service.get_ref()
	if service.synchronize()!="" or ctx.timeline.current.point!=request.point: return {}
	return preload("operation_window.gd").measure(ctx,request)

func observe(req: Dictionary) -> Dictionary:
	return _submit("observe", req)

func clearance(req: Dictionary) -> Dictionary:
	return _submit("clearance", req)

func overlap(req: Dictionary) -> Dictionary:
	return _submit("overlap", req)

func sweep(req: Dictionary) -> Dictionary:
	return _submit("sweep", req)

func _submit(op: String, original: Dictionary) -> Dictionary:
	if op != _purpose:
		return {"status": "forbidden"}
	var ctx := _context()
	if ctx.is_empty():
		return {"status": "obsolete"}
	if not Data.plain(original):
		return {"status": "invalid_request"}
	var request := original.duplicate(true)
	var issue := _validate(ctx, request)
	if not issue.is_empty():
		return {"status": issue}
	if _jobs.has(request.id):
		var prior: Dictionary = _jobs[request.id]
		if prior.request != request:
			return {"status": "invalid_request"}
		return {"status": prior.state if prior.state != "served" else "already_served", "id": request.id, "offset": prior.offset}
	var job := {"request": request, "offset": 0, "state": "pending"}
	_jobs[request.id] = job
	if request.get("defer", false):
		return {"status": "pending", "id": request.id}
	return resume_request(request.id)

func _compute(ctx: Dictionary, req: Dictionary) -> Dictionary:
	var timeline = ctx.timeline
	var loaded: Dictionary
	if _purpose == "observe" and req.has("through"):
		loaded = timeline.snapshot(req.point)
	else:
		if ctx.phase == "running" and req.point == ctx.point:
			var fault: String = timeline.advance()
			if not fault.is_empty():
				return {"status": "missing_basis", "source": fault.get_slice("/", 0)}
		loaded = timeline.at(req.point)
	if loaded.has("error"):
		return {"status": "obsolete" if loaded.error == "obsolete" else "missing_basis"}
	if _purpose != "observe":
		var result: Dictionary = Attempt.new(_scope, ctx.precision).execute(loaded.view, _purpose, req,ctx.moving_hosts,ctx.structure)
		if not result.has("status") and result.uncovered.is_empty():
			result.hold = Evidence.retain(loaded.view, req, result, _purpose, ctx.version)
		result.erase("moving_hosts")
		result.erase("ground")
		result.erase("structure_paths")
		return result
	var observer = Observation.new(req, ctx.precision, _scope.get("field",{}), ctx.models)
	observer.instant(loaded.view)
	if req.has("through"):
		var issue: String = timeline.walk(loaded.view, req.through, observer.during, observer.instant)
		if not issue.is_empty():
			return {"status": "missing_basis", "source": issue.get_slice("/", 0)}
	return observer.result()

# Continuations are single use, bound to the original request and cut.
func resume_request(id: String, offset := 0) -> Dictionary:
	var ctx := _context()
	if ctx.is_empty() or not _jobs.has(id):
		return {"status": "obsolete"}
	var job: Dictionary = _jobs[id]
	if job.state == "cancelled":
		return {"status": "cancelled"}
	if job.state == "served" or job.offset != offset:
		return {"status": "obsolete"}
	if ctx.phase != "running" and not (ctx.phase == "history" and _scope.get("history", false)):
		return {"status": "pending", "id": id}
	var req: Dictionary = job.request
	if _purpose != "observe" and not _scope.get("history", false) and req.point != ctx.point:
		job.state = "obsolete"
		job.erase("result")
		return {"status": "obsolete"}
	if not job.has("result"):
		job.result = _compute(ctx, req)
	var result: Dictionary = job.result
	var header := {"id": id, "purpose": _purpose, "point": req.point.duplicate(), "version": ctx.version,
		"through": req.get("through", req.point).duplicate(), "precision": ctx.precision.duplicate(),
		"resources": ctx.timeline.current.revision(), "actor": _scope.actor}
	if result.has("status"):
		if result.status == "missing_basis":
			header.coverage = {"start": 0, "end": 0, "ranges": [],
				"uncovered": [{"request": id, "whole_request": true, "reason": "missing_basis"}]}
		header.merge(result)
		job.state = "served"
		job.erase("result")
		return header
	var items: Array = result.items
	var end := offset + mini(items.size() - offset, req.get("page_size", 128))
	header.items = items.slice(offset, end).duplicate(true)
	header.coverage = {"start": offset, "end": end, "uncovered": result.uncovered.duplicate(true),
		"ranges": result.get("ranges", result.get("cuts", [])).duplicate(true)}
	if end < items.size():
		job.offset = end
		job.state = "partial"
		header.status = "partial"
		header.next = end
	else:
		header.status = "complete" if result.uncovered.is_empty() else "partial"
		for field in result:
			if not field in ["items", "uncovered", "ranges"]:
				header[field] = Data.copy(result[field])
		job.state = "served"
		job.erase("result")
	return header

func cancel(id: String) -> String:
	if not _jobs.has(id):
		return "obsolete"
	var job: Dictionary = _jobs[id]
	if job.state == "served":
		return "already_served"
	job.state = "cancelled"
	job.erase("result")
	return "cancelled"
