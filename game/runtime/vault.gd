extends RefCounted
## X2. Immutable chunks are shared by saved branches. Only the manifest is replaced.
const PRIOR := "company-command/session/2"
const FORMAT := "company-command/session/3"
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
	if state.is_empty() or not path.simplify_path().begins_with("user://") or path.simplify_path().begins_with(ROOT) or path.simplify_path().begins_with(PLACES) or path.simplify_path().begins_with(CAMPAIGNS):
		return ERR_INVALID_PARAMETER
	if FileAccess.file_exists(path) and _load(path).get("format") != FORMAT:
		return ERR_FILE_UNRECOGNIZED
	return _write(path, {"format": FORMAT, "session": state})

func load_slot(path: String) -> Dictionary:
	if not path.simplify_path().begins_with("user://"):
		return {}
	var envelope := _load(path)
	if envelope.get("format") not in [PRIOR,FORMAT]:
		return {}
	return envelope.get("session", {})

func has_chunk(key: String) -> bool:
	return key.length() == 32 and key.is_valid_hex_number(false) and FileAccess.file_exists(ROOT + key)

const PLACES := "user://campaign-places/"

func _place_path(address: Dictionary) -> String:
	return PLACES + JSON.stringify([address.id,address.location]).sha256_text() + ".place"

func place(address: Dictionary) -> Dictionary:
	var book := campaign(address.id)
	if book.has("error"):
		return book
	if book.places.has(address.location):
		return book.places[address.location]
	var path := _place_path(address)
	if not FileAccess.file_exists(path):
		return {}
	var envelope := _load(path)
	var state: Dictionary = envelope.get("state",{})
	if envelope.get("format") != "company-command/place/1" or state.get("address") != address or state.get("revision",0)<1:
		return {"error":"unreadable_location"}
	return state

# X2 publishes one complete revision on the main thread.
const CAMPAIGNS := "user://campaign-registers/"

func campaign(id: String) -> Dictionary:
	var path := CAMPAIGNS+id.sha256_text()
	if id.is_empty() or not FileAccess.file_exists(path):
		return {"format":1,"id":id,"people":{},"places":{}}
	var book := _load(path)
	if book.get("format")!=1 or book.get("id")!=id or not book.get("places") is Dictionary or not book.get("people") is Dictionary:
		return {"error":"unreadable_campaign"}
	return book

# The site revision and the independent person revisions share a single
# atomic replace. A branch never overwrites a later attendance elsewhere.
func commit_campaign(place_state: Dictionary, health: Dictionary, equipment: Dictionary) -> String:
	var id: String = place_state.get("address",{}).get("id",health.get("id",""))
	if id.is_empty():
		return ""
	if health.get("id",id)!=id or equipment.get("id")!=id:
		return "foreign_campaign"
	var book := campaign(id)
	if book.has("error"):
		return book.error
	var previous: Dictionary = book.get("conclusions",{}).get(equipment.proof.branch,{})
	if not previous.is_empty():
		return "" if previous == equipment.proof else "conclusion_conflict"
	if not place_state.is_empty():
		var last := place(place_state.address)
		if last.has("error") or last.get("revision",0)!=place_state.revision:
			return "campaign_revision_conflict"
		var next := place_state.duplicate()
		next.revision += 1
		book.places[next.address.location] = next
	for person in health.get("people",{}):
		var entry: Dictionary = health.people[person]
		if book.people.get(person,{}).get("revision",0)+1!=entry.revision:
			return "attendance_revision_conflict"
		book.people[person] = entry
	var proof: Dictionary = equipment.proof
	if proof.version!=1 or proof.address!=place_state.get("address",{}):
		return "foreign_conclusion"
	var fleet: Dictionary = book.get_or_add("vehicles",{})
	for root in equipment.get("vehicles",{}):
		var hull: Dictionary = equipment.vehicles[root]
		if hull.branch!=proof.branch or hull.at!=proof.at or hull.seq!=proof.seq or proof.get("vehicles",{}).get(root,{}).get("destination")!=hull.destination:
			return "unconfirmed_vehicle"
		if fleet.get(root,{}).get("revision",0)+1!=hull.revision: return "vehicle_revision_conflict"
		fleet[root] = hull
	var originals: Dictionary = book.get_or_add("equipment",{})
	for key in equipment.items:
		var item: Dictionary = equipment.items[key]
		if item.battle!=proof.battle or item.branch!=proof.branch or item.at!=proof.at:
			return "unconfirmed_original"
		if originals.get(key,{}).get("revision",0)+1!=item.revision:
			return "equipment_revision_conflict"
		originals[key] = item
	for person in health.get("people",{}).values():
		if person.battle!=proof.battle or person.branch!=proof.branch:
			return "foreign_attendance"
	book.get_or_add("conclusions",{})[proof.branch] = proof
	var status := _write(CAMPAIGNS+id.sha256_text(),book)
	return "" if status==OK else "campaign_write/"+error_string(status)

# No participant receives the slot, campaign writer or unrestricted campaign book.
func scope(owner: String) -> Dictionary:
	match owner:
		"E2": return {"chunk":chunk,"put_chunk":put_chunk,"has_chunk":has_chunk}
		"C2": return {"chunk":chunk,"put_chunk":put_chunk,"campaign":_section.bind("people")}
		"H1": return {"place":place}
		"H3": return {"campaign":_section.bind("vehicles")}
		"E5": return {"campaign":_section.bind("equipment")}
	return {}

func _section(id: String, name: String) -> Dictionary:
	var book := campaign(id)
	if book.has("error"): return book
	return {name:book.get(name,{})}

func legacy_scope() -> Dictionary:
	return {"chunk":chunk}
