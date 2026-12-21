extends RefCounted
## Final publication review. E2 identifies contributions and checks their
## ownership. G3 receives only projected changes, never permission to publish.
const Span = preload("span.gd")
const Motion = preload("motion.gd")
const Track = preload("../world/trajectory.gd")
const Evidence = preload("basis.gd")
var _view
var _precision: Dictionary
var _rules: int
var _changes := {}
var _paths := {}
var _groups := {}
var _final
var _invalid := {}
var _transitions := {}
var _sweeps := {}

func _init(view, precision: Dictionary, version: int) -> void:
	_view = view
	_precision = precision
	_rules = version

func evaluate(queries: Array, proposals: Array) -> Dictionary:
	var now: int = _view.point.at
	for proposal in proposals:
		_groups[proposal.key] = proposal
		for id in proposal.patch:
			if not _changes.has(id):
				_changes[id] = _view.rows.get(id, {}).duplicate()
			_changes[id].merge(proposal.patch[id], true)
		for id in proposal.paths:
			var path: Array = proposal.paths[id]
			if not Track.valid(path) or not _view.rows.has(id) or path.back().at != now \
					or Track.placement(path.front()) != _view.rows[id].placement:
				_invalid[proposal.key] = "obsolete_geometry"
				continue
			_paths[id] = path
	_final = Span.new(_view, {}, now, now, _changes)
	# A partner may witness a seat change in this same atomic group.
	# Each declaration still has to pass its own path and target checks.
	for query in queries:
		var key = query.get("group",query.key)
		var request = query.request
		if not request is Dictionary or not request.has("samples") or not request.get("target") is Dictionary or request.target.is_empty():
			continue
		var actor = request.get("actor")
		var row: Dictionary = _changes.get(actor,{})
		if _groups.get(key,{}).get("paths",{}).get(actor) == request.samples and request.target == row.get("placement") and request.get("pose") == row.get("pose"):
			_transitions.get_or_add(key,{})[actor] = true
	var replies := {}
	for query in queries:
		var coverage := {"at": now, "requests": [], "resources": _view.revision()}
		var issue: String = _invalid.get(query.get("group", query.key), "")
		if issue.is_empty():
			issue = _check(query, coverage)
		replies[query.key] = {"key": query.key, "point": _view.point.duplicate(),
			"version": _rules, "coverage": coverage, "status": issue if not issue.is_empty() else "clear"}
	return replies

func _check(query: Dictionary, coverage: Dictionary) -> String:
	var group: Dictionary = _groups.get(query.get("group", query.key), {})
	if group.is_empty() or not query.request is Dictionary or query.request.is_empty():
		return "missing_geometry"
	var request: Dictionary = query.request
	var subject = request.get("actor", request.get("item", request.get("subject")))
	if not subject is String or not group.patch.has(subject):
		return "missing_geometry"
	var original: Dictionary = _view.rows.get(subject, {})
	if original.is_empty() or not original.has("placement"):
		return "missing_geometry"
	var target: Dictionary = _changes[subject]
	coverage.actor = subject
	coverage.group = group.key
	coverage.precision = _precision.duplicate()
	if not request.get("target", {}) is Dictionary or not request.get("pose", "") is String or not request.get("holds", []) is Array:
		return "missing_geometry"
	for held in request.get("holds", []):
		if not held is Dictionary:
			return "missing_geometry"
		var failure := Evidence.recheck(_view, held, subject, _rules, _paths, _final, _changes, _transitions.get(group.key,{}))
		if not failure.is_empty():
			return failure
		coverage.requests.append({"id": held.id, "purpose": held.purpose, "basis": held.point, "ranges": held.ranges})
	if request.has("samples"):
		if not request.samples is Array or request.samples != group.paths.get(subject) or request.get("from") != request.samples.front().at or request.get("to") != _view.point.at:
			return "obsolete_geometry"
		if request.get("target", {}).is_empty() and Track.placement(request.samples.back()) != target.placement:
			return "obsolete_geometry"
	elif request.has("item") and request.get("from") != original.placement:
		return "obsolete_geometry"
	if not request.get("target", {}).is_empty() and request.target != target.get("placement"):
		return "obsolete_geometry"
	if not request.get("pose", "").is_empty() and request.pose != target.get("pose"):
		return "obsolete_geometry"
	if not _final.missing.is_empty():
		return "missing_geometry"
	if not _sweeps.has(group.key):
		var issue := _sweep(group,coverage)
		if coverage.requests.is_empty():
			issue = "missing_geometry"
		_sweeps[group.key] = {"key":query.key,"issue":issue}
	else:
		coverage.sweep = _sweeps[group.key].key
	return _sweeps[group.key].issue

func _sweep(group: Dictionary, coverage: Dictionary) -> String:
	# A replacement may move both the installed and the displaced original.
	# Check every affected physical root, even if the request names only one.
	for id in group.patch:
		var patch: Dictionary = group.patch[id]
		if not (patch.has("placement") or patch.has("pose") or patch.has("geometry")):
			continue
		if not _changes[id].get("present", true):
			continue
		if not _changes[id].get("geometry", {}).get("physical", false) and not group.paths.has(id):
			continue
		var issue := _movement(id, group, coverage)
		if not issue.is_empty():
			return issue
	return ""

func _movement(id: String, group: Dictionary, coverage: Dictionary) -> String:
	var now: int = _view.point.at
	var start := now
	var path: Array = group.paths.get(id, [])
	var search := Motion.new(_precision)
	var others: Dictionary = _view.subtree(_paths.keys())
	var area := []
	if not path.is_empty():
		start = path.front().at
		for region in Span.intervals(start, now, _paths):
			var span = Span.new(_view, _paths, region[0], region[1])
			_scan(search, span, id, {}, others, area)
	# Discrete changes of attachment are checked at the destination, never
	# interpolated across coordinate frames. Simultaneous arrivals count.
	_scan(search, _final, id, _changes, _final.changed, area)
	coverage.requests.append({"subject": id, "from": start, "to": now, "bounds": area})
	if not search.gaps.is_empty() or area.is_empty():
		return "missing_geometry"
	for hit in search.hits:
		if hit.state == "overlap":
			return "spatial_conflict"
		if hit.state == "uncertain":
			return "uncertain_geometry"
	return ""

func _scan(search, span, id: String, patch: Dictionary, others: Dictionary, area: Array) -> void:
	var ignored := {}
	var row: Dictionary = patch.get(id, _view.rows.get(id, {}))
	# A mounted part may occupy the interior of its host. This never
	# excludes other occupants or independent objects next to the socket.
	var host: String = row.get("placement", {}).get("host", "")
	while not host.is_empty() and not ignored.has(host):
		ignored[host] = true
		host = patch.get(host, _view.rows.get(host, {})).get("placement", {}).get("host", "")
	for child in span.subtree([id]):
		for piece in span.pieces(child):
			if "physical" in piece.shape.uses:
				area.append(piece.box)
	search.scan(span, [id], ignored, others)
