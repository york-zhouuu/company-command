extends RefCounted
## G3 probes are short-lived. Only the original interval and evidence survive a save.
var _issue: Callable
var _ports: Dictionary
var _actor: String
var _p: Dictionary
var _serial := 0
var _live := {}
var gaps := []
var coverage := []
var fault := ""

func _init(issue: Callable, ports: Dictionary, actor: String, profile: Dictionary) -> void:
	_issue = issue
	_ports = ports
	_actor = actor
	_p = profile

func cancel() -> void:
	for id in _live:
		_live[id].cancel(id)
		_live[id].revoke()
	_live.clear()

func _query(reader, grant: Dictionary, req: Dictionary) -> Dictionary:
	var auth: Dictionary = _ports.G3.call(reader, grant)
	if auth.status != "ok":
		return {"status": auth.status}
	var endpoint = auth.port
	_serial += 1
	req.id = str(_serial)
	req.version = 1
	req.actor = _actor
	_live[req.id] = endpoint
	var page: Dictionary = endpoint.observe(req)
	if page.status == "pending":
		page = endpoint.resume_request(req.id, 0)
	var all := []
	while page.status in ["partial", "complete"]:
		all.append_array(page.items)
		if not page.has("next"):
			page.items = all
			break
		page = endpoint.resume_request(req.id, page.next)
	if page.status == "pending":
		endpoint.cancel(req.id)
	endpoint.revoke()
	_live.erase(req.id)
	return page

func _take(reader, grant: Dictionary, query: Dictionary) -> Dictionary:
	var page := _query(reader, grant, query.duplicate(true))
	if page.status == "obsolete":
		page = _query(reader, grant, query.duplicate(true))
	if not page.status in ["complete", "partial"]:
		if page.status == "missing_basis" and query.point.at < reader.cursor().at:
			gaps.append({"at": query.point.at, "reason": "missing_basis", "sense": query.sense})
		else:
			fault = "G3/" + page.status
		return {}
	coverage.append({"from": query.point.at, "to": page.through.at, "sense": query.sense,
		"spacing": query.spacing, "ranges": page.coverage.ranges.size(), "status": page.status})
	return page

func vision(start: Dictionary, end: Dictionary) -> Array:
	var spans: Array = _ports.windows.call(_actor, start, end)
	if spans.is_empty():
		fault = "E2/missing_basis"
		return []
	var samples := []
	for span in spans:
		var reader = _issue.call({"actor": _actor, "basis": span[0]})
		if reader == null:
			fault = "E1/observer"
			return []
		var req := {"sense": "light", "point": span[0], "through": span[1], "spacing": _p.spacing}
		var data := _take(reader, {"sense": "light"}, req)
		if not data.is_empty() and not data.coverage.uncovered.is_empty():
			# A density gap needs shorter intervals. A missed surface needs finer spacing.
			for hole in data.coverage.uncovered:
				var left: Dictionary = span[0].duplicate()
				var right: Dictionary = span[1].duplicate()
				left.at = maxi(left.at, hole.get("from", left.at))
				right.at = mini(right.at, hole.get("to", right.at))
				if right.at < span[1].at:
					right.seq = left.seq
				var split := [left, right]
				if right.at - left.at > 1:
					var mid := left.duplicate()
					mid.at += (right.at - left.at) >> 1
					split.insert(1, mid)
				for i in range(1, split.size()):
					var refined := _take(reader, {"sense": "light"}, {"sense": "light", "point": split[i-1],
						"through": split[i], "spacing": _p.spacing * 0.5})
					if not refined.is_empty():
						gaps.append_array(refined.coverage.uncovered)
						_append(samples, refined, span[0].seq, false)
		if not data.is_empty():
			_append(samples, data, span[0].seq, data.coverage.uncovered.is_empty())
		reader.revoke()
		if not fault.is_empty():
			break
	return samples

func _append(samples: Array, page: Dictionary, seq: int, complete: bool) -> void:
	for part in page.items:
		for sample in part.samples:
			if sample.basis.seq != seq:
				continue
			var cut: Dictionary = sample.basis.duplicate()
			cut.at = sample.at
			samples.append({"cut": cut, "sample": sample, "surface": [part.candidate, part.part], "complete": complete})

func path(reader, item: Dictionary, point: Dictionary) -> Dictionary:
	var grant := {"sense": item.kind, "ref": item.ref, "basis": point}
	var req := {"sense": item.kind, "point": point, "source": "signal", "spacing": _p.spacing}
	var page := _take(reader, grant, req)
	if page.is_empty():
		return {}
	gaps.append_array(page.coverage.uncovered)
	if page.sources.is_empty():
		return {}
	var ray: Dictionary = page.sources[0]
	if ray.has("missing_medium"):
		gaps.append({"at": point.at, "reason": "missing_medium", "sense": item.kind})
		return {}
	return ray
