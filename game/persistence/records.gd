extends RefCounted
## X2. Immutable snapshots, point headers, and replaceable slot references.
## The battle thread is the sole writer. No list or cache grants permission.
const Vault = preload("../runtime/vault.gd")
const Product = preload("../product.gd")
const Chronicle = preload("../world/chronicle.gd")
const Campaign = preload("campaign.gd")
const SLOT := "company-command/slot/1"
const SNAPSHOT := "company-command/session/4"
const SLOTS := Vault.HISTORY+"slots/"
const SAVES := Vault.HISTORY+"snapshots/"
const DETAILS := Vault.HISTORY+"details/"
const REMOVED := Vault.HISTORY+"removed/"
const SEGMENTS := Vault.SEGMENTS

# A loaded snapshot can outlive its slot. Pending candidates and active
# worlds own their original segments until they are actually released.
var _users := {}
var _retired := {}

func hold(run: String, battle: String, original: String) -> void:
	_users[run] = {"battle":battle,"original":original}

func release(run: String) -> void:
	var ref: Dictionary = _users.get(run,{})
	_users.erase(run)
	if not ref.is_empty() and _retired.has(ref.original): _retire(ref.original)

func _retire(key: String) -> void:
	for user in _users.values():
		if user.original==key:
			_retired[key] = true
			return
	var path := ProjectSettings.globalize_path(SAVES+key)
	var status := DirAccess.remove_absolute(path)
	if status in [OK,ERR_FILE_NOT_FOUND]: _retired.erase(key)
	else: _retired[key] = true

static func _slot(path: String) -> String:
	var name := Vault.slot_path(path)
	return name.sha256_text().left(32) if name!="" else ""

static func _valid_slot(item: Dictionary, slot: String) -> bool:
	return item.get("format")==SLOT and item.get("slot")==slot and Vault.valid_key(item.get("id")) and item.get("use") in ["resume","history"] and item.get("title") is String and item.get("saved_at") is int

static func _summary(key: String, use: String, title: String) -> Dictionary:
	return {"id":key,"use":use,"title":title,"saved_at":int(Time.get_unix_time_from_system())}

static func target(slot := "", expected := "") -> Dictionary:
	if slot=="" and expected=="": slot = Vault.identity()
	if not Vault.valid_key(slot): return {"error":"invalid_slot"}
	var found := Vault.probe(SLOTS+slot)
	if found.has("error"): return {"error":"slot_unavailable"}
	var old: Dictionary = found.get("value",{})
	if found.has("value") and not _valid_slot(old,slot): return {"error":"slot_unavailable"}
	if old.get("id","")!=expected: return {"error":"selection_changed"}
	return {"slot":slot,"prior":old}

static func _destination(path) -> Dictionary:
	if path is Dictionary: return path
	if not path is String: return {}
	var slot := _slot(path)
	if slot=="": return {}
	var current := Vault.probe(SLOTS+slot)
	return target(slot,current.get("value",{}).get("id",""))

func save(path, state: Dictionary, title: String, terminal := "", fresh_only := false) -> Error:
	var chosen := _destination(path)
	if not chosen.has_all(["slot","prior"]): return ERR_INVALID_PARAMETER
	var slot: String = chosen.slot
	var old: Dictionary = chosen.prior
	if fresh_only and not old.is_empty(): return ERR_ALREADY_IN_USE
	if target(slot,old.get("id",""))!=chosen: return ERR_ALREADY_IN_USE
	if old.get("use")=="resume" and _snapshot(old).has("error"): return ERR_FILE_CORRUPT
	var item: Dictionary
	if terminal=="":
		var key := Vault.identity()
		item = _summary(key,"resume",title)
		item.parent = state.origin.get("point","")
		item.snapshot = state.snapshot
		var snapshot := {"format":SNAPSHOT,"slot":slot,"id":key,"state":state}
		if Vault.publish(SAVES+key,snapshot)!="": return ERR_FILE_CANT_WRITE
	else:
		var current := conclusion(terminal)
		if current.has("error"): return ERR_FILE_CANT_READ
		item = _summary(terminal,"history",current.title)
	item.format = SLOT
	item.slot = slot
	if target(slot,old.get("id",""))!=chosen:
		if terminal=="": _retire(item.id)
		return ERR_ALREADY_IN_USE
	var status := Vault._write(SLOTS+slot,item,true)
	if status!=OK: return status
	if terminal=="": state.checkpoint = item.id
	if old.get("use")=="resume": _retired[old.id] = true
	for key in _retired.keys(): _retire(key)
	return OK

# A candidate pins its data, not ownership of a replaceable slot. Check
# once on publication failure, never on each frame or status query.
func remember(run: String, state: Dictionary, address) -> void:
	var key = state.get("checkpoint")
	if not Vault.valid_key(key): return
	if state.get("manifest")==4:
		_users[run].save = {"slot":address.slot if address is Dictionary else _slot(address),"id":key}
	else:
		var path: String = address.path if address is Dictionary else Vault.slot_path(address)
		_users[run].save = {"path":path,"id":key,"digest":address.digest if address is Dictionary else FileAccess.get_sha256(path)}

static func _through(state: Dictionary):
	var clock = state.get("clock")
	return clock.get("now") if clock is Dictionary else null

func availability(run: String, store) -> Dictionary:
	var source: Dictionary = _users[run].get("save",{})
	if source.is_empty(): return {"status":"no_confirmed_slot"}
	var saved: Dictionary
	if source.has("slot"):
		saved = selected(source.slot,source.id,false)
		if saved.has("error"): return {"status":"changed_or_unavailable"}
	else:
		saved = legacy(source,store)
		if saved.get("manifest")==4 or saved.get("checkpoint")!=source.id: return {"status":"changed_or_unavailable"}
		saved.erase("checkpoint")
		if not store.legacy_proof(saved,source.id).is_empty(): return {"status":"changed_or_unavailable"}
	if not Vault.valid_key(saved.get("battle")) or not Chronicle.readable(saved.get("world"),_through(saved),func(key): return store.chunk(saved.battle,key)):
		return {"status":"changed_or_unavailable"}
	var current := source.duplicate()
	current.at = _through(saved)
	current.status = "dependencies_readable"
	return current

static func _snapshot(slot: Dictionary) -> Dictionary:
	var raw := Vault._load(SAVES+slot.id)
	if raw.get("format")!=SNAPSHOT or raw.get("slot")!=slot.slot or raw.get("id")!=slot.id or not raw.get("state") is Dictionary:
		return {"error":"missing_snapshot"}
	var state: Dictionary = raw.state
	if state.get("manifest")!=4 or state.has("terminal") or state.has("checkpoint") or not state.get("origin") is Dictionary:
		return {"error":"invalid_snapshot"}
	if state.origin.get("point","")!=slot.get("parent") or state.get("snapshot")!=slot.get("snapshot"):
		return {"error":"mismatched_snapshot"}
	return state

static func resolve(path: String, history: bool, store) -> Dictionary:
	var slot := _slot(path)
	if slot=="": return {"error":"invalid_slot"}
	if Product.WRITE_VERSION==4:
		var probe := Vault.probe(SLOTS+slot)
		if probe.has("value"): return _resolve_slot(probe.value,slot,history,"")
		if not probe.has("absent"): return {"error":"slot_unavailable"}
	var old: Dictionary = store.legacy_slot(path)
	if old.is_empty(): return {"error":"invalid_or_unsupported_slot"}
	return old

static func selected(slot: String, expected: String, history: bool) -> Dictionary:
	if Product.WRITE_VERSION!=4 or not Vault.valid_key(slot) or not Vault.valid_key(expected):
		return {"error":"invalid_selection"}
	var probe := Vault.probe(SLOTS+slot)
	if probe.has("absent"): return {"error":"selection_changed"}
	return _resolve_slot(probe.get("value",{}),slot,history,expected)

static func _resolve_slot(item: Dictionary, slot: String, history: bool, expected: String) -> Dictionary:
	if not _valid_slot(item,slot): return {"error":"slot_unavailable"}
	if expected!="" and item.id!=expected: return {"error":"selection_changed"}
	if history!=(item.use=="history"): return {"error":"history/wrong_purpose"}
	if history: return replay(item.id)
	var state := _snapshot(item)
	if not state.has("error"): state.checkpoint = item.id
	return state

# The immutable header is both the terminal receipt and (for campaigns)
# the child point. A pointer to it never confers a second publication.
static func conclusion(key: String) -> Dictionary:
	if not Vault.valid_key(key): return {"error":"invalid_terminal"}
	var record := Vault._load(Vault.POINTS+key)
	if not Vault.valid_end(record,key): return {"error":"invalid_terminal"}
	return record

static func detail_status(key: String) -> String:
	if not Vault.valid_key(key): return "unknown"
	var mark := Vault.probe(REMOVED+key)
	if mark.has("absent"): return "retained"
	return "removed" if mark.get("value")=={"terminal":key} else "unknown"

static func replay(key: String) -> Dictionary:
	var header := conclusion(key)
	if header.has("error"): return header
	if detail_status(key)!="retained": return {"error":"history/unavailable"}
	var envelope := Vault._load(DETAILS+header.detail)
	if envelope.get("terminal")!=key or not envelope.get("state") is Dictionary: return {"error":"history/missing_detail"}
	var state: Dictionary = envelope.state
	if state.get("manifest")!=4 or state.has("terminal") or state.has("checkpoint") or not matches(header,state):
		return {"error":"history/wrong_detail"}
	state.terminal = key
	return state

static func matches(header: Dictionary, state: Dictionary) -> bool:
	var proof: Dictionary = header.proof
	return header.battle==state.get("battle") and header.branch==state.get("branch") and header.origin==state.get("origin") and header.snapshot==state.get("snapshot") and proof.versions==state.get("versions") and state.get("point")=={"at":proof.at,"seq":proof.seq}

static func personnel(key: String) -> Dictionary:
	var record := conclusion(key)
	if record.has("error"): return record
	if record.format==Vault.POINT: return Campaign.new().published_roster(record)
	return preload("../people/unit.gd").published(record.proof.get("roster"),record.proof)

static func result(key: String) -> Dictionary:
	var record := conclusion(key)
	if record.has("error"): return record
	return record.proof.result.duplicate(true)

static func _keys(folder: String):
	var path := ProjectSettings.globalize_path(folder)
	if DirAccess.make_dir_recursive_absolute(path)!=OK: return null
	var directory := DirAccess.open(path)
	if directory==null or directory.list_dir_begin()!=OK: return null
	var keys := []
	var name := directory.get_next()
	while name!="":
		if Vault.valid_key(name): keys.append(name)
		name = directory.get_next()
	directory.list_dir_end()
	return keys

static func page(offset: int, count: int, selected_id: String, withheld := "") -> Dictionary:
	if offset<0 or count<1: return {"error":"invalid_page"}
	var slots = _keys(SLOTS)
	var points = _keys(Vault.POINTS)
	if slots==null or points==null: return {"error":"list_unavailable"}
	var rows := []
	var available := {}
	var children := {}
	var aliases := {}
	var incomplete := false
	for key in slots:
		var item := Vault._load(SLOTS+key)
		if not _valid_slot(item,key):
			incomplete = true
			if key==selected_id: return {"error":"slot_unavailable"}
			continue
		if item.use=="history":
			aliases.get_or_add(item.id,[]).append(key)
			continue
		if not item.get("parent") is String or not item.get("snapshot") is String:
			incomplete = true
			continue
		rows.append({"id":item.id,"slot":key,"use":"resume","title":item.title,"saved_at":item.saved_at,
			"parent":item.parent,"snapshot":item.snapshot})
		available[item.id] = FileAccess.file_exists(SAVES+item.id)
		rows.back().available = available[item.id]
		if not available[item.id]: incomplete = true
	for key in points:
		if key==withheld: continue
		var record := Vault._load(Vault.POINTS+key)
		var root: bool = record.get("parent")=="" and record.get("format")==Vault.POINT
		if (root and Vault.checked_point(key,record).has("error")) or (not root and not Vault.valid_end(record,key)):
			if key==selected_id: return {"error":"point_unavailable"}
			incomplete = true
			continue
		var row := {"id":key,"parent":record.parent,"snapshot":record.get("snapshot",""),
			"title":record.get("title",""),"saved_at":record.saved_at,"use":"root" if root else "history",
			"campaign":record.get("campaign",""),"slots":aliases.get(key,[])}
		rows.append(row)
		available[key] = true
	for key in aliases:
		if key!=withheld and not available.has(key): incomplete = true
	for row in rows:
		for prior in [row.parent,row.snapshot]:
			if prior!="": children.get_or_add(prior,[]).append(row.id)
	if selected_id!="" and not available.get(selected_id,false): return {"error":"point_unavailable" if incomplete else "selection_changed"}
	rows.sort_custom(func(a,b): return a.id<b.id if a.saved_at==b.saved_at else a.saved_at>b.saved_at)
	var page_rows := rows.slice(offset,offset+count)
	for row in page_rows:
		if row.use=="history": row.detail = detail_status(row.id)
		row.children = children.get(row.id,[])
		row.parent_available = available.has(row.parent)
		row.snapshot_available = available.get(row.snapshot,false)
	return {"items":page_rows,"total":rows.size(),"incomplete":incomplete}

# These are the same addresses that E2 uses on resume. A doubtful reference
# stops collection, never the independent revocation of a replay.
static func _mark_world(state: Dictionary, live: Dictionary) -> bool:
	var refs := Chronicle.references(state.get("world"),_through(state))
	if refs.has("error"): return false
	for key in refs.keys_used:
		if not Vault.valid_key(key): return false
		live[key] = true
	return true

func remove_detail(key: String) -> Dictionary:
	var record := conclusion(key)
	if record.has("error"): return record
	var status := detail_status(key)
	if status=="retained":
		var issue := Vault.publish(REMOVED+key,{"terminal":key})
		status = detail_status(key)
		if status!="removed": return {"detail":status,"error":"cleanup/"+issue,"bytes":0}
	if status!="removed": return {"detail":status,"error":"cleanup/unconfirmed","bytes":0}
	return {"detail":"removed","bytes":0}

static func _owner(folder: String, key: String, data: Dictionary) -> String:
	match folder:
		SEGMENTS:
			if data.get("format")==Vault.CHUNK and data.get("key")==key and data.get("data") is Dictionary and Vault.valid_key(data.get("battle")):
				return data.battle
		Vault.BLOCKS:
			if data.get("format")=="company-command/block/1" and Vault.valid_ref(data.get("ref")) and data.ref.key==key and Vault.valid_key(data.get("campaign")) and data.get("kind") is String and data.get("data") is Dictionary:
				return data.ref.battle
		SAVES,DETAILS:
			var state = data.get("state")
			if not state is Dictionary or state.get("manifest")!=4 or not Vault.valid_key(state.get("battle")) or not Vault.valid_key(state.get("branch")): return ""
			if folder==SAVES and data.get("format")==SNAPSHOT and data.get("id")==key and Vault.valid_key(data.get("slot")): return state.battle
			if folder==DETAILS and data.get("terminal")==Vault.end_id(state.battle,state.branch):
				var header := conclusion(data.terminal)
				if header.get("detail")==key and matches(header,state): return state.battle
	return ""

func reclaim() -> Dictionary:
	var keep := {SAVES:{},DETAILS:{},SEGMENTS:{},Vault.BLOCKS:{}}
	var files := {}
	for folder in [SLOTS,Vault.POINTS,SAVES,DETAILS,SEGMENTS,Vault.BLOCKS]:
		files[folder] = _keys(folder)
		if files[folder]==null: return {"bytes":0,"retained":"directory_unavailable"}
	var points := {}
	for key in files[Vault.POINTS]: points[key] = true
	for key in files[SLOTS]:
		var slot := Vault._load(SLOTS+key)
		if not _valid_slot(slot,key): return {"bytes":0,"retained":"unknown_slot"}
		if slot.use=="history":
			if not points.has(slot.id): return {"bytes":0,"retained":"unknown_terminal"}
			continue
		var state := _snapshot(slot)
		if not _mark_world(state,keep[SEGMENTS]): return {"bytes":0,"retained":"unknown_snapshot"}
		keep[SAVES][slot.id] = true
	for key in files[Vault.POINTS]:
		var record := Vault._load(Vault.POINTS+key)
		if record.get("format")==Vault.POINT:
			var origin := Campaign.new()
			if not record.get("campaign") is String or origin.select(record.campaign,key)!="" or not origin.mark_blocks(keep[Vault.BLOCKS]):
				return {"bytes":0,"retained":"unknown_point"}
			if record.parent=="": continue
		if not Vault.valid_end(record,key): return {"bytes":0,"retained":"unknown_terminal"}
		if detail_status(key)=="removed": continue
		var detail := replay(key)
		if not _mark_world(detail,keep[SEGMENTS]): return {"bytes":0,"retained":"unknown_detail"}
		keep[DETAILS][record.detail] = true
	var active := {}
	for user in _users.values():
		active[user.battle] = true
		keep[SAVES][user.original] = true
	var released := 0
	var retained := ""
	for folder in keep:
		for key in files[folder]:
			if keep[folder].has(key): continue
			var path: String = folder+key
			var data := Vault._load(path)
			var owner := _owner(folder,key,data)
			if not Vault.valid_key(owner):
				retained = "unknown_owner"
				continue
			if folder!=DETAILS and active.has(owner):
				retained = "in_use"
				continue
			var stream := FileAccess.open(path,FileAccess.READ)
			if stream==null:
				retained = "unreadable"
				continue
			var size := stream.get_length()
			stream.close()
			if DirAccess.remove_absolute(ProjectSettings.globalize_path(path))==OK:
				released += size
				if folder==SAVES: _retired.erase(key)
			else: retained = "removal_failed"
	return {"bytes":released,"retained":retained}

# Trusted directory for X4. G1 receives only the displayed name and a page choice.
static func legacy_page(store, offset: int, count: int) -> Dictionary:
	if offset<0 or count<1: return {"error":"invalid_page"}
	var pending := ["user://"]
	var rows := []
	var incomplete := false
	while not pending.is_empty():
		var base: String = pending.pop_back()
		var dir := DirAccess.open(base)
		if dir==null:
			incomplete = true
			continue
		for folder in dir.get_directories():
			var child := base.path_join(folder)
			if dir.is_link(folder) or folder in ["logs","shader_cache",".godot"] or child==preload("preparation.gd").ROOT.trim_suffix("/") or Vault.slot_path(child)=="": continue
			pending.append(child)
		for file in dir.get_files():
			var path := base.path_join(file)
			if not Vault.legacy_file(path) or file.ends_with(".part"): continue
			var stream := FileAccess.open(path,FileAccess.READ)
			if stream==null:
				incomplete = true
				continue
			var archive_file := stream.get_length()>=8 and stream.get_32()==stream.get_length()-4
			stream.close()
			if not archive_file: continue
			var probe := Vault.probe(path)
			if probe.has("error"):
				incomplete = true
				continue
			if probe.get("value",{}).get("format") not in [Vault.PRIOR,Vault.FORMAT]: continue
			var digest := FileAccess.get_sha256(path)
			var old := legacy({"path":path,"digest":digest},store)
			if old.has("error"):
				incomplete = true
				continue
			rows.append({"path":path,"digest":digest,"title":file,"use":"legacy_history" if old.has("terminal") else "legacy","saved_at":FileAccess.get_modified_time(path)})
	return {"items":rows.slice(offset,offset+count),"total":rows.size(),"incomplete":incomplete}

static func legacy(ref: Dictionary, store) -> Dictionary:
	var path: String = ref.path
	if not Vault.legacy_file(path) or ref.digest=="" or FileAccess.get_sha256(path)!=ref.digest: return {"error":"selection_changed"}
	var record: Dictionary = store.legacy_slot(path)
	if record.is_empty() or not record.get("content") is Dictionary: return {"error":"slot_unavailable"}
	if FileAccess.get_sha256(path)!=ref.digest: return {"error":"selection_changed"}
	return record

static func local_only(saved: Dictionary) -> bool:
	if saved.get("manifest")==4: return saved.get("origin",{}).get("kind")=="local"
	return not preload("../scenario/entry.gd").address_of(saved.content).is_empty()
