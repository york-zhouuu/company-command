extends RefCounted
## Authored dimensions are metres, masses kg. Layer intervals are fractions
## of an oriented member. Empty intervals must be authored as voids.
const Catalog = preload("geometry_catalog.gd")
var data = {}
var revision = ""

func freeze(source: Dictionary, sensory: Dictionary) -> String:
	if source.is_empty():
		return ""
	if source.get("version") != 1 or not source.get("revision") is String or source.revision.is_empty():
		return "building_kit_version"
	for field in ["cell", "precision", "sample", "mass_step","gravity","rest_speed","energy_step"]:
		if not Catalog._length(source.get(field)):
			return "scale/" + field
	if source.cell < source.precision or not source.get("block") is int or source.block < 1:
		return "lattice"
	if not source.get("materials") is Dictionary or not source.get("members") is Dictionary:
		return "building_manifest"
	for name in source.materials:
		var m = source.materials[name]
		if not m is Dictionary or not m.get("medium") is String or not sensory.get("materials", {}).has(m.medium):
			return "medium/" + str(name)
		for k in ["density", "bearing", "bond", "stiffness", "span", "overhang", "work", "failure_seconds", "failure_ratio"]:
			if not Catalog._length(m.get(k)):
				return "material/" + name + "/" + k
		if not m.get("friction") is float or m.friction < 0 or m.failure_ratio <= 1.0:
			return "response/"+name
		for trigger in m.get("signals",{}):
			if not trigger in ["strain","cut","break","travel","impact","settle"]:
				return "unknown_signal/"+name
			for sense in m.signals[trigger]:
				var profile = m.signals[trigger][sense]
				if not sense in ["sound","vibration","light"] or not profile is Dictionary or not Catalog._length(profile.get("radius")) or not profile.get("data") is Dictionary:
					return "signal/"+name
		var last = -1.0
		for pair in m.get("curve", []):
			if not pair is Array or pair.size() != 2 or pair[0] <= last or pair[1] < 0 or pair[1] > 1:
				return "capacity_curve/" + name
			last = pair[0]
		if m.has("curve") and (last != 1 or m.curve[0] != [0, 0]):
			return "curve_endpoints/" + name
	for name in source.members:
		var spec = source.members[name]
		if not spec is Dictionary or not spec.get("axis") in [0, 1, 2] or not spec.get("layers") is Array:
			return "member/" + str(name)
		var total = 0.0
		for layer in spec.layers:
			if not layer is Dictionary or not Catalog._length(layer.get("share")) or not source.materials.has(layer.get("material")):
				return "layer/" + name
			total += layer.share
		if not is_equal_approx(total, 1.0):
			return "layer_extent/" + name
		for size in spec.get("sizes", []):
			if not size is Vector3 or not positive(size):
				return "member_size/" + name
	data = source.duplicate(true)
	revision = source.revision
	return ""

static func positive(v: Vector3) -> bool:
	return minf(v.x, minf(v.y,v.z)) > 0

func strata(profile: String, box: AABB) -> Array:
	if not data.members.has(profile) or not positive(box.size):
		return []
	var spec: Dictionary = data.members[profile]
	if spec.has("sizes") and not box.size in spec.sizes:
		return []
	var axis: int = spec.axis
	var cursor = box.position[axis]
	var result = []
	for layer in spec.layers:
		var region = box
		region.position[axis] = cursor
		region.size[axis] *= layer.share
		if layer.has("thickness") and absf(region.size[axis] - layer.thickness) > data.precision:
			return []
		cursor = region.end[axis]
		result.append({"box": region, "material": layer.material, "layer": result.size(), "damage": 0.0})
	return result

static func slice_key(piece: Dictionary,index: int) -> String:
	return str(piece.layer)+"/"+str(index)

func geometry(id: String, pieces: Array, sequence: int, hinge := {}) -> Dictionary:
	var parts = {}
	for piece in pieces:
		var mat: Dictionary = data.materials[piece.material]
		var key := slice_key(piece,parts.size())
		var features: Array = mat.get("features",[]).filter(func(f): return f.kind!="control")
		for face in hinge.get("controls",{}).values():
			var region: AABB = piece.box.intersection(face.box)
			if not region.has_volume(): continue
			features.append({"kind":"control","value":face.label,"center":region.get_center(),"normal":face.normal,
				"area":region,"size":face.box.size.length(),"exposure":face.get("exposure",0)})
		parts[key] = {"box": piece.box, "material": mat.medium, "layer": piece.layer,
			"features": features, "uses": mat.get("uses", ["physical","light","sound","vibration"])}
	return {"id": id, "version": revision + "/" + str(sequence), "physical": not parts.is_empty(),
		"uses": [] if parts.is_empty() else ["light","sound","vibration"], "solids": parts}
