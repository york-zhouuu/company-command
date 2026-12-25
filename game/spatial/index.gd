extends RefCounted
## One published cut. The grid stores entity IDs, never mutable world objects.
const Catalog = preload("../resources/geometry_catalog.gd")
const Track = preload("../world/trajectory.gd")
const CELL := 8.0
const MAX_BUCKETS := 512
var point := {}
var changed_at := 0
var _prior_change := -1
var _changed_bounds := []
var rows := {}
var children := {}
var parts := {}
var bounds := {}
var _static := {}
var _dynamic := {}
var _wide := {}
var _keys := {}
var regions: Callable
var mouths := {}
var _catalog

func _init(catalog) -> void:
	_catalog = catalog

func revision() -> String:
	return _catalog.revision()

static func _cells(box: AABB) -> Array:
	var lo := Vector3i((box.position / CELL).floor())
	var hi := Vector3i((box.end / CELL).floor())
	var size := hi - lo + Vector3i.ONE
	if size.x * float(size.y) * size.z > MAX_BUCKETS:
		return []
	var keys := []
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				keys.append(Vector3i(x, y, z))
	return keys

func _remove(id: String) -> void:
	if not _keys.has(id):
		return
	var grid: Dictionary = _static if _keys[id].fixed else _dynamic
	for key in _keys[id].cells:
		grid[key].erase(id)
		if grid[key].is_empty():
			grid.erase(key)
	_keys.erase(id)
	_wide.erase(id)
	parts.erase(id)
	bounds.erase(id)

func _put(id: String, pieces: Array) -> void:
	if pieces.is_empty():
		return
	parts[id] = pieces
	var box: AABB = pieces.front().box
	for piece in pieces:
		box = box.merge(piece.box)
	bounds[id] = box
	var fixed: bool = rows[id].geometry.get("static", false)
	var grid: Dictionary = _static if fixed else _dynamic
	var keys := _cells(box)
	_keys[id] = {"fixed": fixed, "cells": keys}
	if keys.is_empty():
		_wide[id] = true
	for key in keys:
		if not grid.has(key):
			grid[key] = {}
		grid[key][id] = true

static func meets(a: AABB, b: AABB) -> bool:
	return a.position.x <= b.end.x and a.end.x >= b.position.x \
		and a.position.y <= b.end.y and a.end.y >= b.position.y \
		and a.position.z <= b.end.z and a.end.z >= b.position.z

func nearby(box: AABB) -> Array:
	var keys := _cells(box)
	var possible := _wide.duplicate()
	if keys.is_empty():
		possible = bounds
	else:
		for key in keys:
			possible.merge(_static.get(key, {}))
			possible.merge(_dynamic.get(key, {}))
	var ids := []
	for id in possible:
		if meets(box, bounds[id]):
			ids.append(id)
	ids.sort()
	return ids

func attach(id: String, row: Dictionary) -> void:
	var parent: String = row.get("placement",{}).get("host","")
	if not parent.is_empty() and row.get("present",true):
		children.get_or_add(parent,{})[id] = true

func subtree(roots: Array) -> Dictionary:
	return descendants(roots, children)

static func descendants(roots: Array, links: Dictionary) -> Dictionary:
	var result := {}
	var pending := roots.duplicate()
	while not pending.is_empty():
		var id = pending.pop_back()
		if result.has(id):
			continue
		result[id] = true
		pending.append_array(links.get(id, {}).keys())
	return result

# A changed child is a root itself, so the old closure also covers all newly
# attached descendants. Build the whole replacement before touching the grid.
func aperture(id: String, gate: Dictionary, links := []) -> Dictionary:
	var box: AABB = gate.get("local",gate.region)
	var shape := Catalog._shape({"shape":"box","size":box.size},1.0)
	if shape.is_empty(): return {}
	shape.uses = ["aperture"]
	var path: Array = links.duplicate()
	if path.is_empty() and gate.has("local"): path.append([gate.frame,gate.frame])
	var offset := Transform3D(Basis.IDENTITY,box.get_center())
	path.append([offset,offset])
	var start := transform(path,0.0)
	var finish := transform(path,1.0)
	var bound := motion(path,shape.extent)
	var bounds := AABB(start*shape.points[0],Vector3.ZERO)
	for vertex in shape.points: bounds = bounds.expand(start*vertex).expand(finish*vertex)
	return {"entity":id,"part":"passage","shape":shape,"path":path,"speed":bound.speed,"turn":bound.turn,
		"start":start,"finish":finish,"box":bounds.grow(bound.turn),"source":gate.source,"axis":gate.axis,"capacity":gate.capacity}

func apply(cut: Dictionary, entities: Dictionary) -> String:
	var affected := subtree(entities.keys())
	var openings: Dictionary = regions.call(cut,affected.keys()) if regions.is_valid() else {}
	var replacement := {}
	for id in affected:
		var row: Dictionary = entities.get(id, rows.get(id, {}))
		if not row.get("present", true):
			continue
		var built := moving(id, {}, cut.at, cut.at, entities)
		if built.status != "ok":
			return built.status + "/" + id
		replacement[id] = built.parts
		if openings.has(id):
			var boundary := aperture(id,openings[id])
			if boundary.is_empty(): return "invalid_opening/"+id
			replacement[id].append(boundary)
	_prior_change = changed_at if not point.is_empty() else -1
	_changed_bounds.clear()
	for id in affected:
		if _prior_change >= 0 and bounds.has(id):
			_changed_bounds.append(bounds[id])
		_remove(id)
	for id in entities:
		var old_parent: String = rows.get(id, {}).get("placement", {}).get("host", "")
		if children.has(old_parent):
			children[old_parent].erase(id)
			if children[old_parent].is_empty():
				children.erase(old_parent)
		var row: Dictionary = entities[id]
		if not row.get("present", true):
			rows.erase(id)
			continue
		rows[id] = row
		attach(id,row)
	for id in affected: mouths.erase(id)
	mouths.merge(openings)
	for id in replacement:
		_put(id, replacement[id])
		if _prior_change >= 0 and bounds.has(id):
			_changed_bounds.append(bounds[id])
	point = cut.duplicate()
	changed_at = cut.seq
	return ""

# Missing an intermediate revision requires the full local comparison.
func changed_near(area: AABB, after: int) -> bool:
	if after >= changed_at:
		return false
	if after < 0 or _prior_change < 0 or after < _prior_change:
		return true
	return _changed_bounds.any(func(box): return meets(area,box))

static func _frame(sample: Dictionary) -> Transform3D:
	return Transform3D(sample.get("basis", Basis.IDENTITY), sample.point)

# Local transforms are evaluated from root to leaf, including rotation of
# an ancestor's offset. Only interpolate inside a single frame and pose span.
func chain(id: String, paths: Dictionary, begin: int, end: int, patch: Dictionary = {}) -> Array:
	var links := []
	var visited := {}
	while not id.is_empty():
		var row: Dictionary = patch.get(id, rows.get(id, {}))
		if visited.has(id) or not row.get("present", true) or not row.has("placement"):
			return []
		visited[id] = true
		var a: Dictionary = row.placement
		var b := a
		if paths.has(id):
			var path: Array = paths[id]
			if path.is_empty():
				return []
			if begin >= path.front().at and end <= path.back().at:
				a = Track.interpolate(path, begin)
				b = Track.interpolate(path, end)
			elif begin >= path.back().at:
				a = path.back()
				b = a
			elif end > path.front().at:
				return []
		if not a.get("point") is Vector3 or not b.get("point") is Vector3 or not Catalog.rigid(a.get("basis", Basis.IDENTITY)) or not Catalog.rigid(b.get("basis", Basis.IDENTITY)):
			return []
		links.push_front([_frame(a), _frame(b)])
		id = a.get("host", "")
	return links

static func transform(links: Array, ratio: float) -> Transform3D:
	var frame := Transform3D.IDENTITY
	for pair in links:
		var first: Transform3D = pair[0]
		var last: Transform3D = pair[1]
		frame = frame * (first if first == last else Transform3D(first.basis.slerp(last.basis, ratio), first.origin.lerp(last.origin, ratio)))
	return frame

static func motion(links: Array, extent: float) -> Dictionary:
	# Bound the travel of every point on this part, including points far
	# from the pivot of a turning carrier. Translation-only bounds are tight.
	var radius := extent
	var speed := 0.0
	var turn := 0.0
	for i in range(links.size() - 1, -1, -1):
		var a: Transform3D = links[i][0]
		var b: Transform3D = links[i][1]
		var angle := 0.0
		if a.basis != b.basis:
			var relative := a.basis.get_rotation_quaternion().inverse() * b.basis.get_rotation_quaternion()
			angle = 2.0 * atan2(Vector3(relative.x, relative.y, relative.z).length(), absf(relative.w))
		turn += radius * angle
		speed += a.origin.distance_to(b.origin) + radius * angle
		radius += maxf(a.origin.length(), b.origin.length())
	return {"speed": speed, "turn": turn}

func forms(id: String, ref: Dictionary, pose: String, links: Array) -> Dictionary:
	if links.is_empty():
		return {"status": "missing_transform"}
	var resolved: Dictionary = _catalog.resolve(ref, pose)
	if resolved.status != "ok":
		return {"status": "geometry_" + resolved.status}
	var pieces := []
	for shape in resolved.parts:
		var path := links.duplicate()
		path.append([shape.local, shape.local])
		var bound := motion(path, shape.extent)
		var start := transform(path, 0.0)
		var finish := transform(path, 1.0)
		var box := AABB(start * shape.points[0], Vector3.ZERO)
		for vertex in shape.points:
			box = box.expand(start * vertex).expand(finish * vertex)
		pieces.append({"entity": id, "part": shape.id, "shape": shape, "path": path,
			"speed": bound.speed, "turn": bound.turn, "start": start, "finish": finish,
			"box": box.grow(shape.radius + bound.turn + 0.00001)})
	return {"status": "ok", "parts": pieces}

func moving(id: String, paths: Dictionary, begin: int, end: int, patch: Dictionary = {}) -> Dictionary:
	var row: Dictionary = patch.get(id, rows.get(id, {}))
	if not row.has("geometry"):
		return {"status": "missing_geometry"}
	var pose: String = row.get("pose", "")
	if paths.has(id) and not paths[id].is_empty():
		var path: Array = paths[id]
		if begin >= path.front().at:
			pose = Track.interpolate(path, mini(begin, path.back().at)).get("pose", pose)
	return forms(id, row.geometry, pose, chain(id, paths, begin, end, patch))
