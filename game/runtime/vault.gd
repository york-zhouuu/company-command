extends RefCounted
## X2. Immutable chunks are shared by saved branches. Only the manifest is replaced.
const PRIOR := "company-command/session/2"
const FORMAT := "company-command/session/3"
const ROOT := "user://world-segments/"
const DISCLOSURE := "company-command/disclosure/1"
const CHUNK := "company-command/chunk/2"
const HISTORY := "user://campaign-history/"
const SEGMENTS := HISTORY+"segments/"
const POINTS := HISTORY + "points/"
const BLOCKS := HISTORY + "blocks/"
const END := "company-command/disclosure/2"
const POINT := "company-command/point/1"

static func identity() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

static func _write(path: String, value: Dictionary, verify_before_replace := false) -> Error:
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
	if err==OK and verify_before_replace and _load(temporary)!=value:
		err = ERR_FILE_CORRUPT
	if err == OK:
		err = DirAccess.rename_absolute(temporary, target)
	if err != OK:
		DirAccess.remove_absolute(temporary)
	return err

# Only a positive not-found result establishes absence. An unreadable
# manifest is never permission to replace a publication or reclaim its data.
static func probe(path: String) -> Dictionary:
	var stream := FileAccess.open(path,FileAccess.READ)
	if stream==null:
		if FileAccess.get_open_error()==ERR_FILE_NOT_FOUND: return {"absent":true}
		return {"error":"unreadable"}
	var contents = stream.get_var(false)
	var complete := stream.get_error()==OK and stream.get_position()==stream.get_length()
	stream.close()
	if not complete or not contents is Dictionary or contents.is_empty():
		return {"error":"unreadable"}
	return {"value":contents}

static func _load(path: String) -> Dictionary:
	return probe(path).get("value",{})

# Caller supplies a fresh immutable address. A write is acknowledged only
# when the exact record can be read back. The scheduler serializes writers.
static func publish(path: String, value: Dictionary, lookup_only := false) -> String:
	var existing := probe(path)
	if existing.has("absent"):
		if lookup_only: return "not_published"
		var error := _write(path,value)
		existing = probe(path)
		if existing.has("absent"): return "not_published/"+error_string(error)
	if not existing.has("value"): return "unknown"
	return "" if existing.value==value else "unknown"

# Only the point header is listed. Directory, group, body and definition
# blocks are private to X2 and may be shared across descendants.
static func valid_key(key) -> bool:
	return key is String and key.length()==32 and key.is_valid_hex_number(false) and key==key.to_lower()

static func valid_ref(ref) -> bool:
	return ref is Dictionary and ref.size()==2 and valid_key(ref.get("key")) and valid_key(ref.get("battle"))

static func put_block(campaign_id: String, battle: String, kind: String, data: Dictionary) -> Dictionary:
	var ref := {"battle":battle,"key":identity()}
	var path: String = BLOCKS + ref.key
	var envelope := {"format":"company-command/block/1","campaign":campaign_id,
		"kind":kind,"ref":ref,"data":data}
	if publish(path,envelope)!="": return {}
	return ref

static func block(campaign_id: String, kind: String, ref) -> Dictionary:
	if not valid_ref(ref):
		return {}
	var item := _load(BLOCKS + ref.key)
	if item.get("format")!="company-command/block/1" or item.get("ref")!=ref or item.get("campaign")!=campaign_id:
		return {}
	if item.get("kind")!=kind or not item.get("data") is Dictionary: return {}
	return item.data

static func end_id(battle: String, branch: String) -> String:
	return (battle+"/"+branch).sha256_text().left(32)

static func valid_proof(proof) -> bool:
	if not proof is Dictionary or proof.get("version") not in [1,2] or not proof.get("versions") is Dictionary or proof.versions.is_empty(): return false
	if not valid_key(proof.get("battle")) or not valid_key(proof.get("branch")) or not proof.get("campaign") is String: return false
	if not proof.get("at") is int or proof.at<0 or not proof.get("seq") is int or proof.seq<0: return false
	return proof.get("result") is Dictionary and proof.result.get("reason") in ["rules","abandon"] and proof.result.get("at")==proof.at

static func valid_end(record: Dictionary, key: String) -> bool:
	if record.get("format") not in [POINT,END] or record.get("id")!=key: return false
	if not valid_key(record.get("battle")) or not valid_key(record.get("branch")) or end_id(record.battle,record.branch)!=key: return false
	if not record.get("origin") is Dictionary or not record.get("proof") is Dictionary or not record.get("title") is String or not record.get("saved_at") is int: return false
	if record.get("snapshot")!="" and not valid_key(record.get("snapshot")): return false
	if not valid_key(record.get("detail")): return false
	var proof: Dictionary = record.proof
	if not valid_proof(proof): return false
	if record.format==POINT:
		if record.has("initial"): return false
		if record.origin.get("kind")!="campaign" or record.get("parent")!=record.origin.get("point") or record.get("campaign")!=record.origin.get("campaign"): return false
		if not valid_key(record.get("parent")) or not valid_key(record.get("campaign")) or not valid_ref(record.get("directory")): return false
		if not record.origin.get("start") is int or record.origin.start<0 or record.get("end_us")!=record.origin.start+proof.at or record.end_us<record.origin.start: return false
		if record.get("setting","")=="" or record.setting!=proof.get("campaign") or record.directory.battle!=record.battle: return false
	elif record.origin.get("kind") not in ["independent","local"] or record.get("parent")!="": return false
	return proof.get("battle")==record.battle and proof.branch==record.branch

static func read_point(key: String) -> Dictionary:
	if not valid_key(key): return {"error":"invalid_point"}
	return checked_point(key,_load(POINTS + key))

static func checked_point(key: String, record: Dictionary) -> Dictionary:
	if record.get("format")!=POINT or record.get("id")!=key or not valid_key(record.get("campaign")):
		return {"error":"unreadable_point"}
	if not record.get("setting") is String or record.setting=="" or not record.get("end_us") is int or record.end_us<0:
		return {"error":"invalid_origin"}
	if not record.get("saved_at") is int or record.saved_at<0 or not record.get("parent") is String:
		return {"error":"invalid_summary"}
	if record.parent!="" and (not valid_key(record.parent) or record.parent==record.id):
		return {"error":"invalid_parent"}
	if record.parent=="" and (not valid_ref(record.get("initial")) or record.get("directory")!={} or not record.get("title") is String or record.has("proof")): return {"error":"invalid_root"}
	if record.parent!="" and not valid_end(record,key): return {"error":"invalid_conclusion"}
	return record

static func publish_root(record: Dictionary, lookup_only: bool) -> String:
	if not valid_key(record.get("id")) or record.get("parent")!="": return "invalid_root"
	var result := publish(POINTS+record.id,record,lookup_only)
	return "root_unconfirmed" if result=="unknown" else result

func put_chunk(battle: String, data: Dictionary, folder := ROOT) -> String:
	var key := identity()
	return key if publish_chunk(folder,battle,key,data)=="" else ""

static func publish_chunk(folder: String, battle: String, key: String, data: Dictionary, lookup_only := false) -> String:
	return publish(folder+key,{"format":CHUNK,"battle":battle,"key":key,"data":data},lookup_only)

func chunk(battle: String, key: String) -> Dictionary:
	if key.length() != 32 or not key.is_valid_hex_number(false):
		return {}
	var found := probe(SEGMENTS+key)
	var envelope: Dictionary = _load(ROOT+key) if found.has("absent") else found.get("value",{})
	if envelope.get("format") != CHUNK or envelope.get("battle") != battle or envelope.get("key") != key:
		return {}
	return envelope.data if envelope.get("data") is Dictionary else {}

func legacy_proof(original: Dictionary, key: String) -> Dictionary:
	if not valid_key(original.get("battle")): return {"error":"history/invalid_battle"}
	var record := chunk(original.battle,key)
	if record.get("format")!=DISCLOSURE or record.get("checkpoint")!=original: return {"error":"history/mismatched_checkpoint"}
	if not record.get("conclusion") is Dictionary or record.conclusion.has("error"): return {"error":"history/incomplete"}
	return record.conclusion

static func slot_path(path: String) -> String:
	var raw := path.replace("\\","/")
	if not raw.begins_with("user://"): return ""
	var parts := PackedStringArray()
	for part in raw.trim_prefix("user://").split("/",false):
		if part==".": continue
		if part=="..":
			if parts.is_empty(): return ""
			parts.remove_at(parts.size()-1)
		else:
			parts.append(part)
	if parts.is_empty(): return ""
	var target := "user://" + "/".join(parts)
	for reserved in [ROOT,PLACES,CAMPAIGNS,HISTORY]:
		if (target.to_lower()+"/").begins_with(reserved): return ""
	return target

func save_legacy(path: String, state: Dictionary) -> Error:
	path = slot_path(path)
	if path=="" or state.is_empty(): return ERR_INVALID_PARAMETER
	var prior := probe(path)
	if prior.has("error"): return ERR_FILE_CANT_READ
	if prior.has("value") and prior.value.get("format")!=FORMAT:
		return ERR_FILE_UNRECOGNIZED
	return _write(path, {"format": FORMAT, "session": state},true)

static func legacy_file(path: String) -> bool:
	if path=="" or slot_path(path)!=path or path.to_lower().begins_with("user://campaign-preparation/"): return false
	var base := "user://"
	for item in path.trim_prefix(base).split("/"):
		var directory := DirAccess.open(base)
		if directory==null or directory.is_link(item): return false
		base = base.path_join(item)
	return true

func legacy_slot(path: String) -> Dictionary:
	path = slot_path(path)
	if not legacy_file(path): return {}
	var envelope := _load(path)
	if envelope.get("format") not in [PRIOR,FORMAT]:
		return {}
	var session = envelope.get("session")
	if not session is Dictionary or session.is_empty(): return {}
	if envelope.format==PRIOR:
		if session.has("manifest") or session.has("modules"): return {}
	elif session.get("manifest")!=3: return {}
	return session

func has_chunk(key: String) -> bool:
	return valid_key(key) and (FileAccess.file_exists(SEGMENTS+key) or FileAccess.file_exists(ROOT+key))

const PLACES := "user://campaign-places/"

func _place_path(address: Dictionary) -> String:
	return PLACES + JSON.stringify([address.id,address.location]).sha256_text() + ".place"

# Explicit imports never get the initial-state defaults of a fresh game.
func legacy_place(address: Dictionary, allow_new := false) -> Dictionary:
	if not address.get("id") is String or address.id=="" or not address.get("location") is String or address.location=="":
		return {"error":"invalid_campaign_address"}
	var found := probe(_place_path(address))
	if allow_new and found.has("absent"): return {}
	var envelope: Dictionary = found.get("value",{})
	var state = envelope.get("state")
	if envelope.get("format")!="company-command/place/1" or not state is Dictionary or state.get("address")!=address:
		return {"error":"unreadable_location"}
	if not state.get("revision") is int or state.revision<1: return {"error":"unreadable_location"}
	return state

# X2 publishes one complete revision on the main thread.
const CAMPAIGNS := "user://campaign-registers/"

func legacy_book(id: String, allow_new := false) -> Dictionary:
	if id.is_empty(): return {"error":"missing_campaign"}
	var found := probe(CAMPAIGNS+id.sha256_text())
	if allow_new and found.has("absent"): return {"format":1,"id":id,"people":{},"places":{}}
	var book: Dictionary = found.get("value",{})
	return book if _valid_book(book,id) else {"error":"unreadable_campaign"}

static func _valid_book(book: Dictionary, id: String) -> bool:
	return book.get("format")==1 and book.get("id")==id and book.get("places") is Dictionary and book.get("people") is Dictionary and book.get("conclusions",{}) is Dictionary

# Every legacy settlement mentioning a hull must have advanced that
# hull once. Older site-less battles could leave a stale same-id hull.
# This governs continuation only. It cannot revoke a historical receipt.
static func _fleet_complete(book: Dictionary) -> bool:
	var fleet = book.get("vehicles",{})
	if not fleet is Dictionary or not book.get("equipment",{}) is Dictionary: return false
	var revisions := {}
	var aboard := {}
	for branch in book.get("conclusions",{}):
		var result = book.conclusions[branch]
		if not result is Dictionary or not result.get("address",{}) is Dictionary or not result.get("vehicles",{}) is Dictionary or not result.get("aboard",{}) is Dictionary: return false
		if result.get("branch")!=branch or result.get("campaign")!=book.id: return false
		for id in result.get("vehicles",{}):
			revisions[id] = revisions.get(id,0)+1
		for person in result.get("aboard",{}):
			var seat = result.aboard[person]
			if not seat is Dictionary or not result.get("vehicles",{}).has(seat.get("vehicle")): return false
			var hull = fleet.get(seat.vehicle)
			if not hull is Dictionary: return false
			if hull.get("branch")==branch:
				if aboard.has(person): return false
				aboard[person] = seat
	if fleet.size()!=revisions.size() or not book.people.has_all(aboard.keys()): return false
	for id in revisions:
		var hull = fleet.get(id)
		if not hull is Dictionary or hull.get("revision")!=revisions[id]: return false
		var result: Dictionary = book.conclusions.get(hull.get("branch"),{})
		var disposition = result.get("vehicles",{}).get(id)
		if not disposition is Dictionary or not disposition.has("destination") or disposition.destination!=hull.get("destination"): return false
		if disposition.destination not in ["party","place"] or hull.get("at")!=result.get("at") or hull.get("seq")!=result.get("seq"): return false
		if disposition.destination=="place" and (hull.get("location","")=="" or hull.location!=result.get("address",{}).get("location")): return false
	for person in book.people:
		var row = book.people[person]
		if not row is Dictionary or not row.get("vehicle",{}) is Dictionary: return false
		var link: Dictionary = row.get("vehicle",{})
		var seat: Dictionary = aboard.get(person,{})
		if link.get("id")!=seat.get("vehicle") or link.get("seat")!=seat.get("seat"): return false
		if not seat.is_empty():
			var vehicle: Dictionary = fleet[seat.vehicle]
			if row.get("actor")!=seat.get("actor") or row.get("branch")!=vehicle.branch or link.get("destination")!=vehicle.destination: return false
			if vehicle.destination=="place" and link.get("location")!=vehicle.location: return false
	var equipment: Dictionary = book.get("equipment",{})
	for id in equipment:
		var item = equipment[id]
		if not item is Dictionary: return false
		if item.get("destination") not in ["vehicle","party"]: continue
		var proof = book.get("conclusions",{}).get(item.get("branch"))
		if not proof is Dictionary or proof.get("battle")!=item.get("battle"): return false
		if not preload("../equipment/continuity.gd").legacy_carriage(equipment,id,proof): return false
		if item.destination=="vehicle":
			var hull = fleet.get(item.custodian)
			if not hull is Dictionary or hull.get("branch")!=item.branch: return false
			if item.has("bearer") and aboard.get(item.bearer,{}).get("vehicle")!=item.custodian: return false
	return true

# A campaign receipt survives loss of the private staging chunk. The
# branch selects the conclusion, the digest binds the exact pending proof.
static func campaign_lookup(proof: Dictionary) -> String:
	return "/".join(["campaign",proof.campaign.sha256_text(),proof.branch,
		Marshalls.raw_to_base64(var_to_bytes(proof)).sha256_text()])

static func campaign_result(key: String) -> Dictionary:
	var fields := key.split("/")
	if fields.size()!=4 or not valid_key(fields[2]) or fields[1].length()!=64 or not fields[1].is_valid_hex_number(false):
		return {"error":"invalid_terminal"}
	var observed := probe(CAMPAIGNS+fields[1])
	if observed.has("absent"): return {"error":"not_published"}
	var book: Dictionary = observed.get("value",{})
	if not book.get("id") is String or not _valid_book(book,book.id) or book.id.sha256_text()!=fields[1]:
		return {"error":"campaign_unconfirmed"}
	var conclusions: Dictionary = book.get("conclusions",{})
	if not conclusions.has(fields[2]): return {"error":"not_published"}
	var proof = conclusions[fields[2]]
	if not valid_proof(proof) or proof.campaign!=book.id or proof.branch!=fields[2]:
		return {"error":"campaign_unconfirmed"}
	if campaign_lookup(proof)!=key: return {"error":"conclusion_conflict"}
	return proof.result.duplicate(true)

func published_legacy(proof: Dictionary) -> String:
	var observed := probe(CAMPAIGNS+proof.campaign.sha256_text())
	if observed.has("absent"): return "not_published"
	var book: Dictionary = observed.get("value",{})
	return _published_in(book,proof)

static func _published_in(book: Dictionary, proof: Dictionary) -> String:
	if not _valid_book(book,proof.campaign): return "campaign_unconfirmed"
	var conclusions: Dictionary = book.get("conclusions",{})
	if not conclusions.has(proof.branch): return "not_published"
	var prior = conclusions[proof.branch]
	if not valid_proof(prior) or prior.branch!=proof.branch or prior.get("campaign")!=proof.campaign: return "campaign_unconfirmed"
	return "" if prior==proof else "conclusion_conflict"

func legacy_scope() -> Dictionary:
	return {"chunk":chunk}
