extends RefCounted
## Materialize all purposes from the same authorized set. No world reader.
var _surface: Callable
var _rules: Dictionary
var _views: Dictionary
var _known := {}
var issue := ""

func _init(rules: Dictionary, resolve: Callable) -> void:
	_rules = rules
	_surface = resolve

func _item(role: String, id: String, field: Dictionary) -> void:
	_views[role][id] = field.duplicate(true)

func _point(data: Dictionary) -> void:
	if data.get("field") in ["position","mark"] and data.get("value") is Vector3:
		var precision = data.get("precision")
		if precision is int or precision is float:
			data.location = {"point":data.value,"error":precision}
		elif data.field=="mark":
			data.location = {"point":data.value,"error":_rules.step}
		data.erase("value")
	var location: Dictionary = data.get("location",{})
	if location.has("point"):
		var step := maxf(location.get("error",_rules.step),_rules.step)
		location.point = location.point.snapped(Vector3.ONE*step)
		location.error = step

func _display(id: String, row: Dictionary) -> void:
	var item := row.duplicate(true)
	_point(item)
	var surface: Dictionary = item.get("surface",{})
	item.erase("surface")
	var track: String = item.get("track","")
	item.erase("track")
	var location: Dictionary = item.get("location",{})
	var person: String = item.get("person","")
	if person!="" and _known.has(person):
		if item.has("signs") or item.get("field")=="condition":
			_item("A2",id,{"kind":"appearance","person":person,"at":item.get("at"),"source":item.get("source","unknown"),
				"signs":item.get("signs",[]),"condition":item.get("value")})
	if item.kind=="device" and location.has("point") and not item.stale and item.field=="position":
		track = id
	if track!="" and location.has("point") and not item.get("last",false) and not item.get("stale",false):
		_item("F3",track,{"kind":"sample","location":location,"at":item.at,"until":mini(item.until,item.get("stale_at",item.until))})
		item.track = track
	else: item.erase("track")
	_item("A3",id,item)
	if item.get("last",false) or item.get("stale",false): return
	var scene := item.duplicate(true)
	scene.erase("track")
	if not surface.is_empty():
		var patch: Dictionary = _surface.call(surface)
		if patch.is_empty():
			issue = "H2/observation_basis"
			return
		scene.patch = patch
	if item.get("sense")=="sound":
		if not location.has("bearing") or not item.has("until"): return
		scene.once = id
	if item.get("kind")=="B2" and item.has("until") and item.get("sense") in ["sound","light"]:
		scene.erase("text")
		_item("A4",id,scene)
	elif item.get("kind") in ["observation","friendly"] or scene.has("patch"):
		_item("A4",id,scene)

func _conflicts() -> void:
	var by_name := {}
	for row in _views.A3.values():
		if row.has("person") and row.get("location",{}).has("point"):
			by_name.get_or_add(row.person,[]).append(row)
	for collection in by_name.values():
		for a in collection:
			for b in collection:
				if a==b or a.get("at")!=b.get("at"): continue
				if a.location.point.distance_to(b.location.point)>a.location.error+b.location.error:
					a.disputed = true
	if not by_name.is_empty():
		_item("A3","known",{"kind":"located_people","count":by_name.size()})

func build(base: Dictionary, list: Dictionary, choices: Dictionary, batches: Dictionary, automatic: Dictionary) -> Dictionary:
	_views = {"A1":{},"A2":{},"A3":{},"A4":{},"F3":{}}
	issue = ""
	_known = list.get("people",{})
	for role in ["A3","A4"]:
		_item(role,"base",{"kind":"map","public":base})
	for key in batches.goals:
		var item := {"kind":"objective","goal":batches.goals[key]}
		for role in ["A1","A3"]: _item(role,"objective/"+key,item)
	if list.is_empty(): return _views
	for name in ["contacts","assignments"]:
		for key in choices[name]:
			_item("A1",name+"/"+key,{"kind":name,"target":choices[name][key]})
	for key in batches.orders:
		_item("A1","order/"+key,{"kind":"order","order":batches.orders[key]})
	for key in _known:
		_item("A2","person/"+key,{"kind":"person","person":key,"fields":_known[key]})
	for key in list.posts:
		_item("A2","post/"+key,{"kind":"post","post":key,"details":list.posts[key]})
	for file in list.files:
		_item("A2","file/"+file.reference,{"kind":"lookup","document":file})
	for key in batches.briefing:
		var data: Dictionary = batches.briefing[key].duplicate(true)
		var surface: Dictionary = data.get("surface",{})
		data.erase("surface")
		var id: String = "brief/"+key
		_item("A1",id,{"kind":"briefing","report":data})
		if data.kind in ["C2","B1","D1","notice"]: _item("A2",id,{"kind":"briefing","report":data})
		if not surface.is_empty(): data.surface = surface
		if not data.get("location",{}).is_empty() or data.has("mark") or data.kind=="B1":
			_display(id,data)
	for key in batches.reports:
		var sample: Dictionary = batches.reports[key].duplicate(true)
		sample.kind = "device"
		if sample.field!="mark" and sample.get("identified",false) and _known.has(sample.source):
			sample.person = sample.source
		sample.erase("identified")
		if sample.field=="progress": _item("A1","report/"+key,sample)
		else: _display("report/"+key,sample)
	for key in automatic: _display(key,automatic[key])
	_conflicts()
	return _views
