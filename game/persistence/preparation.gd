extends RefCounted
## X2. An immutable revision belongs to one parent and one planning branch.
## Look up the identical batch before consulting a newer revision.
const Vault = preload("../runtime/vault.gd")
const Unit = preload("../people/unit.gd")
const Authority = preload("../action/preparation.gd")
const Catalog = preload("../resources/formation_catalog.gd")
const ROOT := "user://campaign-preparation/"
var _parent := ""
var _stamp := 0
var _roster := {}

static func root_key(definition: Dictionary, at: int) -> String:
	return ("formation/1/"+str(at)+"/"+var_to_str(definition)).sha256_text().left(32)

# A locally founded campaign receives a separate management record.
# An imported history, replay or point by itself carries no such grant.
static func register(root: Dictionary, definition: Dictionary) -> String:
	var modules: Dictionary = definition.modules
	var formation: String = modules.E1.formation.id
	var policy: Dictionary = modules.G6.formations[formation].get("management",{})
	if policy.is_empty(): return ""
	var grant := {"root":root.id,"campaign":root.campaign,"seat":policy.seat,"unit":formation,"initial":root.initial}
	return Vault.publish(ROOT+"owners/"+root.campaign,grant)

static func entitled(parent: Dictionary, roster: Dictionary) -> bool:
	if not Vault.valid_key(parent.campaign): return false
	var grant: Dictionary = Vault.probe(ROOT+"owners/"+parent.campaign).get("value",{})
	if grant.get("campaign")!=parent.campaign or grant.unit!=roster.id or grant.seat!=roster.get("management",{}).get("seat"): return false
	var seen := {}
	while parent.parent!="":
		if seen.has(parent.id): return false
		seen[parent.id] = true
		parent = Vault.read_point(parent.parent)
		if parent.get("campaign")!=grant.campaign: return false
	return parent.id==grant.root and parent.initial==grant.initial

func select(selection: Dictionary, definition: Dictionary, campaign) -> bool:
	if selection.get("kind")=="new":
		if not selection.get("start") is int or selection.start<0 or not preload("../world/contract.gd").plain(definition): return false
		var modules: Dictionary = definition.get("modules",{})
		if not modules.has_all(["E1","D4","C2"]) or not definition.has("entities"): return false
		if preload("../scenario/entry.gd").address_of(definition).get("id","")=="": return false
		var side: String = modules.D4.get("extraction",{}).get("side","")
		var plan := Catalog.freeze(definition,side,true)
		if plan.has("error"): return false
		_stamp = selection.start
		_parent = root_key(definition,_stamp)
		_roster = Unit.initial_management(plan)
	elif selection.get("kind")=="point":
		var parent := Vault.read_point(selection.get("point",""))
		if parent.has("error") or parent.campaign!=selection.get("campaign") or parent.parent=="" or parent.proof.result.get("final",false): return false
		var original: Dictionary = campaign.published_roster(parent)
		if original.has("error"): return false
		if not entitled(parent,original.data): return false
		_roster = original.data
		_parent = parent.id
		_stamp = parent.end_us
	return not _roster.get("management",{}).is_empty()

static func _path(parent: String, branch: String, revision: int) -> String:
	return ROOT+parent+"/"+branch+"/"+str(revision)

static func read(parent: String, ref: Dictionary) -> Dictionary:
	if parent!=ref.get("parent") or not Vault.valid_key(ref.get("branch")) or not ref.get("revision") is int or ref.revision<=0: return {}
	var row: Dictionary = Vault.probe(_path(parent,ref.branch,ref.revision)).get("value",{})
	if row.get("ref")!=ref or row.get("version")!=1 or row.get("previous")!=ref.revision-1 or not Vault.valid_key(ref.get("batch")) or not row.get("body") is Dictionary: return {}
	return row if Unit.readable_preparation(row.body,ref) else {}

func edit(branch: String, previous: int, batch: String, requests: Array) -> Dictionary:
	if not Vault.valid_key(branch) or not Vault.valid_key(batch) or previous<0 or not preload("../world/contract.gd").plain(requests): return {"status":"invalid"}
	var ref := {"parent":_parent,"branch":branch,"batch":batch,"revision":previous+1}
	var path := _path(_parent,branch,previous+1)
	var found := Vault.probe(path)
	if not found.has("absent"):
		if found.has("error"): return {"status":"unknown"}
		if found.value.ref!=ref or found.value.requests!=requests: return {"status":"conflict"}
		return {"status":"published","preparation":ref}
	var prior := {}
	if previous>0:
		var old: Dictionary = Vault.probe(_path(_parent,branch,previous)).get("value",{})
		if old.is_empty() or read(_parent,old.ref)!=old or old.ref.branch!=branch or old.ref.revision!=previous: return {"status":"stale"}
		prior = old.body
		if batch in prior.batches: return {"status":"conflict"}
	var approval := Authority.decide(_roster,requests)
	if approval.is_empty(): return {"status":"unavailable"}
	var body := Unit.prepare(_roster,prior,approval,_stamp,ref)
	if body.is_empty(): return {"status":"conflict"}
	var issue := Vault.publish(path,{"ref":ref,"version":1,"previous":previous,"requests":requests,"body":body})
	return {"status":"published","preparation":ref} if issue=="" else {"status":issue}

func view(ref: Dictionary) -> Dictionary:
	var row := read(_parent,ref)
	if row.is_empty(): return {"status":"unavailable"}
	return Unit.prepared_page(_roster,row.body)

func page(offset: int, count: int) -> Dictionary:
	if _parent=="" or offset<0 or count<1: return {"error":"invalid_page"}
	var choices := []
	var incomplete := false
	var folder := ROOT+_parent
	if DirAccess.dir_exists_absolute(folder):
		var root := DirAccess.open(folder)
		if root==null: return {"error":"list_unavailable"}
		for branch in root.get_directories():
			if not Vault.valid_key(branch) or root.is_link(branch): continue
			var dir := DirAccess.open(folder+"/"+branch)
			if dir==null:
				incomplete = true
				continue
			for file in dir.get_files():
				if not file.is_valid_int() or dir.is_link(file) or str(int(file))!=file: continue
				var item := Vault.probe(_path(_parent,branch,int(file)))
				var ref = item.get("value",{}).get("ref")
				if not ref is Dictionary or ref.get("branch")!=branch or ref.get("revision")!=int(file) or read(_parent,ref).is_empty():
					incomplete = true
					continue
				choices.append(ref)
	return {"items":choices.slice(offset,offset+count),"total":choices.size(),"incomplete":incomplete}
