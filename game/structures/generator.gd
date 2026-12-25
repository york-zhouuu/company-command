extends RefCounted
## Finite layout search. Each plot has an independent deterministic order.
## Alternatives can replace room partitions, a floor or a complete footprint.
const Partition = preload("partition.gd")
const Blueprint = preload("blueprint.gd")
const Kit = preload("../resources/building_kit.gd")
var kit = Kit.new()
var mechanisms := {}
var sites = {}
var job = ""
var choices = []
var indices = []
var adopted = {}
var error = ""
var dead = false
var tried = 0
var selected = {}

func prepare(id: String, source: Dictionary, content: Dictionary) -> String:
	if not job.is_empty():
		return "" if id == job and sites == source and not dead else "obsolete_candidate"
	job = id
	sites = source.duplicate(true)
	var issue: String = kit.freeze(content.get("buildings",{}),content.get("sensory",{}))
	if issue != "":
		return "G6/"+issue
	var plots = source.get("plots",{})
	if not plots is Dictionary or (plots.is_empty() and (source.get("required",false) or not source.get("bindings",[]).is_empty())):
		return "missing_sites"
	if plots.is_empty():
		adopted = {"version":1,"revision":kit.revision,"sites":sites,"rows":{},"origins":{},"locations":{},
			"openings":{},"spaces":{},"graph":{},"loads":{},"contacts":{}}
		return ""
	if kit.data.is_empty() or not source.has("terrain") or not source.get("seed",0) is int:
		return "missing_building_basis"
	for key in plots:
		var plot = plots[key]
		if not key is String or not key.is_valid_filename() or not plot is Dictionary or not plot.get("group") is String or not plot.get("origin") is Vector3 or not plot.get("bounds") is AABB or not plot.has("grade"):
			return "invalid_plot/"+str(key)
		var allowed = plot.get("plans",[])
		var mode = plot.get("mode","fixed")
		if not mode in ["fixed","constrained","generated"] or not allowed is Array or allowed.is_empty():
			return "layout_choices/"+key
		if mode == "fixed" and allowed.size() != 1:
			return "unspecified_fixed_plan/"+key
		var candidates = []
		for variant in allowed:
			var template: Dictionary = kit.data.get("plans",{}).get(variant,{})
			if template.is_empty():
				return "missing_plan/"+str(variant)
			var prior = plot.get("preference",{}).get(variant,0)
			var rank = JSON.stringify([source.get("seed",0),plot.group,key,variant]).sha256_text()
			var partition = Partition.new()
			var issue_code: String = partition.configure(template,rank,mode)
			if issue_code!="":
				return issue_code+"/"+key
			candidates.append({"id":variant,"rank":rank,"preference":prior,"partition":partition})
		if candidates.is_empty():
			return "no_matching_plan/"+key
		candidates.sort_custom(func(a,b): return a.rank<b.rank if a.preference==b.preference else a.preference>b.preference)
		choices.append({"key":key,"items":candidates})
		indices.append(0)
	choices.sort_custom(func(a,b): return a.key<b.key if a.items.size()==b.items.size() else a.items.size()<b.items.size())
	return ""

static func _matches(input: Dictionary, locks: Dictionary) -> bool:
	for path in locks:
		var item = input
		for key in path.split("/"):
			if item is Array and key.is_valid_int() and key.to_int() < item.size() and key.to_int() >= 0:
				item = item[key.to_int()]
			elif item is Dictionary and item.has(key):
				item = item[key]
			else:
				return false
		if item != locks[path]:
			return false
	return true

func _next() -> bool:
	for i in range(indices.size()-1,-1,-1):
		if choices[i].items[indices[i]].partition.advance():
			return true
		indices[i] += 1
		if indices[i] < choices[i].items.size():
			return true
		indices[i] = 0
	return false

func continue_build(id: String, budget: int) -> String:
	if dead or id != job:
		return "obsolete_candidate"
	if not adopted.is_empty() or error != "":
		return error
	while budget > 0:
		budget -= 1
		tried += 1
		var build = Blueprint.new(kit)
		build.mechanisms = mechanisms
		var failure = ""
		for i in choices.size():
			var option = choices[i]
			var key: String = option.key
			var name = option.items[indices[i]].id
			selected[key] = name
			var assigned = option.items[indices[i]].partition.assign(kit.data.plans[name])
			if not _matches(assigned,sites.plots[key].get("locks",{})):
				failure = "locked/"+key
				break
			failure = build.build(key,sites.plots[key],assigned)
			if failure != "":
				break
		if failure == "":
			var result: Dictionary = build.seal()
			if not result.has("error"):
				adopted = result
				adopted.sites = sites
				adopted.selected = selected.duplicate()
				return ""
			failure = result.error
		if not _next():
			error = "no_layout/"+failure
			return error
	return "preparing"

func cancel() -> void:
	dead = true
	adopted = {}
	choices.clear()
	indices.clear()

func resolve_initial(id: String, key: String) -> Dictionary:
	if id != job or dead or adopted.is_empty():
		return {"status":"obsolete"}
	if not adopted.locations.has(key):
		return {"status":"unknown_place"}
	var location: Dictionary = adopted.locations[key]
	return {"status":"ok","site":location.duplicate(true)}

func recover(id: String, original: Dictionary, content: Dictionary) -> String:
	job = id
	var problem: String = kit.freeze(content.get("buildings",{}),content.get("sensory",{}))
	if problem != "" or original.get("version") != 1 or original.get("revision") != kit.revision:
		return "building_origin_version"
	for field in ["origins","rows","graph","contacts","openings","loads","sites","locations","spaces"]:
		if not original.get(field) is Dictionary:
			return "incomplete_origin/"+field
	for key in original.origins:
		if not original.rows.has(key) or original.origins[key].key != key or not original.graph.get("nodes",{}).has(key):
			return "invalid_foundation/"+key
	adopted = original.duplicate(true)
	sites = adopted.sites
	return ""

func bind_initial(entities: Dictionary, bindings: Array) -> String:
	for ref in bindings:
		var result = resolve_initial(job,ref.place)
		if result.status != "ok" or not entities.get(ref.owner,{}).has(ref.id):
			return "unresolved_binding/"+ref.id
		var target: Dictionary = entities[ref.owner][ref.id]
		var anchor: Dictionary = result.site
		if not entities.get("H1",{}).has(anchor.host):
			return "missing_mount_or_place/"+ref.id
		if anchor.mount:
			var base: Dictionary = entities.H1[anchor.host].placement
			if ref.owner != "E5" or base.has("host"):
				return "mount_owner/"+ref.id
			var t = Transform3D(base.get("basis",Basis.IDENTITY),base.point)
			target.placement = {"point":t.affine_inverse()*anchor.point,"host":anchor.host,"relation":"mounted"}
		else:
			target.placement = {"point":anchor.point}
	return ""
