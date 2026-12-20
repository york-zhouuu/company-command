extends RefCounted
## A grant and its G3 continuation never leave the physical side.
var _grants
var _issue: Callable
var _other: Callable
var _kind: String

func _init(grants, clearance: Callable, other: Callable, purpose: String) -> void:
	_grants = grants
	_issue = clearance
	_other = other
	_kind = purpose

func request(point: Dictionary, motion: Dictionary, party: Dictionary, profile: Dictionary, purpose: String) -> Dictionary:
	var req := {"id": JSON.stringify([motion.id, motion.generation, motion.from, motion.to, purpose]),
		"version": 1, "point": point, "actor": motion.actor, "samples": motion.samples,
		"participants": motion.get("participants", []), "together": motion.get("together", {}),
		"others": motion.get("others", {}), "payloads": party.payloads, "exclude": party.exclude}
	var scope := {"purpose": purpose, "actor": req.actor, "since": point.at, "until": motion.to,
		"radius": profile.radius, "exclude": req.exclude, "geometries": [],
		"subjects": req.participants + req.others.keys()}
	for payload in req.payloads:
		scope.geometries.append(payload.geometry)
	if purpose == "clearance":
		req.merge({"step": profile.step, "distance": profile.distance, "sections": profile.sections})
	elif purpose != _kind:
		return {"status": "forbidden"}
	var issue := _issue if purpose == "clearance" else _other
	var port = _grants.acquire(issue, purpose, scope)
	if port == null:
		return {"status": "forbidden"}
	var answer := _read(port, purpose, req)
	_grants.release(purpose, port)
	return answer

static func _read(port, purpose: String, req: Dictionary) -> Dictionary:
	var page: Dictionary = port.call(purpose, req)
	var items := []
	if page.status == "pending":
		page = port.resume_request(req.id, 0)
	while page.status in ["partial", "complete"]:
		if page.get("id") != req.id or page.get("version") != 1 or page.get("point") != req.point or page.get("purpose") != purpose or page.get("actor") != req.actor:
			return {"status": "obsolete"}
		if page.coverage.start != items.size():
			return {"status": "missing_basis"}
		items.append_array(page.items)
		if not page.has("next"):
			page.items = items
			if not page.coverage.uncovered.is_empty():
				page.status = "partial"
			elif not page.has("hold"):
				return {"status": "missing_basis"}
			return page
		if page.next <= page.coverage.start or page.next != items.size():
			return {"status": "missing_basis"}
		page = port.resume_request(req.id, page.next)
	return {"status": page.status, "source": page.get("source", "G3")}
