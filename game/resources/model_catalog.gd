extends RefCounted

const BASE := "mac-mlx-text-v1"
const DUAL := "mac-mlx-coreml-text-v2"
var _default := BASE
var _releases := {}

static func _seal(value) -> void:
	if value is Dictionary:
		for key in value: _seal(value[key])
	elif value is Array:
		for item in value: _seal(item)
	else: return
	value.make_read_only()

func freeze() -> String:
	if OS.get_name() != "macOS" or Engine.get_architecture_name() != "arm64": return "model/platform"
	var home := OS.get_data_dir().path_join("Company Command/Inference")
	var selector := home.path_join("default")
	if FileAccess.file_exists(selector):
		var choice := FileAccess.get_file_as_string(selector).strip_edges()
		if choice in [BASE,DUAL]: _default = choice
	for id in [BASE,DUAL]:
		_releases[id] = _inspect(id,home.path_join(id))
	_seal(_releases)
	return ""

func _inspect(id: String, root: String) -> Dictionary:
	var profile := "res://inference/" + id + ".json"
	if not FileAccess.file_exists(profile): return {"error":"model/missing_profile"}
	var raw := FileAccess.get_file_as_bytes(profile)
	var spec = JSON.parse_string(raw.get_string_from_utf8())
	var protocol := 1 if id == BASE else 2
	if not spec is Dictionary or spec.get("id") != id or spec.get("protocol") != protocol:
		return {"error":"model/missing_profile"}
	var marker := FileAccess.open(root.path_join("installed.json"),FileAccess.READ)
	if marker == null or marker.get_length() != raw.size() or marker.get_buffer(raw.size()) != raw:
		return {"error":"model/installation"}
	var python := root.path_join("runtime/bin/python3")
	var worker := root.path_join("worker.py")
	if not FileAccess.file_exists(python) or FileAccess.get_sha256(worker) != spec.worker:
		return {"error":"model/runtime"}
	for use in spec.models:
		for name in spec.models[use].sha256:
			if not FileAccess.file_exists(root.path_join(use).path_join(name)):
				return {"error":"model/missing/" + use}
	# Large assets are digested off the game thread by the selected worker before load.
	var aux := {}
	if protocol == 2:
		worker = root.path_join("channel.py")
		if FileAccess.get_sha256(worker) != spec.channel: return {"error":"model/channel"}
		var folder := root.path_join("aux")
		if DirAccess.dir_exists_absolute(folder):
			aux = spec.auxiliary
			for name in aux.assets:
				var file := folder.path_join(name)
				if not FileAccess.file_exists(file) or (name in ["origin.json","auxiliary.dylib"] and FileAccess.get_sha256(file) != aux.assets[name]):
					aux = {}
					break
	return {"id":id,"version":FileAccess.get_sha256(profile),"worker":worker,"python":python,
		"models":spec.models,"limits":spec.limits,"routes":spec.routes,"optional":spec.optional,
		"remote":spec.remote,"protocol":protocol,"auxiliary":aux}

func select_bundle(reference: Dictionary) -> Dictionary:
	if reference.is_empty(): return _releases.get(_default,{"error":"model/unavailable"})
	var exact: Dictionary = _releases.get(reference.get("id"),{})
	if exact.has("error"): return exact
	if not exact.has("version") or reference != {"id":exact.id,"version":exact.version}:
		return {"error":"model/original_version_required"}
	return exact
