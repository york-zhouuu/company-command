extends RefCounted
## B4. Every consumer receives opaque references from its own publication.
const Vault = preload("../runtime/vault.gd")
const Data = preload("../world/contract.gd")
const ROLES := ["A1","A2","A3","A4","F3"]
var _current := {}
var _keys := {}
var _pages := {}
var _receipts := {}
var _used := {}
var _frames := []
var _shown := []
var _transfers := {}
var _follow := {}
var _next := 0
var _generation := ""
var _handles := {}
var _lookup := {}
var _rules: Dictionary
var _since := 0
var _audience := {}
var _camera := {}

func _init(rules: Dictionary) -> void:
	_rules = rules
	for role in ROLES:
		_current[role] = {"version":0,"rows":{}}
		_keys[role] = {}

func begin_at(at: int) -> void:
	_since = at

func current_grant(token: String) -> bool:
	return token!="" and token==_generation

func invalidate() -> void:
	_generation = Vault.identity()
	_handles.clear()
	_lookup.clear()
	_pages.clear()
	_transfers.clear()
	_follow.clear()
	_camera.clear()

func _id(role: String, key: String) -> String:
	if not _keys[role].has(key): _keys[role][key] = Vault.identity()
	return _keys[role][key]

func publish(scope: Dictionary, views: Dictionary, now: int) -> void:
	var change := {}
	var switched := scope!=_audience
	if switched or _generation=="":
		_receipts.clear()
		invalidate()
		_audience = scope.duplicate()
		for role in ROLES: _keys[role].clear()
	for role in ROLES:
		var prior: Dictionary = _current[role]
		var rows := {}
		var delta := {}
		for key in views[role]:
			var id := _id(role,key)
			var row: Dictionary = views[role][key].duplicate(true)
			var old: Dictionary = prior.rows.get(id,{})
			var previous: int = old.get("revision",0)
			if old.get("data")!=row:
				rows[id] = {"ref":id,"revision":previous+1,"data":row}
				delta[id] = rows[id]
			else: rows[id] = old
		for key in _keys[role].keys():
			if not views[role].has(key): _keys[role].erase(key)
		for id in prior.rows:
			if not rows.has(id): delta[id] = {"ref":id,"withdraw":true}
		if switched or prior.version==0 or not delta.is_empty():
			_current[role] = {"version":prior.version+1,"rows":rows}
			change[role] = {"version":prior.version+1,"items":delta}
			_pages.erase(role)
	if not change.is_empty():
		_next += 1
		_frames.append({"at":now,"frame":_next,"views":change,"post":scope.get("post",""),"term":scope.get("term",0)})
	for ticket in _transfers.keys():
		var permit: Dictionary = _transfers[ticket]
		if _current.A3.rows.get(permit.id,{}).get("revision")!=permit.revision: _transfers.erase(ticket)
	if not _follow.is_empty() and not _current.F3.rows.has(_follow.ref):
		_follow.clear()
		_camera.clear()

func _handle(role: String, id: String) -> String:
	var key := role+"/"+id
	if not _handles.has(key):
		var token := Vault.identity()
		_handles[key] = token
		_lookup[token] = {"role":role,"ref":id}
	return _handles[key]

func _external(role: String, row: Dictionary) -> Dictionary:
	var output := row.duplicate(true)
	output.ref = _handle(role,row.ref)
	if output.has("data"):
		if output.data.has("track"):
			output.data.erase("track")
			output.data.followable = true
		if output.data.has("once"):
			output.data.playable = not _used.has(output.data.once)
			output.data.erase("once")
	return output

func _inside(data: Dictionary, query: Dictionary) -> bool:
	var location: Dictionary = data.get("location",{})
	if query.has("floor") and location.get("floor")!=query.floor: return false
	if query.has("bounds") and location.has("point"):
		if not query.bounds is AABB or not query.bounds.grow(location.get("error",0.0)).has_point(location.point): return false
	return not query.has("types") or data.get("kind") in query.types

func _take(role: String, args: Dictionary) -> Dictionary:
	var current: Dictionary = _current[role]
	var query: Dictionary = args.get("query",{})
	var base: int = args.get("since",0)
	var delta := {}
	var reset: bool = args.get("grant")!=_generation or base<=0 or base!=_receipts.get(role) or not query.is_empty()
	if reset: delta = current.rows
	else:
		for frame in _frames:
			var view: Dictionary = frame.views.get(role,{})
			if view.get("version",0)>base: delta.merge(view.items,true)
	var entries := []
	for item in delta.values():
		if item.has("data") and not _inside(item.data,query): continue
		if item.has("data") and _used.has(item.data.get("once","")): continue
		entries.append(item)
	var token := Vault.identity()
	_pages[role] = {"id":token,"entries":entries,"offset":0,"reset":reset,"offered":{},"filtered":not query.is_empty()}
	return _page(role,token)

func _page(role: String, token: String) -> Dictionary:
	var page: Dictionary = _pages.get(role,{})
	if page.get("id")!=token: return {"status":"refresh"}
	var end := mini(page.entries.size(),page.offset+_rules.page)
	var items: Array = page.entries.slice(page.offset,end,1,true)
	page.offset = end
	for item in items:
		if item.has("data"): page.offered[item.ref] = item.revision
	return {"status":"ok","format":1,"version":_current[role].version,"reset":page.reset,
		"grant":_generation,"page":token,"items":items.map(func(row): return _external(role,row)),"complete":end==page.entries.size()}

func _resolve(role: String, args: Dictionary) -> Dictionary:
	var row: Dictionary = _current[role].rows.get(args.get("ref",""),{})
	if row.is_empty() or args.get("revision")!=row.revision: return {}
	return row.data

func _transfer(args: Dictionary, data: Dictionary) -> Dictionary:
	var to: String = args.get("to","")
	var place: Dictionary = data.get("location",{})
	if to not in ["F3","A1"] or (not place.has("point") and not (to=="A1" and place.has("bearing"))):
		return {"status":"unavailable"}
	if to=="F3" and (data.get("last",false) or not data.has("track")): return {"status":"unavailable"}
	var handle := Vault.identity()
	_transfers[handle] = {"id":args.ref,"revision":args.revision,"target":to}
	return {"status":"ok","selection":handle}

func _redeem(role: String, args: Dictionary) -> Dictionary:
	var token: String = args.get("selection","")
	var entry: Dictionary = _transfers.get(token,{})
	if entry.get("target")!=role: return {"status":"refresh"}
	_transfers.erase(token)
	var row: Dictionary = _current.A3.rows[entry.id].data
	if role=="A1":
		return {"status":"ok","location":row.location.duplicate(true),"at":row.get("at"),"last":row.get("last",false)}
	var key: String = row.track
	if not _keys.F3.has(key): return {"status":"refresh"}
	_follow = {"ref":_keys.F3[key],"token":Vault.identity()}
	return _following(_follow.token,args)

func _following(token: String, args: Dictionary) -> Dictionary:
	if _follow.get("token")!=token: return {"status":"stopped"}
	var item: Dictionary = _current.F3.rows.get(_follow.ref,{})
	if item.is_empty() or not _inside(item.data,args.get("query",{})):
		_follow.clear()
		return {"status":"stopped"}
	return {"status":"ok","follow":token,"sample":_external("F3",item)}

# End confirmation is limited to what the command view can display now.
# Never use the simulation roster to count missing people.
func end_display() -> Dictionary:
	var visible := []
	for row in _current.A1.rows.values():
		if row.data.kind in ["objective","device","briefing"]:
			visible.append(row.data.duplicate(true))
	return {"revision":_current.A1.version,"visible":visible,
		"can_continue":true,
		"warning":"可以继续指挥或组织撤离。报告可能过时。结束时区内存活人员全部归队。正常结束且满足关卡接管条件时，接收现场本队存活人员和实控装备。其余区外未撤人员可能伤亡或失踪，未回收装备会损失。主动放弃不能接管现场。"}

func request(role: String, operation: String, args: Dictionary, now: int) -> Dictionary:
	if role not in ROLES or not Data.plain(args): return {"status":"unavailable"}
	match operation:
		"release":
			_pages.erase(role)
			_receipts.erase(role)
			if role=="F3":
				_follow.clear()
				_camera.clear()
			for token in _lookup.keys():
				if _lookup[token].role==role:
					_handles.erase(role+"/"+_lookup[token].ref)
					_lookup.erase(token)
			if role=="A3": _transfers.clear()
			return {"status":"released"}
		"take":
			if role=="F3": return {"status":"unavailable"}
			var result := _take(role,args)
			result.at = now
			if role=="A4": result.camera = _camera.duplicate(true)
			return result
		"next": return _page(role,args.get("page",""))
		"redeem": return _redeem(role,args)
		"follow":
			if role=="F3": return _following(args.get("follow",""),args)
		"camera":
			if role=="F3" and args.get("bounds") is AABB and args.get("listener") is Vector3:
				_camera = {"bounds":args.bounds,"listener":args.listener,"at":now}
				return {"status":"accepted"}
		"confirm":
			var batch: Dictionary = _pages.get(role,{})
			if batch.is_empty() or batch.get("id")!=args.get("page","") or batch.offset<batch.entries.size(): return {"status":"refresh"}
			if batch.filtered: _receipts.erase(role)
			else: _receipts[role] = _current[role].version
			return {"status":"accepted","version":_current[role].version}
	var mapping: Dictionary = _lookup.get(args.get("ref",""),{})
	if mapping.get("role")!=role: return {"status":"refresh"}
	args = args.duplicate()
	args.ref = mapping.ref
	var data := _resolve(role,args)
	if data.is_empty(): return {"status":"refresh"}
	match operation:
		"check":
			if _used.has(data.get("once","")): return {"status":"expired"}
			return {"status":"current","data":_external(role,_current[role].rows[args.ref]).data}
		"select":
			if role=="A3": return _transfer(args,data)
		"shown":
			if role=="F3" and _follow.get("ref")!=args.ref: return {"status":"refresh"}
			if role!="F3" and _pages.get(role,{}).get("offered",{}).get(args.ref)!=args.revision: return {"status":"refresh"}
			var action: String = args.get("action","shown")
			if action not in ["shown","start","stop","failed"]: return {"status":"invalid_request"}
			var event: String = data.get("once","") if action in ["start","shown"] else ""
			if event!="":
				if _used.has(event) or now>=data.until: return {"status":"expired"}
				_used[event] = now
			var record := {"role":role,"at":now,"frame":_next,"ref":args.ref,"revision":args.revision,"action":action}
			if _shown.is_empty() or _shown.back()!=record: _shown.append(record)
			return {"status":"accepted"}
	return {"status":"unavailable"}

func history(at: int, role: String) -> Dictionary:
	return _history(at,role,false)

func _history(at: int, role: String, internal: bool) -> Dictionary:
	if role not in ROLES or at<_since: return {"status":"unrecorded"}
	var allowed := {}
	var rendered := []
	var frame := 0
	var position := {}
	for change in _frames:
		if change.at>at: break
		frame = change.frame
		position = {"post":change.post,"term":change.term}
		for item in change.views.get(role,{}).get("items",{}).values():
			if item.has("withdraw"): allowed.erase(item.ref)
			elif internal: allowed[item.ref] = item
			else:
				var row: Dictionary = item.duplicate(true)
				if row.data.has("track"):
					row.data.erase("track")
					row.data.followable = true
				if row.data.has("once"):
					row.data.playable = _used.get(row.data.once,at+1)>at
					row.data.erase("once")
				allowed[item.ref] = row
	if frame==0: return {"status":"unrecorded"}
	for entry in _shown:
		if entry.at<=at and entry.role==role: rendered.append(entry)
	return {"status":"ok","at":at,"seat":position,"permitted":allowed,"feedback":rendered,
		"presented":rendered.filter(func(row): return row.action in ["shown","start"])}.duplicate(true)

func capture() -> Dictionary:
	return {"current":_current,"keys":_keys,"used":_used,"frames":_frames,"shown":_shown,"counter":_next,
		"since":_since,"audience":_audience,"accepted":_receipts}

func restore(state: Dictionary, at: int) -> bool:
	if not state.get("frames") is Array or not state.get("shown") is Array or state.get("counter")!=state.frames.size(): return false
	if not state.frames.is_empty() and state.frames.back().at>at: return false
	_current = state.current
	_keys = state["keys"]
	_frames = state.frames
	_shown = state.shown
	_next = state.counter
	_audience = state.audience
	_used = state.used
	_since = state.since
	_receipts = state.accepted
	invalidate()
	for role in ROLES:
		if not _current.has(role) or not _keys.has(role): return false
		if _next>0 and _history(at,role,true).get("permitted")!=_current[role].rows: return false
	return true
