extends RefCounted
## G3 probes are short-lived. Only the original interval and evidence survive a save.
var _ports: Dictionary
var _reader
var _spans: Array
var _closed_before: int
var _p: Dictionary
var gaps := []
var coverage := []
var fault := ""

func _init(reader, ports: Dictionary, profile: Dictionary, spans: Array, closed_before: int) -> void:
	_closed_before = closed_before
	_reader = reader
	_ports = ports
	_p = profile
	_spans = spans

func cancel() -> void:
	if _reader!=null: _ports.finish.call(_reader)
	_reader = null

func _take(reader, grant: Dictionary, query: Dictionary) -> Dictionary:
	var page: Dictionary = _ports.G3.call(reader,grant,query)
	if page.status == "obsolete":
		page = _ports.G3.call(reader,grant,query)
	if not page.status in ["complete", "partial"]:
		if page.status == "missing_basis" and query.get("through",query.point).at < _closed_before:
			gaps.append({"at": query.point.at, "reason": "missing_basis", "sense": query.sense})
			if query.has("source"): return {"closed_gap":true}
		else:
			fault = "G3/" + page.status
		return {}
	coverage.append({"from": query.point.at, "to": page.through.at, "sense": query.sense,
		"spacing": query.spacing, "ranges": page.coverage.count, "status": page.status})
	return page

func vision() -> Array:
	var samples := []
	for span in _spans:
		var req := {"sense":"light","point":span[0],"through":span[1],"spacing":_p.spacing}
		var data := _take(_reader,{"sense":"light"},req)
		if not data.is_empty():
			for next in data.refinements:
				var refined := _take(_reader,{"sense":"light"},next)
				if not refined.is_empty():
					gaps.append_array(refined.coverage.uncovered)
					_append(samples,refined,span[0].seq,false)
			_append(samples,data,span[0].seq,data.coverage.uncovered.is_empty())
		if not fault.is_empty(): break
	return samples

func _append(samples: Array, page: Dictionary, seq: int, complete: bool) -> void:
	for part in page.items:
		for sample in part.samples:
			if sample.basis.seq != seq:
				continue
			var cut: Dictionary = sample.basis.duplicate()
			cut.at = sample.at
			samples.append({"cut": cut, "sample": sample, "surface": [part.track], "complete": complete})

func path(reader, item: Dictionary, point: Dictionary) -> Dictionary:
	var grant := {"sense": item.kind, "ref": item.ref, "basis": point}
	var req := {"sense": item.kind, "point": point, "source": "signal", "spacing": _p.spacing}
	var page := _take(reader, grant, req)
	if page.is_empty() or page.has("closed_gap"): return page
	gaps.append_array(page.coverage.uncovered)
	if page.sources.is_empty():
		return {}
	return page.sources[0]
