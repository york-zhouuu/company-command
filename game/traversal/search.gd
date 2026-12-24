extends RefCounted
## A serializable, resumable multi-label search over a single personal account.
const Rules = preload("rules.gd")

static func _covers(a: Dictionary, b: Dictionary) -> bool:
	if a.time.is_empty() != b.time.is_empty():
		return false
	if not a.time.is_empty() and (a.time[0] > b.time[0] or a.time[1] > b.time[1]):
		return false
	for key in ["requires", "unknown"]:
		for item in a[key]:
			if not item in b[key]:
				return false
	return true

static func _prior(a: Dictionary, b: Dictionary) -> bool:
	if a.time.is_empty() != b.time.is_empty():
		return b.time.is_empty()
	if not a.time.is_empty():
		for i in 2:
			if a.time[i] != b.time[i]:
				return a.time[i] < b.time[i]
	return a.order < b.order

static func _insert(work: Dictionary, label: Dictionary) -> void:
	var key := JSON.stringify([label.node, label.party, label.branch, label.via])
	var bucket: Array = work.labels.get_or_add(key, [])
	for existing in bucket:
		if _covers(existing, label):
			return
	for old in bucket.duplicate():
		if _covers(label, old):
			bucket.erase(old)
			work.open.erase(old)
			work.routes.erase(old)
			work.frontier.erase(old)
	bucket.append(label)
	work.open.insert(work.open.bsearch_custom(label, _prior), label)

# Each cell is one explicitly known convex patch. Only the named anchors
# share this fact. Adjacent coordinates alone never join rooms or floors.
static func _cell(work: Dictionary, nodes: Dictionary, area: Dictionary) -> bool:
	if not area.get("anchors") is Array or not area.get("bounds") is AABB or not area.has("source"):
		return false
	for id in area.anchors:
		var n: Dictionary = nodes.get(id, {})
		if not n.get("point") is Vector3 or not area.bounds.has_point(n.point):
			return false
		if n.get("frame") != area.get("frame") or n.get("floor") != area.get("floor"):
			return false
	for a in area.anchors:
		for b in area.anchors:
			if a == b or nodes[a].get("frontier", false):
				continue
			var segment: Vector3 = nodes[b].point - nodes[a].point
			var error: float = nodes[a].get("error", 0) + nodes[b].get("error", 0)
			var edge := area.duplicate(true)
			edge.erase("anchors")
			edge.merge({"id": JSON.stringify([area.id, a, b]), "from": a, "to": b,
				"direction": segment.normalized(), "distance": [maxf(segment.length() - error, 0.0), segment.length() + error]}, true)
			work.edges[a].append(edge)
	return true

static func begin(req: Dictionary) -> Dictionary:
	var view: Dictionary = req.material
	var nodes: Dictionary = view.get("nodes", {})
	var work := {"edges": {}, "open": [], "labels": {}, "routes": [], "frontier": [],
		"unlocated": [], "blocked": [], "expanded": 0, "targets": []}
	for id in nodes:
		if not id is String or not nodes[id] is Dictionary or not nodes[id].has("source"):
			return {}
		work.edges[id] = []
		if id == req.goal or req.goal in nodes[id].get("aliases", []):
			work.targets.append(id)
	for edge in view.get("edges", []):
		if not edge is Dictionary or not edge.get("id") is String or not edge.has("source") or not nodes.has(edge.get("from")):
			return {}
		if not nodes.has(edge.get("to")) or edge.get("conjecture", false):
			work.unlocated.append(edge)
			continue
		work.edges[edge.from].append(edge)
	for area in view.get("areas", []):
		if not area is Dictionary or not area.has("id") or not _cell(work, nodes, area):
			return {}
	for id in work.edges:
		work.edges[id].sort_custom(func(a, b): return a.id < b.id)
	if nodes.has(req.start):
		_insert(work, {"node": req.start, "party": req.party, "time": [0,0], "branch": {},
			"requires": [], "unknown": [], "legs": [], "order": "", "via": ""})
	return work

static func _expand(label: Dictionary, edge: Dictionary, req: Dictionary, profiles: Dictionary, work: Dictionary) -> bool:
	var branch: Dictionary = label.branch.duplicate()
	for token in edge.get("claims", {}):
		if branch.has(token) and branch[token] != edge.claims[token]:
			return false
		branch[token] = edge.claims[token]
	if edge.id in req.get("forbidden", []) or edge.to in req.get("forbidden", []):
		work.blocked.append({"edge": edge.id, "reason": ["restriction"]})
		return false
	var party: Dictionary = label.party.duplicate(true)
	var changes := []
	for field in ["pose", "formation", "method", "payload", "people", "mass", "speeds"]:
		if edge.get("change", {}).has(field) and party.get(field) != edge.change[field]:
			if not field in req.get("changes", []):
				return false
			changes.append({"field": field, "value": edge.change[field]})
			party[field] = edge.change[field]
	var profile: Dictionary = profiles.get(party.method, {})
	if profile.is_empty():
		work.unlocated.append({"edge": edge.id, "missing": "method"})
		return false
	party.turning = party.has("direction") and edge.has("direction") and party.direction != edge.direction
	if edge.has("direction"):
		party.direction = edge.direction
	else:
		party.erase("direction")
	var conditions := Rules.evaluate(profile, party, edge)
	if not conditions.blocked.is_empty():
		work.blocked.append({"edge": edge.id, "reason": conditions.blocked, "source": edge.source})
		return false
	conditions.requires.append_array(changes)
	if edge.get("doubt", false) or edge.get("until", req.at) < req.at or edge.has("claims"):
		conditions.unknown.append("evidence")
	if not edge.has("direction") and profile.turn > 0:
		conditions.unknown.append("approach")
	var duration := Rules.duration(profile, party, edge, conditions.requires)
	if duration.is_empty():
		conditions.unknown.append("duration")
	var next: Dictionary = label.duplicate(true)
	next.branch = branch
	next.node = edge.to
	next.party = party
	next.time = Rules.add(label.time, duration)
	next.order += JSON.stringify([edge.id])
	if next.via.is_empty():
		next.via = edge.id
	next.legs.append({"id": edge.id, "from": edge.from, "to": edge.to, "direction": edge.get("direction"),
		"source": edge.source, "method": party.method, "revision": profile.revision, "time": duration,
		"requires": conditions.requires, "unknown": conditions.unknown, "limits": edge.get("limits", {})})
	for field in ["requires", "unknown"]:
		for item in conditions[field]:
			var note := {"edge": edge.id, "condition": item}
			if not note in next[field]:
				next[field].append(note)
	_insert(work, next)
	return true

static func advance(work: Dictionary, req: Dictionary, profiles: Dictionary, budget: int) -> Dictionary:
	var count := 0
	while not work.open.is_empty() and count < budget:
		var current: Dictionary = work.open.pop_front()
		count += 1
		work.expanded += 1
		if current.node in work.targets:
			work.routes.append(current)
			continue
		var onward := false
		if not req.material.nodes[current.node].get("frontier", false):
			for edge in work.edges[current.node]:
				if _expand(current, edge, req, profiles, work):
					onward = true
		if not onward and not current.legs.is_empty():
			work.frontier.append(current)
	var complete: bool = work.open.is_empty()
	var status := "partial"
	if complete:
		status = "no_known_route"
		if not req.material.nodes.has(req.start) or work.targets.is_empty():
			status = "unlocated"
		elif not work.routes.is_empty():
			status = "routes"
		elif not work.frontier.is_empty():
			status = "known_prefix"
	var choices: Array = work.routes.duplicate()
	if req.get("preference") == "fewest_changes":
		choices.sort_custom(func(a, b): return a.requires.size() < b.requires.size() if a.requires.size() != b.requires.size() else _prior(a, b))
	else:
		choices.sort_custom(_prior)
	return {"status": status, "routes": choices, "frontier": work.frontier, "blocked": work.blocked,
		"basis": req.material, "targets": work.targets, "unlocated": work.unlocated,
		"coverage": {"complete": complete, "expanded": work.expanded}, "limits": req.get("limits", {})}

# Reconstruct only a selected series of connections. The original query
# constraints still apply. No second search or physical-space query.
static func chosen(req: Dictionary, profiles: Dictionary, choice: Dictionary) -> Dictionary:
	var graph := begin(req)
	if graph.is_empty() or graph.open.is_empty() or not choice.get("legs") is Array: return {}
	var label: Dictionary = graph.open.pop_front()
	var anchors: Array = [label.node]
	for leg in choice.legs:
		if not leg is Dictionary or label.node!=leg.get("from") or req.material.nodes[label.node].get("frontier",false): return {}
		var matches: Array = graph.edges[label.node].filter(func(edge):
			return edge.id==leg.get("id") and edge.to==leg.get("to") and edge.source==leg.get("source"))
		if matches.size()!=1 or not _expand(label,matches.front(),req,profiles,graph): return {}
		if graph.open.size()!=1: return {}
		label = graph.open.pop_front()
		if label.legs.back()!=leg: return {}
		anchors.append(label.node)
	if label!=choice: return {}
	var nodes := []
	var usable := 0
	var bounded := true
	for id in anchors:
		var anchor: Dictionary = req.material.nodes[id]
		var node := {"id":id,"source":anchor.source}
		for field in ["point","frame","floor","error","frontier","doubt","stale"]:
			if anchor.has(field): node[field] = anchor[field]
		var exit = anchor.get("exit_zone")
		if exit is String and exit!="": node.exit_zone = exit
		bounded = bounded and node.get("frame")=="world" and node.get("point") is Vector3 and node.point.is_finite()
		if bounded and not nodes.is_empty():
			var edge: Dictionary = label.legs[nodes.size()-1]
			bounded = edge.requires.is_empty() and edge.method==req.party.method
			if bounded: usable += 1
		nodes.append(node)
	var selected := {"nodes":nodes,"legs":label.legs,"unknown":label.unknown,"requires":label.requires,
		"usable":usable,"method":req.party.method,"formation":req.party.get("formation","")}
	if bounded and label.node in graph.targets and nodes.back().has("exit_zone"):
		selected.exit_zone = nodes.back().exit_zone
	return selected
