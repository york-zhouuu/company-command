extends RefCounted
## Moving pieces shadow the static positions only for this interval.
const Space = preload("index.gd")
var view
var begin: int
var end: int
var paths: Dictionary
var changed := {}
var missing := []
var _temporary := {}
var _children: Dictionary

func _init(index, curves: Dictionary, first: int, last: int, patch: Dictionary = {}) -> void:
	view = index
	begin = first
	end = last
	paths = curves
	_children = view.children
	if not patch.is_empty():
		_children = view.children.duplicate()
		for id in patch:
			var parent: String = view.rows.get(id, {}).get("placement", {}).get("host", "")
			var next_parent: String = patch[id].get("placement", {}).get("host", "") if patch[id].get("present", true) else ""
			if parent == next_parent:
				continue
			if _children.has(parent):
				_children[parent] = _children[parent].duplicate()
				_children[parent].erase(id)
			if not next_parent.is_empty():
				_children[next_parent] = _children.get(next_parent, {}).duplicate()
				_children[next_parent][id] = true
	changed = view.subtree(curves.keys() + patch.keys())
	for id in changed:
		if not patch.get(id, {}).get("present", true):
			continue
		var result: Dictionary = view.moving(id, curves, first, last, patch)
		if result.status != "ok":
			missing.append({"from": first, "to": last, "source": result.status})
		else:
			_temporary[id] = result.parts

	for id in view.mouths:
		var gate: Dictionary = view.mouths[id]
		if not gate.has("local") or not changed.has(gate.source): continue
		var links: Array = view.chain(gate.source,paths,first,last,patch)
		if links.is_empty(): continue
		changed[id] = true
		_temporary[id] = [view.aperture(id,gate,links)]

func subtree(roots: Array) -> Dictionary:
	return Space.descendants(roots, _children)

static func intervals(first: int, last: int, curves: Dictionary, extra: Array = []) -> Array:
	var times := {}
	times[first] = true
	times[last] = true
	for curve in curves.values():
		for knot in curve:
			if knot.at > first and knot.at < last:
				times[knot.at] = true
	for t in extra:
		if t > first and t < last:
			times[t] = true
	var sorted := times.keys()
	sorted.sort()
	var pairs := []
	if first == last:
		pairs.append([first, first])
	for i in range(1, sorted.size()):
		pairs.append([sorted[i - 1], sorted[i]])
	# A pose selected at the final knot applies at the knot itself. It has
	# no duration in the preceding segment and must not be swept backwards.
	if first < last:
		for curve in curves.values():
			if curve.size() >= 2 and curve.back().at == last and curve.back().has("pose") and curve.back().pose != curve[-2].get("pose"):
				pairs.append([last, last])
				break
	return pairs

func pieces(id: String) -> Array:
	return _temporary.get(id, []) if changed.has(id) else view.parts.get(id, [])

func near(box: AABB, purpose: String, excluded: Dictionary) -> Array:
	var candidates: Array = view.nearby(box)
	for id in _temporary:
		if not id in candidates:
			candidates.append(id)
	var out := []
	for id in candidates:
		if excluded.has(id):
			continue
		for piece in pieces(id):
			if purpose in piece.shape.uses and Space.meets(box, piece.box):
				out.append(piece)
	return out

func path_of(id: String) -> Array:
	return view.chain(id, paths, begin, end)

func ratio(at: int) -> float:
	return 0.0 if end == begin else clampf(float(at - begin) / (end - begin), 0.0, 1.0)
