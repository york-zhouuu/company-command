extends RefCounted
## G6. Only the installed release and the product lock determine the paths.
const PROFILE := "res://inference/mac-mlx-text-v1.json"
var _bundle := {}

static func _seal(value) -> void:
	if value is Dictionary:
		for key in value: _seal(value[key])
	elif value is Array:
		for item in value: _seal(item)
	else: return
	value.make_read_only()

func freeze() -> String:
	if OS.get_name() != "macOS" or Engine.get_architecture_name() != "arm64":
		return "model/platform"
	var raw := FileAccess.get_file_as_bytes(PROFILE)
	var spec = JSON.parse_string(raw.get_string_from_utf8())
	if not spec is Dictionary or spec.get("id") != "mac-mlx-text-v1" or spec.get("protocol") != 1:
		return "model/missing_profile"
	var root := OS.get_data_dir().path_join("Company Command/Inference").path_join(str(spec.id))
	var installed := FileAccess.open(root.path_join("installed.json"), FileAccess.READ)
	if installed == null or installed.get_length() != raw.size() or installed.get_buffer(raw.size()) != raw:
		return "model/installation"
	var worker := root.path_join("worker.py")
	var python := root.path_join("runtime/bin/python3")
	if not FileAccess.file_exists(python) or FileAccess.get_sha256(worker) != spec.worker:
		return "model/runtime"
	for use in spec.models:
		for name in spec.models[use].sha256:
			if not FileAccess.file_exists(root.path_join(use).path_join(name)):
				return "model/missing/" + use + "/" + name
	_bundle = {"id":spec.id,"version":FileAccess.get_sha256(PROFILE),"worker":worker,
		"python":python,"models":spec.models,"limits":spec.limits,"routes":spec.routes,
		"optional":spec.optional,"remote":spec.remote,"protocol":int(spec.protocol)}
	_seal(_bundle)
	return ""

func select_bundle(reference: Dictionary) -> Dictionary:
	if _bundle.is_empty(): return {"error":"model/unavailable"}
	if not reference.is_empty() and reference != {"id":_bundle.id,"version":_bundle.version}:
		return {"error":"model/original_version_required"}
	return _bundle
