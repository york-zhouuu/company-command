extends RefCounted
## G6 owns source units, axes, revisions and resource lifetimes. No engine
## objects from a resource are exposed to the simulation or loaded as code.
const Values = preload("../world/contract.gd")
const FORMAT := 1
var _assets := {}
var _manifest := {}
var _revision := ""
var _closed := false

func install(_issue: Callable, _channel, content: Dictionary, _restoring: bool) -> String:
	if content.get("format", FORMAT) != FORMAT or not content.get("assets", []) is Array:
		return "unsupported_geometry_catalog"
	for source in content.get("assets", []):
		if not source is Dictionary:
			return "invalid_asset"
		var asset: Dictionary = source
		if source.has("file"):
			var path = source.file
			if not path is String or not path.begins_with("res://") or path.simplify_path() != path or not path.ends_with(".g6"):
				return "invalid_resource_path"
			var file := FileAccess.open(path, FileAccess.READ)
			if file == null:
				return "missing_resource/" + path
			var value = file.get_var(false)
			if not value is Dictionary or not Values.plain(value) or value.get("id") != source.get("id") or value.get("version") != source.get("version"):
				return "wrong_resource/" + path
			asset = value
		var issue := _register(asset)
		if not issue.is_empty():
			return issue + "/" + str(source.get("id", ""))
	var hash_state := HashingContext.new()
	hash_state.start(HashingContext.HASH_SHA256)
	hash_state.update(var_to_bytes(_manifest))
	_revision = hash_state.finish().hex_encode()
	return ""

# The spatial index may resolve shapes and retain the revision it used.
# Installation, restoration and teardown remain with G6.
class Lookup:
	var _catalog: WeakRef

	func _init(catalog) -> void:
		_catalog = weakref(catalog)

	func resolve(ref: Dictionary, pose: String) -> Dictionary:
		var source = _catalog.get_ref()
		return source.resolve(ref,pose) if source != null else {"status":"obsolete"}

	func revision() -> String:
		var source = _catalog.get_ref()
		return source.revision() if source != null else ""

	func capture() -> Dictionary:
		var source = _catalog.get_ref()
		return source.capture() if source != null else {}

func lookup() -> Lookup:
	return Lookup.new(self)

func revision() -> String:
	return _revision

static func rigid(frame) -> bool:
	if not frame is Basis or not frame.is_finite():
		return false
	return frame.determinant() > 0 and frame.is_equal_approx(frame.orthonormalized())

static func _length(value) -> bool:
	return (value is float or value is int) and value > 0 and is_finite(value)

static func _indices(asset: Dictionary) -> bool:
	return asset.get("id") is String and not asset.id.is_empty() and (asset.get("version") is int or asset.get("version") is String) and not str(asset.version).is_empty()

func _register(asset: Dictionary) -> String:
	if not _indices(asset) or not asset.get("parts") is Array or asset.parts.is_empty():
		return "invalid_definition"
	var id: String = asset.id
	if _assets.get(id, {}).has(asset.version):
		return "duplicate_version"
	var scale_m = asset.get("meters_per_unit", 1.0)
	var axes = asset.get("axes", Basis.IDENTITY)
	var pivot = asset.get("origin", Vector3.ZERO)
	if not _length(scale_m) or not rigid(axes) or not pivot is Vector3:
		return "invalid_coordinate_frame"
	var parts := {}
	for raw in asset.parts:
		if not raw is Dictionary or not raw.get("id") is String or raw.id.is_empty() or parts.has(raw.id):
			return "invalid_part"
		if not raw.get("uses", []) is Array or not raw.get("poses", []) is Array or not raw.get("mutable", false) is bool:
			return "invalid_variant"
		for label in raw.get("uses", []) + raw.get("poses", []):
			if not label is String or label.is_empty():
				return "invalid_label"
		var local = raw.get("local", Transform3D.IDENTITY)
		if not local is Transform3D or not rigid(local.basis):
			return "invalid_transform"
		var form := _shape(raw, scale_m)
		if form.is_empty():
			return "invalid_shape/" + raw.id
		form.id = raw.id
		form.poses = raw.get("poses", []).duplicate()
		form.uses = raw.get("uses", []).duplicate()
		form.mutable = raw.get("mutable", false)
		form.local = Transform3D(axes * local.basis, axes * ((local.origin - pivot) * scale_m))
		parts[raw.id] = form
	if not _assets.has(id):
		_assets[id] = {}
		_manifest[id] = {}
	_assets[id][asset.version] = parts
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(asset))
	_manifest[id][asset.version] = digest.finish().hex_encode()
	return ""

# Compact convex descriptions. Closed solids require consistent coplanar
# supporting faces. An open triangle is a two-sided surface.
static func _shape(raw: Dictionary, scale_m: float) -> Dictionary:
	var points := []
	var faces := []
	var radius := 0.0
	match raw.get("shape"):
		"box":
			var size = raw.get("size")
			if not size is Vector3 or size.x <= 0 or size.y <= 0 or size.z <= 0:
				return {}
			var half_size: Vector3 = size * (scale_m * 0.5)
			for i in 8:
				points.append(half_size * Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1))
			faces = [[0, 4, 6, 2], [1, 3, 7, 5], [0, 1, 5, 4], [2, 6, 7, 3], [0, 2, 3, 1], [4, 5, 7, 6]]
		"sphere", "capsule":
			if not _length(raw.get("radius")):
				return {}
			radius = raw.radius * scale_m
			if raw.shape == "capsule":
				if not _length(raw.get("span")):
					return {}
				var half_axis: Vector3 = Vector3.UP * (raw.span * scale_m * 0.5)
				points = [-half_axis, half_axis]
			else:
				points = [Vector3.ZERO]
		"convex", "triangle":
			if not raw.get("points") is Array:
				return {}
			for vertex in raw.points:
				if not vertex is Vector3:
					return {}
				points.append(vertex * scale_m)
			if raw.shape == "triangle":
				if points.size() != 3:
					return {}
				faces = [[0, 1, 2]]
			else:
				if points.size() < 4 or not raw.get("faces") is Array or raw.faces.size() < 4:
					return {}
				faces = raw.faces.duplicate(true)
		_:
			return {}
	var center := Vector3.ZERO
	var extent := 0.0
	for v in points:
		center += v
		extent = maxf(extent, v.length())
	center /= points.size()
	var normals := []
	var links := {}
	for face in faces:
		if not face is Array or face.size() < 3:
			return {}
		for i in face:
			if not i is int or i < 0 or i >= points.size():
				return {}
		var start: Vector3 = points[face[0]]
		var side: Vector3 = points[face[1]] - start
		var n := side.cross(points[face[2]] - start).normalized()
		if n == Vector3.ZERO:
			return {}
		if n.dot(center - start) > 0:
			n = -n
		if faces.size() > 1 and n.dot(start - center) <= 0:
			return {}
		for v in points:
			if n.dot(v - start) > 0.00001:
				return {}
		for j in face.size():
			var a: int = face[j]
			var b: int = face[(j + 1) % face.size()]
			if a == b or absf(n.dot(points[a] - start)) > 0.00001:
				return {}
			var edge := Vector2i(mini(a, b), maxi(a, b))
			links[edge] = links.get(edge, 0) + 1
		normals.append(n)
	if faces.size() > 1:
		for count in links.values():
			if count != 2:
				return {}
	if points.size() == 2:
		links[Vector2i(0, 1)] = 1
	return {"points": points, "faces": faces, "normals": normals, "edges": links.keys(),
		"radius": radius, "extent": extent + radius, "center": center}

func resolve(ref: Dictionary, pose: String) -> Dictionary:
	if _closed:
		return {"status": "obsolete"}
	if not ref.get("physical") is bool or not ref.get("uses") is Array or not ref.has("version"):
		return {"status": "invalid_reference"}
	if "physical" in ref.uses and not ref.physical:
		return {"status": "invalid_reference"}
	if not ref.physical and ref.uses.is_empty():
		return {"status": "ok", "parts": [], "kind": "node" if ref.get("node", false) else "decoration"}
	if ref.has("solids"):
		return _solids(ref)
	if not _indices(ref) or not _assets.get(ref.id, {}).has(ref.version):
		return {"status": "missing_basis"}
	var parts: Dictionary = _assets[ref.id][ref.version]
	var disabled = ref.get("disabled", [])
	var transforms = ref.get("transforms", {})
	if not disabled is Array or not transforms is Dictionary:
		return {"status": "invalid_variant"}
	for key in disabled + transforms.keys():
		if not parts.has(key) or not parts[key].mutable:
			return {"status": "invalid_variant"}
	var chosen := []
	var recognized := false
	for key in parts:
		var form: Dictionary = parts[key]
		if not form.poses.is_empty() and not pose in form.poses:
			continue
		recognized = true
		if key in disabled:
			continue
		var copy := form.duplicate(true)
		if transforms.has(key):
			var local = transforms[key]
			if not local is Transform3D or not rigid(local.basis):
				return {"status": "invalid_transform"}
			copy.local = local
		var allowed: Array = ref.uses.duplicate()
		if ref.physical:
			allowed.append("physical")
		if copy.uses.is_empty():
			copy.uses = allowed
		else:
			copy.uses = copy.uses.filter(func(label): return label in allowed)
		if not copy.uses.is_empty():
			chosen.append(copy)
	if not recognized or (chosen.is_empty() and disabled.is_empty()):
		return {"status": "missing_basis"}
	return {"status": "ok", "parts": chosen, "kind": "geometry"}

# The device contact model uses local volume, not merely an asset ID.
# Omit zero-volume patches without discarding them for other G3 purposes.
static func contact_boxes(parts: Array) -> Dictionary:
	var regions := {}
	for part in parts:
		if "physical" not in part.uses: continue
		var box := AABB(part.points.front(),Vector3.ZERO)
		for p in part.points: box = box.expand(p)
		box = box.grow(part.radius)
		if box.has_volume(): regions[part.id] = part.local*box
	return regions

func device_coverage(ref: Dictionary,pose: String) -> bool:
	var forms := resolve(ref,pose)
	return forms.get("status")=="ok" and not contact_boxes(forms.parts).is_empty()

func capture() -> Dictionary:
	return {"format": FORMAT, "manifest": _manifest.duplicate(true)}

func restore(state: Dictionary) -> bool:
	return state == capture()

func close() -> void:
	_closed = true
	_assets.clear()
	_manifest.clear()

# Inline, immutable versions live in the world segment that published them.
static func _solids(ref: Dictionary) -> Dictionary:
	var result := []
	var pieces: Dictionary = ref.solids
	if ref.has("aperture"):
		pieces = pieces.duplicate()
		var label := "aperture"
		while pieces.has(label): label += "/"
		pieces[label] = {"box":ref.aperture,"uses":["aperture"]}
	for key in pieces:
		var part: Dictionary = pieces[key]
		var box: AABB = part.box
		var form := _shape({"shape":"box", "size":box.size}, 1.0)
		if form.is_empty():
			return {"status":"invalid_solid"}
		form.id = key
		form.uses = part.uses.duplicate()
		form.local = Transform3D(Basis.IDENTITY, box.get_center())
		form.mutable = false
		form.poses = []
		result.append(form)
	return {"status":"ok","parts":result,"kind":"geometry"}
