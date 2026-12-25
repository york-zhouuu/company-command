extends RefCounted
## G3 uses E2's cursor and projected commits only. History never rewinds live.
const Space = preload("index.gd")
const VERSION := 2
const BATCH := 128
var regions: Callable
var current
var problem := ""
var _catalog
var _facts

func open(facts, catalog) -> String:
	_facts = facts
	_catalog = catalog
	var loaded := snapshot(facts.cursor())
	problem = loaded.get("error", "")
	if problem.is_empty():
		current = loaded.view
	return problem

func snapshot(point: Dictionary) -> Dictionary:
	var reply: Dictionary = _facts.spatial_snapshot(point)
	if reply.status != "ok":
		return {"error": reply.status}
	if reply.point != point or reply.version != VERSION:
		return {"error": "unsupported_projection"}
	var view = Space.new(_catalog)
	view.regions = regions
	var issue: String = view.apply(point, reply.entities)
	return {"view": view} if issue.is_empty() else {"error": issue}

func advance() -> String:
	var target: Dictionary = _facts.cursor()
	if target == current.point:
		return problem
	problem = walk(current, target)
	return problem

func at(point: Dictionary) -> Dictionary:
	if current.point == point:
		return {"view": current}
	return snapshot(point)

# Consumers of an interval see the continuous segment first, then the
# complete committed cut (including any instantaneous detach/pose change).
func walk(view, through: Dictionary, segment := Callable(), committed := Callable()) -> String:
	while view.point != through:
		var start: Dictionary = view.point
		var reply: Dictionary = _facts.spatial_changes(start, through, BATCH)
		if not reply.status in ["ok", "partial"]:
			return reply.status
		if reply.point == start or reply.through != through:
			return "missing_basis"
		for entry in reply.changes:
			if segment.is_valid() and view.point.at < entry.point.at:
				segment.call(view, entry.point, entry.paths)
			var issue: String = view.apply(entry.point, entry.entities)
			if not issue.is_empty():
				return issue
			if committed.is_valid():
				committed.call(view)
		if view.point != reply.point:
			if segment.is_valid() and view.point.at < reply.point.at:
				segment.call(view, reply.point, {})
			view.point = reply.point.duplicate()
	return ""

func close() -> void:
	if _facts != null:
		_facts.revoke()
	_facts = null
	_catalog = null
	current = null

func body_sweep(paths: Dictionary, begin: int, end: int, tolerance: float, structures := {}) -> Dictionary:
	if paths.is_empty() or not current.rows.has_all(paths.keys()):
		return {"error":"missing_body"}
	var sweep = preload("structure_sweep.gd").new(_catalog,current.point,current.rows,paths,tolerance,current)
	var curves := paths.duplicate()
	curves.merge(structures)
	return sweep.measure(curves,paths.keys(),begin,end)
