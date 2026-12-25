extends RefCounted
## The reader only lives for one batch of named facts at one published cut.
const Rules = preload("rules.gd")
const Track = preload("../world/trajectory.gd")
var _issue: Callable
var _grants
var cut: Dictionary
var rows := {}
var fault := ""

func _init(issue: Callable, grants, point: Dictionary) -> void:
	_issue = issue
	_grants = grants
	cut = point

func load_rows(ids: Array, fields: Array) -> bool:
	if ids.is_empty():
		return true
	var port = _grants.acquire(_issue, "facts", {"version": 3, "ids": ids, "since": cut.at, "until": cut.at})
	if port == null:
		fault = "forbidden"
		return false
	if port.cursor() != cut:
		fault = "obsolete"
	else:
		for id in ids:
			var view: Dictionary = port.read(id, fields, cut)
			if view.status != "present":
				fault = "missing_basis" if view.status == "missing_basis" else "obsolete"
				break
			rows.get_or_add(id, {}).merge(view.facts, true)
	_grants.release("facts", port)
	return fault.is_empty()

func _world_frame(knot: Dictionary) -> Transform3D:
	var frame := Transform3D(knot.get("basis",Basis.IDENTITY),knot.point)
	var host: String = knot.get("host","")
	while not host.is_empty():
		if not rows.get(host,{}).has("placement"):
			fault = "missing_basis"
			return Transform3D.IDENTITY
		var place: Dictionary = rows[host].placement
		frame = Transform3D(place.get("basis",Basis.IDENTITY),place.point) * frame
		host = place.get("host","")
	return frame

func group(motion: Dictionary, profile: Dictionary) -> Dictionary:
	var roots: Array = [motion.actor] + motion.get("participants", [])
	var todo := roots.duplicate()
	var mass := [0, 0]
	var blocks := []
	var visited := {}
	var moving := {}
	var people := 0
	var fields := ["kind", "placement", "members", "mass", "mobility", "pose", "body_limits", "stress_limits", "geometry"]
	while not todo.is_empty():
		var current := todo
		todo = []
		if not load_rows(current, fields):
			return {}
		for id in current:
			if visited.has(id):
				continue
			visited[id] = true
			var row: Dictionary = rows[id]
			var traits: Dictionary = row.get("mobility", {})
			var weight := Rules.span(row.get("mass"))
			if traits.has("stock_mass"):
				if not load_rows([id], ["stock"]) or not row.has("stock"):
					fault = "missing_basis"
					return {}
				weight = Rules.add(weight, traits.stock_mass * row.stock)
			mass = Rules.add(mass, weight)
			if id in roots:
				if not traits.has("methods") or not row.has("pose"):
					fault = "missing_basis"
					return {}
				var passive: bool = motion.get("passive","")==id
				if not passive and not motion.method in traits.methods:
					blocks.append("move")
				people += int(row.kind == "person" and not passive)
				for field in ["body_limits", "stress_limits"]:
					for constraint in row.get(field, {}).values():
						if not passive:
							blocks.append_array(constraint.blocks)
				var path: Array = motion.samples if id == motion.actor else motion.get("together", {}).get(id, [])
				if not Track.valid(path) or path.front().at != motion.from or path.back().at != motion.to or Track.placement(path.front()) != row.placement:
					fault = "obsolete"
					return {}
				for knot in path:
					if knot.get("pose", row.pose) != row.pose:
						fault = "transition_required"
						return {}
				moving[id] = {} if passive else traits
			for child in row.get("members", []):
				if not visited.has(child) and not child in todo:
					todo.append(child)
	for root in moving:
		var needs: Array = moving[root].get("requirements", {}).get(motion.method, [])
		for need in needs:
			var part: String = need.get("part", root)
			if not visited.has(part):
				blocks.append("move")
				continue
			var field := "functions" if rows[part].kind == "device" else "hull"
			if not load_rows([part], [field]):
				fault = "missing_basis"
				return {}
			var modes: Dictionary = rows[part].get(field,{})
			if field=="hull": modes = modes.get("uses",{})
			if not modes.has(need.function):
				fault = "missing_basis"
				return {}
			var available = modes[need.function] if field=="functions" else modes[need.function].available
			if available != true:
				blocks.append("move")
	var exclude := []
	for root in roots:
		var host: String = rows[root].placement.get("host", "")
		while not host.is_empty() and not exclude.has(host):
			if not load_rows([host], ["placement"]):
				return {}
			exclude.append(host)
			host = rows[host].placement.get("host", "")
	var cargo_paths := {}
	var cargo: Array = motion.get("cargo", [])
	for item in cargo:
		if visited.has(item.id):
			continue
		if not load_rows([item.id], ["kind", "mass", "mobility", "geometry", "pose", "placement", "members"]):
			return {}
		var thing: Dictionary = rows[item.id]
		if thing.kind == "person":
			fault = "invalid_cargo"
			return {}
		if thing.placement.has("host") or not thing.has("geometry"):
			fault = "obsolete"
			return {}
		# A loose shared object travels as one real body. Its initial pose
		# must already match the actual handoff. Attached items came via members.
		var chain := carried_path(motion,item,thing.placement,_world_frame)
		if chain.is_empty() or not fault.is_empty():
			fault = "displaced_cargo"
			return {}
		cargo_paths[item.id] = chain
		visited[item.id] = true
		mass = Rules.add(mass, thing.get("mass"))
		if thing.get("mobility",{}).has("stock_mass"):
			if not load_rows([item.id],["stock"]) or not thing.has("stock"):
				fault = "missing_basis"
				return {}
			mass = Rules.add(mass,thing.stock * thing.mobility.stock_mass)
		todo.append_array(thing.get("members", []))
	while not todo.is_empty():
		var item = todo.pop_back()
		if visited.has(item):
			continue
		if not load_rows([item], ["mass", "members", "stock", "mobility"]):
			return {}
		visited[item] = true
		var load_row: Dictionary = rows[item]
		mass = Rules.add(mass, load_row.get("mass"))
		if load_row.get("mobility", {}).has("stock_mass"):
			if not load_row.has("stock"):
				fault = "missing_basis"
				return {}
			mass = Rules.add(mass, load_row.stock * load_row.mobility.stock_mass)
		todo.append_array(load_row.get("members", []))
	var actor: Dictionary = rows[motion.actor]
	var party := {"kind": actor.kind, "pose": actor.pose, "people": people, "mass": mass, "method": motion.method,
		"formation": motion.formation, "direction": motion.direction, "blocks": blocks, "cargo_paths": cargo_paths,
		"units": motion.get("units", 1), "turning": false, "exclude": exclude}
	var approach: Vector3 = motion.samples.front().get("basis", Basis.IDENTITY).z
	for knot in motion.samples:
		if not approach.is_equal_approx(knot.get("basis", Basis.IDENTITY).z):
			party.turning = true
	if profile.has("max_spacing"):
		for path in motion.get("together", {}).values():
			for knot in motion.samples + path:
				var a := Track.interpolate(motion.samples, knot.at)
				var b := Track.interpolate(path, knot.at)
				var first: Vector3 = a.point
				var second: Vector3 = b.point
				if a.get("host") != b.get("host"):
					if a.has("host"):
						first = _world_frame(a).origin
					if b.has("host"):
						second = _world_frame(b).origin
					if not fault.is_empty():
						return {}
				if first.distance_to(second) > profile.max_spacing:
					blocks.append("move")
	return party

static func carried_path(motion: Dictionary,item: Dictionary,placement: Dictionary,resolve: Callable) -> Array:
	var chain := []
	# Project the original knots before slicing. A scheduler boundary is
	# never an extra turn of the carried object.
	var carrier: Array = motion.get("carrier_samples",motion.samples)
	for knot in carrier:
		var frame = resolve.call(knot)
		if not frame is Transform3D: return []
		var transform: Transform3D = frame * item.local
		var sample := {"point": transform.origin, "at": knot.at}
		if placement.has("basis") or transform.basis != Basis.IDENTITY:
			sample.basis = transform.basis
		chain.append(sample)
	chain = Track.section(chain,motion.from,motion.to)
	if not placement.point.is_equal_approx(chain.front().point) or not placement.get("basis", Basis.IDENTITY).is_equal_approx(chain.front().get("basis", Basis.IDENTITY)):
		return []
	chain[0] = placement.duplicate(true)
	chain[0].at = motion.from
	return chain
