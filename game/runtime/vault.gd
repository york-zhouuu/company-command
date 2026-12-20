extends RefCounted
## X2. Immutable chunks are shared by saved branches. Only the manifest is replaced.
const FORMAT := "company-command/session/2"
const ROOT := "user://world-segments/"
const CHUNK := "company-command/chunk/2"

static func identity() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

static func _write(path: String, value: Dictionary) -> Error:
	var target := ProjectSettings.globalize_path(path)
	var err := DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if err != OK:
		return err
	var temporary := target + "." + identity() + ".part"
	var stream := FileAccess.open(temporary, FileAccess.WRITE)
	if stream == null:
		return FileAccess.get_open_error()
	stream.store_var(value, false)
	stream.flush()
	err = stream.get_error()
	stream.close()
	if err == OK:
		err = DirAccess.rename_absolute(temporary, target)
	if err != OK:
		DirAccess.remove_absolute(temporary)
	return err

static func _load(path: String) -> Dictionary:
	var stream := FileAccess.open(path, FileAccess.READ)
	if stream == null:
		return {}
	var contents = stream.get_var(false)
	stream.close()
	return contents if contents is Dictionary else {}

func put_chunk(battle: String, data: Dictionary) -> String:
	var key := identity()
	var envelope := {"format": CHUNK, "battle": battle, "key": key, "data": data}
	return key if _write(ROOT + key, envelope) == OK else ""

func chunk(battle: String, key: String) -> Dictionary:
	if key.length() != 32 or not key.is_valid_hex_number(false):
		return {}
	var envelope := _load(ROOT + key)
	if envelope.get("format") != CHUNK or envelope.get("battle") != battle or envelope.get("key") != key:
		return {}
	return envelope.get("data", {})

func save(path: String, state: Dictionary) -> Error:
	if state.is_empty() or not path.simplify_path().begins_with("user://") or path.simplify_path().begins_with(ROOT) or path.simplify_path().begins_with(PLACES):
		return ERR_INVALID_PARAMETER
	if FileAccess.file_exists(path) and _load(path).get("format") != FORMAT:
		return ERR_FILE_UNRECOGNIZED
	return _write(path, {"format": FORMAT, "session": state})

func load_slot(path: String) -> Dictionary:
	if not path.simplify_path().begins_with("user://"):
		return {}
	var envelope := _load(path)
	if envelope.get("format") != FORMAT:
		return {}
	return envelope.get("session", {})

func has_chunk(key: String) -> bool:
	return key.length() == 32 and key.is_valid_hex_number(false) and FileAccess.file_exists(ROOT + key)

const PLACES := "user://campaign-places/"

func _place_path(address: Dictionary) -> String:
	return PLACES + JSON.stringify([address.id,address.location]).sha256_text() + ".place"

func place(address: Dictionary) -> Dictionary:
	var path := _place_path(address)
	if not FileAccess.file_exists(path):
		return {}
	var envelope := _load(path)
	var state: Dictionary = envelope.get("state",{})
	if envelope.get("format") != "company-command/place/1" or state.get("address") != address or state.get("revision",0)<1:
		return {"error":"unreadable_location"}
	return state

# E1 finishes and switches sessions on the main thread, without yielding.
func commit_place(state: Dictionary) -> String:
	var last := place(state.address)
	if last.has("error"):
		return last.error
	if last.get("revision",0) != state.revision:
		return "campaign_revision_conflict"
	var next := state.duplicate()
	next.revision += 1
	var err := _write(_place_path(next.address),{"format":"company-command/place/1","state":next})
	return "" if err == OK else "location_write/"+error_string(err)
