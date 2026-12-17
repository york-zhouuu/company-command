extends RefCounted
## X2 file boundary. Keep the previous slot until a complete new file is
## readable. Serialized values only, never deserialize executable objects.
var _path: String
var fallback := false

func _init(path: String = "user://station-v1.save") -> void:
	_path = ProjectSettings.globalize_path(path)

func _digest(bytes: PackedByteArray) -> PackedByteArray:
	var hash = HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish()

func _read(file: String) -> Dictionary:
	if not FileAccess.file_exists(file):
		return {}
	var bytes := FileAccess.get_file_as_bytes(file)
	if bytes.size() <= 32:
		return {}
	var payload := bytes.slice(32)
	if _digest(payload) != bytes.slice(0,32):
		return {}
	var value = bytes_to_var(payload)
	return value if value is Dictionary else {}

func load_data() -> Dictionary:
	var data := _read(_path)
	fallback = data.is_empty()
	return _read(_path + ".previous") if fallback else data

func store(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	var tmp := _path + ".pending"
	var bytes := var_to_bytes(data)
	var file = FileAccess.open(tmp,FileAccess.WRITE)
	if not file:
		return false
	file.store_buffer(_digest(bytes))
	file.store_buffer(bytes)
	file.close()
	if _read(tmp) != data:
		return false
	if not _read(_path).is_empty():
		if DirAccess.rename_absolute(_path,_path+".previous") != OK:
			return false
	return DirAccess.rename_absolute(tmp,_path) == OK
