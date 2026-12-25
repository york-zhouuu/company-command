extends RefCounted
## G6. Perception content is frozen along with the geometry revision.
const SENSES := ["light", "sound", "vibration", "body"]
var _profiles := {}
var _skins := {}
var _materials := {}
var revision := ""

static func positive(x) -> bool:
	return (x is float or x is int) and is_finite(x) and x > 0

static func valid_profile(p: Dictionary) -> bool:
	for key in ["range", "precision", "spacing", "half_angle", "capture", "capacity", "mask_ratio"]:
		if not positive(p.get(key)):
			return false
	for key in ["period", "turn", "hold", "recovery"]:
		if not p.get(key) is int or p[key] <= 0:
			return false
	var load_value = p.get("scan_load", 0)
	if not (load_value is int or load_value is float) or not is_finite(load_value) or load_value < 0:
		return false
	if p.half_angle > PI or not p.get("eyes") is Dictionary or p.eyes.is_empty():
		return false
	for eye in p.eyes.values():
		if not eye is Vector3 or not eye.is_finite():
			return false
	if not p.get("channels") is Dictionary or p.channels.size() != SENSES.size() or not p.get("literacy", []) is Array:
		return false
	for name in SENSES:
		var channel = p.channels.get(name)
		if not channel is Dictionary or not channel.get("integration") is int or channel.integration < 0:
			return false
		if name == "body" and not positive(channel.get("feedback", 1.0)):
			return false
		for key in ["threshold", "cost", "resolution", "detail"]:
			if not positive(channel.get(key)):
				return false
	return true

func load_content(source: Dictionary) -> String:
	if source.is_empty():
		return ""
	if source.get("version") != 1 or not source.get("revision") is String or source.revision.is_empty():
		return "sensory_version"
	if not source.get("profiles") is Dictionary or not source.get("materials") is Dictionary or not source.get("skins") is Array:
		return "sensory_manifest"
	for id in source.profiles:
		if not source.profiles[id] is Dictionary or not valid_profile(source.profiles[id]):
			return "sensory_profile/" + str(id)
	for material in source.materials.values():
		if not material is Dictionary:
			return "medium"
		for sense in ["light", "sound", "vibration"]:
			var factor = material.get(sense)
			if not (factor is int or factor is float) or not is_finite(factor) or factor < 0 or factor > 1:
				return "transmission/" + sense
	for skin in source.skins:
		if not skin is Dictionary or not skin.get("id") is String or not skin.has("version") or not skin.get("parts") is Dictionary:
			return "surface_reference"
		var versions: Dictionary = _skins.get_or_add(skin.id, {})
		if versions.has(skin.version):
			return "duplicate_skin"
		for part in skin.parts.values():
			if not part is Dictionary or not source.materials.has(part.get("material")) or not part.get("features", []) is Array:
				return "surface_medium"
			for feature in part.get("features", []):
				if not feature is Dictionary or not feature.get("kind") in ["shape", "colour", "mark", "text", "opening", "edge", "landmark", "instrument","control"]:
					return "feature_kind"
				if not feature.get("value") is String or not positive(feature.get("size")) or not feature.get("requires", []) is Array:
					return "feature"
				if feature.kind=="control" and not feature.has_all(["center","normal"]): return "unlocated_control"
				if feature.has("center") and not feature.center is Vector3:
					return "feature_center"
				if not feature.get("exposure", 0) is int or feature.get("exposure", 0) < 0 or not positive(feature.get("contrast", 1)):
					return "feature_exposure"
				if feature.has("resolution") and not positive(feature.resolution):
					return "feature_resolution"
				if not feature.get("skill", "") is String:
					return "feature_skill"
				if feature.kind == "instrument" and feature.get("requires", []).is_empty():
					return "recognition_basis"
				if feature.has("normal") and (not feature.normal is Vector3 or not feature.normal.is_normalized()):
					return "feature_normal"
		versions[skin.version] = skin.parts.duplicate(true)
	_profiles = source.profiles.duplicate(true)
	_materials = source.materials.duplicate(true)
	revision = source.revision
	return ""

func profile(key: String) -> Dictionary:
	return _profiles.get(key, {}).duplicate(true)

func surface(geometry: Dictionary, part: String, sense: String, facing: bool) -> Dictionary:
	var skin: Dictionary = _skins.get(geometry.get("id"), {}).get(geometry.get("version"), {}).get(part, {})
	if geometry.has("solids"):
		skin = geometry.solids.get(part, {})
	if skin.is_empty() or not _materials.has(skin.get("material")):
		return {}
	var projection := {"transmission": _materials[skin.material][sense]}
	if facing and sense == "light":
		projection.features = skin.get("features", []).duplicate(true)
	return projection
