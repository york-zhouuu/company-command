extends RefCounted
## One X2 selection per candidate. Only X2 can select a parent or stage a
## directory. Participants receive bound reads, never the selected point.
const Vault = preload("../runtime/vault.gd")
const REGISTERS = preload("../product.gd").REGISTERS
const Data = preload("../world/contract.gd")

var _point := {}
var _directory := {}
var _groups := {}
var _opening := {}
var _expected := {}
var _preparation := {}
var _basis := {}
var _resume := false
var _use := ""
var _initial := {}
enum Root { NONE, PRIVATE, UNCONFIRMED }
var _root := Root.NONE
var _closed := false
var _deploying := true

# S1. A root exists privately until the last, serialized step of admission.
func new_root(setting: String, at: int, definition: Dictionary, battle: String) -> String:
	if _closed or not _point.is_empty() or not _opening.is_empty(): return "origin_already_selected"
	if setting=="" or at<0 or not Vault.valid_key(battle) or definition.is_empty() or not Data.plain(definition):
		return "invalid_initial_definition"
	var campaign := Vault.identity()
	var initial := Vault.put_block(campaign,battle,"initial",definition)
	if initial.is_empty(): return "initial_write_failed"
	_point = {"format":Vault.POINT,"id":Vault.identity(),"campaign":campaign,"setting":setting,
		"end_us":at,"parent":"","initial":initial,"directory":{},"saved_at":int(Time.get_unix_time_from_system())}
	_root = Root.PRIVATE
	return ""

func select(campaign: String, key: String) -> String:
	if _closed or not _point.is_empty() or not _opening.is_empty(): return "origin_already_selected"
	var point := Vault.read_point(key)
	if point.has("error"): return point.error
	if point.campaign!=campaign: return "foreign_campaign"
	if point.get("parent")=="":
		_initial = Vault.block(campaign,"initial",point.get("initial"))
		if point.get("directory")!={} or _initial.is_empty():
			return "missing_initial_definition"
	else:
		if not Vault.valid_key(point.get("battle")) or not Vault.valid_key(point.get("branch")): return "invalid_battle"
		if point.get("snapshot")!="" and not Vault.valid_key(point.get("snapshot")): return "invalid_snapshot"
		if not Vault.valid_ref(point.get("directory")) or point.directory.battle!=point.battle: return "foreign_directory"
		var directory := Vault.block(campaign,"directory",point.directory)
		if directory.get("point")!=key or directory.get("branch")!=point.branch or not directory.get("groups") is Dictionary:
			return "missing_directory"
		if not _complete(directory.groups): return "missing_section"
		for section in directory.groups:
			var parts = directory.groups[section]
			if not parts is Dictionary: return "invalid_section/"+section
			for bucket in parts:
				if not _valid_bucket(bucket,parts.size()):
					return "invalid_bucket/"+section
				if not Vault.valid_ref(parts[bucket]): return "invalid_group/"+section
		_directory = directory.groups
	_point = point
	return ""

# S9 has no deployment scope and never follows a branch to a newer roster.
func published_roster(record: Dictionary) -> Dictionary:
	var issue := select(record.campaign,record.id)
	if issue!="" or _point!=record: return {"error":"unavailable_unit"}
	var result := {}
	for bucket in _directory.unit:
		var group := _group("unit",bucket)
		if group.has("error"): return group
		for id in group.rows:
			var row: Dictionary = group.rows[id]
			if not result.is_empty() or row.at!=record.end_us or row.destination!="party" or row.body.battle!=record.battle:
				return {"error":"foreign_unit"}
			result = _original("unit",id,row,{})
			if result.has("error"): return result
			if result.data.get("id")!=id: return {"error":"wrong_unit"}
			var stamp := {"battle":record.battle,"branch":record.branch,"seq":record.proof.seq,"at":record.proof.at}
			if result.data.get("source")!=stamp: return {"error":"foreign_unit"}
	return result if not result.is_empty() else {"error":"missing_unit"}

# Selected before Assembly.start. Only saved sources or an X4 restart
# may supply a fixed opening time. A new battle needs E1's own interval.
func pin(request: Dictionary, address: Dictionary, definition: Dictionary, battle: String, restoring: bool, legacy: bool) -> String:
	if address.has("error"): return address.error
	_resume = restoring
	_use = request.get("kind","")
	if _use=="": _use = "independent" if address.is_empty() else ("local" if restoring else "unproven")
	if address.is_empty()!=(_use=="independent"): return "mismatched_campaign"
	match _use:
		"independent":
			if request.get("start",0)!=0: return "invalid_start"
		"local":
			if not restoring: return "local_only"
		"unproven":
			if not legacy or restoring: return "campaign_selection_required"
		"new":
			if restoring or legacy or not request.get("start") is int: return "invalid_root"
			var issue := new_root(address.id,request.start,definition,battle)
			if issue!="": return issue
			_point.title = request.title
			_use = "campaign"
		"point","campaign":
			if legacy or not Vault.valid_key(request.get("point")) or not Vault.valid_key(request.get("campaign")): return "invalid_source"
			var issue := select(request.campaign,request.point)
			if issue!="": return issue
			if _point.get("proof",{}).get("result",{}).get("final",false): return "campaign_concluded"
			if _point.setting!=address.id or (not _initial.is_empty() and _initial!=definition): return "wrong_definition"
			if _use=="campaign":
				if not request.get("start") is int: return "missing_original_time"
				_expected = request.duplicate()
			elif restoring: return "missing_original_time"
			_use = "campaign"
		_: return "invalid_source"
	if request.has("preparation"):
		if _use!="campaign" or not request.preparation is Dictionary: return "wrong_preparation_scope"
		var store = preload("preparation.gd")
		var parent: String = store.root_key(definition,_point.end_us) if _point.parent=="" else _point.id
		_preparation = store.read(parent,request.preparation)
		if _preparation.is_empty(): return "missing_preparation"
	return ""

func purpose() -> String:
	return _use

func origin() -> Dictionary:
	return _opening.duplicate()

func finalize_opening() -> String:
	if _closed or _opening.is_empty(): return "unconfirmed_opening"
	# End the opening grant even if a root write still needs confirmation.
	# The immutable directory and adopted references suffice for settlement.
	_deploying = false
	_groups.clear()
	_initial.clear()
	_expected.clear()
	if _root!=Root.NONE: return publish_root()
	if not _point.is_empty() and Vault.read_point(_point.id)!=_point: return "changed_origin"
	return ""

func source() -> Dictionary:
	if _closed or not _opening.is_empty(): return {"error":"closed"}
	if _point.is_empty(): return {}
	var record := {"id":_point.setting,"end_us":_point.end_us,"initial":_point.parent==""}
	if not _preparation.is_empty(): record.preparation = {"ref":_preparation.ref,"body":_preparation.body}
	if not _expected.is_empty(): record.start_us = _expected.start
	elif record.initial: record.start_us = _point.end_us
	return record

# E1 supplies the approved address. A battle from the old register has no
# provable parent. Its address can never be used as a restart credential.
func confirm(address: Dictionary, start_us := -1) -> String:
	if _closed or not _opening.is_empty(): return "origin_already_confirmed"
	if _point.is_empty():
		if address.is_empty()!=(_use=="independent"): return "invalid_address"
		_opening = {"kind":_use,"start":0}
		return ""
	if address.get("id")!=_point.setting:
		return "foreign_campaign"
	if not _expected.is_empty():
		if start_us!=-1 and start_us!=_expected.start: return "changed_start"
		start_us = _expected.start
	if start_us<_point.end_us or (_point.parent=="" and start_us!=_point.end_us):
		return "invalid_campaign_time"
	_opening = {"kind":"campaign","campaign":_point.campaign,"point":_point.id,
		"start":start_us}
	if not _preparation.is_empty(): _opening.preparation = _preparation.ref.duplicate()
	return ""

func publish_root() -> String:
	if _closed or _root==Root.NONE or _opening.get("kind")!="campaign": return "invalid_root"
	if _root!=Root.UNCONFIRMED:
		var content := Vault.block(_point.campaign,"initial",_point.initial)
		if content.is_empty(): return "missing_initial_definition"
		var registered := preload("preparation.gd").register(_point,content)
		if registered!="": return "management_publication/"+registered
	var issue := Vault.publish_root(_point,_root==Root.UNCONFIRMED)
	if issue=="": _root = Root.NONE
	elif issue=="root_unconfirmed": _root = Root.UNCONFIRMED
	return issue

func restart() -> Dictionary:
	if _closed or _root!=Root.NONE or _opening.get("kind") not in ["independent","campaign"]:
		return {"error":"restart/missing_original_point"}
	if not _point.is_empty() and Vault.read_point(_point.id)!=_point:
		return {"error":"restart/changed_origin"}
	return _opening.duplicate()

func close() -> void:
	_closed = true
	_groups.clear()
	_basis.clear()
	_initial.clear()
	_expected.clear()
	_directory.clear()
	_point.clear()
	_opening.clear()

static func _complete(sections: Dictionary) -> bool:
	return sections.size()==REGISTERS.size() and sections.has_all(REGISTERS.keys())

static func _valid_links(links) -> bool:
	if not links is Dictionary: return false
	for section in links:
		if not REGISTERS.has(section) or not links[section] is Array: return false
		for id in links[section]:
			if not id is String or id=="": return false
	return true

static func _valid_row(row: Dictionary, end_us: int) -> bool:
	if row.has("held") and (not row.held is String or row.held=="" or row.get("destination")!="party"): return false
	if not row.get("version") is int or row.version<1 or not row.get("at") is int or row.at<0 or row.at>end_us:
		return false
	return row.get("destination") in ["party","ended"] and not row.has("location") and _valid_links(row.get("links"))

# Keep a small section in one block. Once split, addresses depend only on
# stable identity, never the holder or the number of later arrivals.
const SINGLE := "all"
const SINGLE_LIMIT := 256

static func _valid_bucket(key, count: int) -> bool:
	if key==SINGLE: return count==1
	return key is String and key.length()==2 and key.is_valid_hex_number(false) and key==key.to_lower()

static func _partition(id: String) -> String:
	return id.sha256_text().left(2)

func _bucket(section: String, id: String) -> String:
	var parts: Dictionary = _directory.get(section,{})
	return SINGLE if parts.is_empty() or parts.has(SINGLE) else _partition(id)

func _group(section: String, bucket: String) -> Dictionary:
	var parts: Dictionary = _directory.get(section,{})
	if not parts.has(bucket): return {"rows":{}}
	var cached: Dictionary = _groups.get_or_add(section,{})
	if cached.has(bucket): return cached[bucket]
	var group := Vault.block(_point.campaign,section+"/group",parts[bucket])
	if group.get("bucket")!=bucket or not group.get("rows") is Dictionary or group.rows.is_empty():
		return {"error":"missing_group/"+section}
	for id in group.rows:
		var row = group.rows[id]
		if not id is String or id=="" or _bucket(section,id)!=bucket or not row is Dictionary:
			return {"error":"invalid_group/"+section}
		if row.get("version")!=preload("../product.gd").RECORD_VERSIONS[section] or not _valid_row(row,_point.end_us) or not Vault.valid_key(row.get("revision")):
			return {"error":"invalid_revision/"+section}
		if not Vault.valid_ref(row.get("body")) or (row.has("definition") and not Vault.valid_ref(row.definition)):
			return {"error":"invalid_reference/"+section}
	cached[bucket] = group
	return group

# S3. Bind direct IDs and owner-certified hosts, including outer carriers.
# An association requires joint resolution. It never grants another site.
func read_for(section: String, scope: Callable) -> Dictionary:
	if _closed or not _deploying or _opening.get("kind")!="campaign" or not scope.is_valid(): return {"error":"unavailable_origin"}
	var request: Dictionary = scope.call()
	if not request.get("deployed") is Array or not request.get("hosts") is Dictionary:
		return {"error":"invalid_scope"}
	# A battle-only entity cannot borrow a campaign identity, even by
	# changing its side. No history or item data leaves this boundary.
	for id in request.get("local_only",[]):
		if id in request.deployed: return {"error":"ambiguous_origin/"+section}
		var page := _group(section,_bucket(section,id))
		if page.has("error"): return page
		if page.rows.has(id): return {"error":"conflicting_origin/"+section}
	if _resume:
		# A roster is immutable at the selected parent. Bodies are restored
		# from the battle point and receive references only, never an interval.
		if section in ["unit","people","vehicles","equipment"]:
			var refs: Dictionary = _basis[section]
			if request.deployed.size()!=refs.size() or not refs.has_all(request.deployed): return {"error":"wrong_deployment"}
			if section!="unit": return {"start":_opening.start,"references":refs.duplicate()}
			return _read(section,request.deployed,{})
		# On same-battle recovery only still pending personal records can
		# be dereferenced. No participant may deploy a second opening state.
		if section!="continuity": return {"error":"not_a_deployment"}
		if not request.get("roster") is Array or _basis[section].size()!=request.roster.size() or not _basis[section].has_all(request.roster):
			return {"error":"incomplete_personal_basis"}
		var records := {}
		var cache := {}
		for id in request.deployed:
			var prior: String = _basis.get(section,{}).get(id,"")
			if prior=="": return {"error":"missing_continuity"}
			var group := _group(section,_bucket(section,id))
			if group.has("error"): return group
			var row: Dictionary = group.rows.get(id,{})
			if row.get("revision")!=prior or row.destination!="party" or row.has("held"): return {"error":"invalid_continuity"}
			var original := _original(section,id,row,cache)
			if original.has("error"): return original
			records[id] = original.duplicate(true)
		var available := []
		for person in _basis[section]:
			if _basis[section][person]!="": available.append(person)
		return {"records":records,"start":_opening.start,"available":available}
	var answer := _read(section,request.deployed,request.hosts)
	if answer.has("error"): return answer
	var refs: Dictionary = _basis.get_or_add(section,{})
	for id in answer.records:
		var value: Dictionary = answer.records[id]
		if value.status in ["found","unseen"]: refs[id] = value.get("revision","")
	answer.initial = _point.parent==""
	return answer

# The session borrows this copy only during its accepted, frozen conclusion.
func parent_disposition() -> Dictionary:
	if _closed or _deploying: return {"error":"no_conclusion_scope"}
	if _use!="campaign" or _point.parent=="": return {}
	var proof: Dictionary = _point.get("proof",{})
	if proof.get("version")!=2 or proof.battle!=_point.battle or proof.branch!=_point.branch or not proof.get("pending") is Array:
		return {"error":"missing_parent_disposition"}
	if Vault.read_point(_point.id)!=_point: return {"error":"changed_origin"}
	if not proof.get("decisions") is Dictionary or not proof.result.get("persons") is Dictionary: return {"error":"invalid_prior_batch"}
	var batch := {}
	for person in proof.pending:
		if batch.has(person) or not proof.decisions.get(person) is Dictionary or not proof.result.persons.get(person) is Dictionary or proof.result.persons[person].get("outcome")!="missing":
			return {"error":"incomplete_prior_batch"}
		batch[person] = proof.decisions[person].duplicate(true)
	return {"pending":batch}

func basis() -> Dictionary:
	return _basis.duplicate(true)

func restore_basis(saved) -> String:
	if not saved is Dictionary: return "missing_basis"
	if _use!="campaign": return "" if saved.is_empty() else "foreign_basis"
	if not _complete(saved): return "incomplete_basis"
	for section in saved:
		if not saved[section] is Dictionary: return "invalid_basis"
		for id in saved[section]:
			if not id is String or id=="": return "invalid_identity"
			var group := _group(section,_bucket(section,id))
			if group.has("error"): return group.error
			if group.rows.get(id,{}).get("revision","")!=saved[section][id]: return "wrong_parent/"+section
	_basis = saved.duplicate(true)
	return ""

# Compare the envelope to the fixed opening, the common cut and the public
# closing facts. Never decide a withdrawal or a change of custody here.
# S6 is opened only by Archive during publication. A suspended record is
# never included in a deployment scope or requested from a missing actor.
func suspended(section: String, decisions: Dictionary) -> Dictionary:
	if _closed or _deploying or _use!="campaign" or not _basis.has(section):
		return {"error":"wrong_publication_scope"}
	var held := {}
	var news := {}
	var parent: Array = _point.get("proof",{}).get("pending",[])
	if decisions.size()!=parent.size() or not decisions.has_all(parent): return {"error":"wrong_pending_batch"}
	if section not in ["continuity","people","equipment"]: return {"records":held}
	# Read the actual held rows, never a second, partial item index.
	var cargo := {}
	if section=="equipment":
		for bucket in _directory.get(section,{}):
			var page := _group(section,bucket)
			if page.has("error"): return page
			for key in page.rows:
				var entry: Dictionary = page.rows[key]
				if not entry.has("held"): continue
				if not decisions.has(entry.held): return {"error":"orphaned_suspension"}
				cargo.get_or_add(entry.held,[]).append(key)
	var cache := {}
	for person in decisions:
		if decisions[person]!=_point.proof.decisions[person].decision.resolved: return {"error":"altered_disposition"}
		var ids: Array = [person]
		if section=="equipment": ids = cargo.get(person,[])
		for id in ids:
			if held.has(id) or _basis[section].has(id): return {"error":"duplicate_suspension"}
			var group := _group(section,_bucket(section,id))
			if group.has("error"): return group
			var row: Dictionary = group.rows.get(id,{})
			if row.get("held")!=person or row.destination!="party": return {"error":"missing_suspension/"+section}
			var original := _original(section,id,row,cache)
			if original.has("error"): return original
			original.held = person
			held[id] = original.duplicate(true)
			news[person] = decisions[person]
	return {"records":held,"revealed":news}

func accept(section: String, data: Dictionary, proof: Dictionary, suspended_rows: Dictionary) -> String:
	if data.get("version")!=1 or not _basis.has(section) or not data.get("records") is Dictionary: return "missing_basis"
	for key in ["battle","branch","seq","at"]:
		if data.get(key)!=proof.get(key): return "foreign_cut"
	var required: Dictionary = _basis[section].duplicate()
	if section=="continuity":
		required = {}
		for id in proof.eligible:
			if not _basis[section].has(id): return "missing_person"
			required[id] = _basis[section][id]
	else:
		if not data.get("added") is Array: return "missing_changes"
		for id in data.added:
			if not id is String or id=="" or required.has(id): return "duplicate_identity"
			required[id] = ""
	for id in suspended_rows:
		if required.has(id): return "duplicate_suspension"
		required[id] = suspended_rows[id].revision
	if data.records.size()!=required.size() or not data.records.has_all(required.keys()): return "incomplete_coverage"
	for id in required:
		var change = data.records[id]
		if not change is Dictionary: return "invalid_change"
		if section=="continuity" and not suspended_rows.has(id): change.prior = required[id]
		if change.get("prior")!=required[id]: return "wrong_parent"
		if suspended_rows.has(id):
			var person: String = suspended_rows[id].held
			var returned: bool = proof.result.revealed[person]=="returned"
			if change.has("held") or change.get("destination")!=("party" if returned else "ended"):
				return "unresolved_suspension"
		elif section=="continuity" and change.get("destination")!=proof.eligible[id]: return "wrong_eligibility"
		elif section=="vehicles" and change.get("destination")!=proof.grants.vehicles.vehicles.get(id,{}).get("destination"):
			return "wrong_vehicle_destination"
		elif section in ["continuity","people"]:
			if proof.pending.has(id)!=(change.get("held")==id): return "different_suspension"
			if proof.result.persons.get(id,{}).get("outcome")=="dead" and change.get("destination")!="ended": return "missing_loss"
		if change.has("held") and not proof.pending.has(change.held): return "unknown_suspension"
		if change.get("op")!="retain" and change.get("version")!=preload("../product.gd").RECORD_VERSIONS[section]:
			return "invalid_record_version"
	return ""

static func _linked(links: Dictionary, hosts: Dictionary) -> bool:
	for kind in links:
		for id in links[kind]:
			if hosts.has(kind) and hosts[kind].has(id): return true
	return false

func _read(section: String, deployed: Array, hosts: Dictionary) -> Dictionary:
	if not REGISTERS.has(section) or not _valid_links(hosts): return {"error":"invalid_scope"}
	if section in ["unit","people","continuity"] and not hosts.is_empty(): return {"error":"private_record"}
	var result := {}
	var buckets := {}
	if not hosts.is_empty(): buckets = _directory.get(section,{}).duplicate()
	for id in deployed:
		if not id is String or id=="": return {"error":"invalid_deployment"}
		buckets[_bucket(section,id)] = true
		result[id] = {"status":"unseen"}
	var blocks := {}
	for bucket in buckets:
		var group := _group(section,bucket)
		if group.has("error"): return group
		for id in group.rows:
			var row: Dictionary = group.rows[id]
			if not result.has(id) and not _linked(row.links,hosts): continue
			if row.has("held"):
				if id in deployed: return {"error":"unavailable_original/"+section}
				continue
			var record := _original(section,id,row,blocks)
			if record.has("error"): return record
			if row.destination=="ended":
				result[id] = {"status":"ended"}
				continue
			result[id] = record.duplicate(true)
	return {"records":result,"start":_opening.start}

func _original(section: String, id: String, row: Dictionary, blocks: Dictionary) -> Dictionary:
	var body := _fetch(section+"/body",row.body,blocks)
	if not body.get(id) is Dictionary or body[id].is_empty(): return {"error":"missing_body/"+section}
	var record := {"status":"found","revision":row.revision,"at":row.at,"version":row.version,
		"destination":row.destination,"links":row.links,"data":body[id]}
	if row.has("definition"):
		var definition := _fetch(section+"/definition",row.definition,blocks)
		if not _valid_definition(definition): return {"error":"missing_definition/"+section}
		record.definition = definition
	return record

func _fetch(kind: String, ref: Dictionary, cache: Dictionary) -> Dictionary:
	var key: String = kind + "/" + ref.battle + "/" + ref.key
	if not cache.has(key): cache[key] = Vault.block(_point.campaign,kind,ref)
	return cache[key]

# S6. Receives owner-approved changes after the common cut and coverage check.
# A directory is private preparation, never a published conclusion.
func prepare(battle: String, branch: String, point_id: String, end_us: int, changes: Dictionary, snapshot: String) -> Dictionary:
	if _closed or _root!=Root.NONE or _opening.get("kind")!="campaign":
		return {"error":"unavailable_origin"}
	if not Vault.valid_key(battle) or not Vault.valid_key(branch) or not Vault.valid_key(point_id) or point_id==_point.id or end_us<_opening.start:
		return {"error":"invalid_endpoint"}
	if snapshot!="" and not Vault.valid_key(snapshot): return {"error":"invalid_snapshot"}
	if not _complete(changes): return {"error":"missing_section"}
	var next := {}
	for section in changes:
		if not changes[section] is Dictionary or not changes[section].get("records") is Dictionary:
			return {"error":"invalid_section"}
		var prepared := _prepare_section(section,battle,end_us,changes[section])
		if prepared.has("error"): return prepared
		next[section] = prepared.parts
	var ref := Vault.put_block(_point.campaign,battle,"directory",{"point":point_id,"branch":branch,"groups":next})
	if ref.is_empty(): return {"error":"directory_write_failed"}
	return {"format":Vault.POINT,"id":point_id,"battle":battle,"branch":branch,"directory":ref,
		"parent":_point.id,"campaign":_point.campaign,"setting":_point.setting,"end_us":end_us,"snapshot":snapshot,
		"saved_at":int(Time.get_unix_time_from_system())}

func _prepare_section(section: String, battle: String, end_us: int, delivery: Dictionary) -> Dictionary:
	var changes: Dictionary = delivery.records
	var parts: Dictionary = _directory.get(section,{}).duplicate()
	var dirty := {}
	var blocks := {}
	var definitions := {}
	var supplied = delivery.get("definitions",{})
	if not supplied is Dictionary: return {"error":"invalid_definitions/"+section}
	for id in changes:
		var change = changes[id]
		if not id is String or id=="" or not change is Dictionary or not change.has("prior"):
			return {"error":"invalid_change/"+section}
		var bucket := _bucket(section,id)
		var group := _group(section,bucket)
		if group.has("error"): return group
		var previous: Dictionary = group.rows.get(id,{})
		if change.prior!=previous.get("revision","") or previous.get("destination")=="ended":
			return {"error":"wrong_parent/"+section}
		if change.get("op") in ["retain","reuse_body"] and not previous.is_empty():
			var retained := _original(section,id,previous,blocks)
			if retained.has("error"): return retained
		if change.get("op")=="retain":
			if previous.is_empty() or change.size()!=2: return {"error":"invalid_reuse/"+section}
			continue
		if change.get("op")=="write" and change.has("definition") and not definitions.has(change.definition):
			var ref := _definition(section,battle,supplied.get(change.definition))
			if ref.is_empty(): return {"error":"invalid_definition/"+section}
			definitions[change.definition] = ref
		var row := _revision(section,previous,change,end_us,definitions)
		if row.has("error"): return row
		if not dirty.has(bucket): dirty[bucket] = {"rows":group.rows.duplicate(),"bodies":{}}
		dirty[bucket].rows[id] = row
		if change.op=="write": dirty[bucket].bodies[id] = change.data
	if dirty.has(SINGLE) and dirty[SINGLE].rows.size()>SINGLE_LIMIT:
		var whole: Dictionary = dirty[SINGLE]
		dirty.erase(SINGLE)
		parts.erase(SINGLE)
		for id in whole.rows:
			var split: Dictionary = dirty.get_or_add(_partition(id),{"rows":{},"bodies":{}})
			split.rows[id] = whole.rows[id]
			if whole.bodies.has(id): split.bodies[id] = whole.bodies[id]
	for bucket in dirty:
		var patch: Dictionary = dirty[bucket]
		if not patch.bodies.is_empty():
			var body := Vault.put_block(_point.campaign,battle,section+"/body",patch.bodies)
			if body.is_empty(): return {"error":"body_write_failed/"+section}
			for id in patch.bodies: patch.rows[id].body = body
		var ref := Vault.put_block(_point.campaign,battle,section+"/group",{"bucket":bucket,"rows":patch.rows})
		if ref.is_empty(): return {"error":"group_write_failed/"+section}
		parts[bucket] = ref
	return {"parts":parts}

static func _revision(section: String, previous: Dictionary, change: Dictionary,
		end_us: int, definitions: Dictionary) -> Dictionary:
	if not _valid_row(change,end_us) or change.at<previous.get("at",0):
		return {"error":"invalid_record/"+section}
	var row := {"revision":Vault.identity(),"at":change.at,"version":change.version,
		"destination":change.destination,"links":change.links}
	if change.has("held"): row.held = change.held
	if change.get("op")=="reuse_body":
		if previous.is_empty() or change.version!=previous.version or change.has("data") or change.has("definition") or change.destination=="ended":
			return {"error":"invalid_reuse/"+section}
		row.body = previous.body
		if previous.has("definition"): row.definition = previous.definition
		return row
	if change.get("op")!="write" or not change.get("data") is Dictionary or change.data.is_empty() or not Data.plain(change.data):
		return {"error":"missing_body/"+section}
	if change.has("definition"): row.definition = definitions[change.definition]
	return row

# Each local token names exactly one certified original for the entire
# delivery. Reuse is explicit, independent of which instance arrives first.
static func _valid_definition(value: Dictionary) -> bool:
	return value.get("original") is String and value.original!="" and value.get("version") is int and value.version>0 and value.get("data") is Dictionary and not value.data.is_empty()

func _definition(section: String, battle: String, spec) -> Dictionary:
	if not spec is Dictionary: return {}
	if not spec.has("from"):
		if not _valid_definition(spec) or not Data.plain(spec): return {}
		return Vault.put_block(_point.campaign,battle,section+"/definition",spec)
	if not spec.from is String or spec.from=="" or spec.has("data"): return {}
	var group := _group(section,_bucket(section,spec.from))
	if group.has("error"): return {}
	var row: Dictionary = group.rows.get(spec.from,{})
	if not row.has("definition") or row.revision!=spec.get("prior"): return {}
	var original := Vault.block(_point.campaign,section+"/definition",row.definition)
	if not _valid_definition(original) or original.original!=spec.get("original") or original.version!=spec.get("version"):
		return {}
	return row.definition

# S9 follows the selected directory, including unchanged ancestor blocks.
func mark_blocks(live: Dictionary) -> bool:
	if _point.parent=="":
		live[_point.initial.key] = true
		return true
	live[_point.directory.key] = true
	for section in _directory:
		for bucket in _directory[section]:
			var key: String = _directory[section][bucket].key
			if live.has(key): continue
			live[key] = true
			var group := _group(section,bucket)
			if group.has("error"): return false
			for row in group.rows.values():
				live[row.body.key] = true
				if row.has("definition"): live[row.definition.key] = true
	return true
