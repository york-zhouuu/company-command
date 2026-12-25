extends RefCounted
## Application lifetime. Only installed definitions can select a scene.
const Scenario = preload("../scenario/entry.gd")
const Vault = preload("../runtime/vault.gd")
const DIRECTORY := "res://content/"
const PREFS := Vault.HISTORY+"client/preferences"
const PROFILE := "apple-unified-v1"
const MIB := 1048576
const SYSTEM := 2048 * MIB
const FREE := 1024 * MIB
const SHELL := 128 * MIB
const NODE_BYTES := 65536
const BATCH := 64 * MIB
var _catalog := {}
var _bad := false
var _jobs := {}
var _assets := {}
var _occupied := SHELL
var _limit := 0

func _init() -> void:
	var memory: int = OS.get_memory_info().get("physical",-1)
	var models := 0
	for profile in [preload("model_catalog.gd").BASE,preload("model_catalog.gd").DUAL]:
		var config = JSON.parse_string(FileAccess.get_file_as_string("res://inference/"+profile+".json"))
		if not config is Dictionary or not config.get("limits") is Dictionary: return
		var bound := int(config.limits.get("bytes",0))
		if bound<=0: return
		models = maxi(bound,models)
	_limit = maxi(0,memory - SYSTEM - FREE - models)

func preferences() -> Dictionary:
	var result := Vault.probe(PREFS)
	if result.has("absent"): return {}
	return result.get("value",{"error":"invalid_preferences"})

func save_preferences(value: Dictionary) -> Error:
	return Vault._write(PREFS,value,true)

func _read(file: String) -> Dictionary:
	var envelope := Vault.probe(file)
	var row: Dictionary = envelope.get("value",{})
	if row.get("format")!=1 or not row.get("content") is Dictionary or not row.get("start",0) is int or row.get("start",0)<0: return {}
	var description := Scenario.describe(row.content)
	if description.is_empty() or not row.get("layers") is Array: return {}
	var expected = row.content.modules.E1.get("display_digest","")
	if expected=="":
		expected = Vault.probe(DIRECTORY+description.key+".ccbinding").get("value",{}).get("display_digest","")
	if expected!=Scenario.scene_key({"start":row.get("start",0),"layers":row.layers}): return {}
	var paths := {}
	for layer in row.layers:
		if not layer is Dictionary or not layer.get("name") is String or not layer.get("required") is bool: return {}
		if not layer.get("peak") is int or layer.peak<=0 or layer.peak>BATCH: return {}
		if not layer.get("sha256") is String or layer.sha256.length()!=64 or not layer.sha256.is_valid_hex_number(): return {}
		var name: String = layer.name
		if name!=name.get_file() or not name.get_basename().is_valid_identifier() or name.get_extension() not in ["png","webp"] or paths.has(name): return {}
		paths[name] = true
	description.ref = FileAccess.get_sha256(file)
	if description.ref=="": return {}
	return {"file":file,"description":description,"content":row.content,"layers":row.layers,"start":row.get("start",0)}

func menu() -> Dictionary:
	_catalog.clear()
	_bad = false
	var choices := []
	if DirAccess.dir_exists_absolute(DIRECTORY):
		var dir := DirAccess.open(DIRECTORY)
		if dir==null: return {"error":"catalog_unavailable"}
		for file in dir.get_files():
			if file.get_extension()!="ccscene": continue
			var row := _read(DIRECTORY+file)
			if row.is_empty():
				_bad = true
				continue
			var key: String = row.description.key
			if _catalog.has(key):
				_bad = true
				_catalog[key] = {}
			else: _catalog[key] = row
	for row in _catalog.values():
		if row.is_empty(): continue
		var item: Dictionary = row.description.duplicate(true)
		item.erase("key")
		choices.append(item)
	return {"items":choices,"incomplete":_bad}

func selected(ref: String, mode: String) -> Dictionary:
	for row in _catalog.values():
		if row.is_empty() or row.description.ref!=ref: continue
		if mode not in row.description.modes: return {"error":"wrong_mode"}
		if FileAccess.get_sha256(row.file)!=ref: break
		return {"content":row.content.duplicate(true),"start":row.start}
	return {"error":"selection_changed"}

# Digest the installed representation that the loader consumes.
func _installed(path: String, expected: String) -> String:
	var config := ConfigFile.new()
	if config.load(path+".import")!=OK: return ""
	var installed = config.get_value("remap","path","")
	if installed is String and installed.begins_with("res://.godot/imported/") and FileAccess.get_sha256(installed)==expected: return installed
	return ""

func request(run: String, binding: Dictionary, synchronous: bool) -> String:
	if _jobs.has(run): return "already_loading"
	if binding.get("mode") not in ["new","resume","history"]: return "invalid_scene"
	var key: String = binding.get("key","")
	if not _catalog.has(key): menu()
	var row: Dictionary = _catalog.get(key,{})
	if row.is_empty() or FileAccess.get_sha256(row.file)!=row.description.ref: return "missing_scene_version"
	if _limit-_occupied<NODE_BYTES: return "scene_capacity"
	var job := {"queue":[],"nodes":NODE_BYTES,"skipped":0,"expires":Time.get_ticks_msec()+60000}
	_jobs[run] = job
	_occupied += NODE_BYTES
	for required in [true,false]:
		for layer in row.layers:
			if layer.required!=required: continue
			var path := _installed(DIRECTORY+"display/"+layer.name,layer.sha256)
			var shared: Dictionary = _assets.get(path,{})
			var reserve: int = layer.peak if shared.is_empty() else 0
			var problem := ""
			if not shared.is_empty() and (shared.peak!=layer.peak or shared.digest!=layer.sha256): problem = "different_peak"
			elif path=="" or not ResourceLoader.exists(path,"Texture2D"): problem = "missing_texture"
			elif _limit-_occupied<NODE_BYTES+reserve: problem = "scene_capacity"
			elif shared.is_empty():
				shared = {"digest":layer.sha256,"refs":0,"texture":null,"peak":reserve,"failed":false}
				if synchronous:
					shared.texture = ResourceLoader.load(path,"Texture2D",ResourceLoader.CACHE_MODE_IGNORE)
					if not shared.texture is Texture2D: problem = "missing_texture"
				elif ResourceLoader.load_threaded_request(path,"Texture2D",false,ResourceLoader.CACHE_MODE_IGNORE)!=OK: problem = "texture_load"
			elif synchronous and shared.texture==null:
				shared.texture = ResourceLoader.load_threaded_get(path)
				if not shared.texture is Texture2D:
					shared.failed = true
					problem = "missing_texture"
			if problem!="":
				if required:
					release(run)
					return problem
				job.skipped += 1
				continue
			_assets[path] = shared
			shared.refs += 1
			job.nodes += NODE_BYTES
			_occupied += NODE_BYTES+reserve
			job.queue.append({"path":path,"required":required,"order":row.layers.find(layer)})
	return ""

func _collect(path: String) -> void:
	var item: Dictionary = _assets[path]
	if item.texture==null and not item.failed:
		var state := ResourceLoader.load_threaded_get_status(path)
		if state==ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
		if state!=ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			item.texture = ResourceLoader.load_threaded_get(path)
		item.failed = not item.texture is Texture2D
	if item.refs==0:
		_occupied -= item.peak
		_assets.erase(path)

func retire() -> void:
	for path in _assets.keys():
		if _assets[path].refs==0: _collect(path)

func portion(run: String, index: int) -> Dictionary:
	if not _jobs.has(run): return {"error":"obsolete"}
	var job: Dictionary = _jobs[run]
	if index>=job.queue.size(): return {"done":true,"skipped":job.skipped}
	var part: Dictionary = job.queue[index]
	if part.path=="": return {"skip":true}
	_collect(part.path)
	var item: Dictionary = _assets[part.path]
	if item.failed or (item.texture==null and Time.get_ticks_msec()>job.expires):
		if part.required: return {"error":"missing_texture"}
		item.refs -= 1
		_collect(part.path)
		part.path = ""
		job.nodes -= NODE_BYTES
		_occupied -= NODE_BYTES
		job.skipped += 1
		return {"skip":true}
	if item.texture==null: return {"waiting":true}
	return {"texture":item.texture,"order":part.order,"bytes":item.peak}

func release(run: String) -> void:
	if not _jobs.has(run): return
	var job: Dictionary = _jobs[run]
	_jobs.erase(run)
	_occupied -= job.nodes
	for part in job.queue:
		if part.path=="": continue
		_assets[part.path].refs -= 1
		_collect(part.path)
