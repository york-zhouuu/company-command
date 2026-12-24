extends RefCounted
## A fixed patch and its socket keep their identity after a replacement.
static func identity(root: String,key: String) -> String:
	return JSON.stringify(["H3",root,key])

static func build(root: String,model: String,spec: Dictionary,placement: Dictionary) -> Dictionary:
	var state := {"model":model,"revision":1,"parts":{},"uses":{},"pressure":{},"sources":{},"loads":{},
		"next":-1,"progress":{},"recovery":{"completed":""},"released":{}}
	for k in spec.parts:
		var rule: Dictionary = spec.parts[k]
		state.parts[k] = {"remaining":float(rule.strength),"strain":0.0,"open":rule.get("passage",{}).get("open",false),
			"braced":false,"free":false,"isolated":false,"revision":1}
	var rows := {root:{"kind":"vehicle","placement":placement.duplicate(true),"pose":spec.get("pose","normal"),
		"hull":state,"mass":float(spec.mass),"mobility":spec.get("mobility",{"methods":[]}).duplicate(true),
		"geometry":{"node":true,"version":1,"physical":false,"uses":[]}}}
	for key in spec.parts:
		var rule: Dictionary = spec.parts[key]
		var id := identity(root,key)
		var link := {"host":root,"relation":"component","point":rule.frame.origin,"basis":rule.frame.basis}
		var row := {"kind":"component","placement":link,"mass":float(rule.mass),"socket":rule.get("socket",[]).duplicate()}
		if rule.get("seat",false): row.capacity = 1
		row.merge(projection(root,key,spec,state))
		rows[id] = row
	return rows

# Least fixed point. A detached loop of braces cannot support itself.
static func bearing(spec: Dictionary,state: Dictionary) -> Dictionary:
	var valid := {}
	var changed := true
	while changed:
		changed = false
		for k in spec.parts:
			if valid.has(k): continue
			var p: Dictionary = spec.parts[k]
			var s: Dictionary = state.parts[k]
			var supports: Array = p.get("supports",[])
			if s.remaining<=p.strength*p.get("failure",0.0) and not s.braced: continue
			if s.braced or supports.is_empty() or supports.any(func(parent):return valid.has(parent)):
				valid[k] = true
				changed = true
	return valid

static func capacity(state: Dictionary,spec: Dictionary,k: String) -> float:
	var p: Dictionary = spec.parts[k]
	var s: Dictionary = state.parts[k]
	if s.braced: return p.get("brace_load",0.0)
	if not bearing(spec,state).has(k) or s.remaining<=p.strength*p.get("failure",0.0): return 0.0
	return p.get("bearing",0.0)*s.remaining/p.strength

static func projection(root: String,k: String,spec: Dictionary,state: Dictionary) -> Dictionary:
	var p: Dictionary = spec.parts[k]
	var s: Dictionary = state.parts[k]
	var fixed := bearing(spec,state)
	var attached := fixed.has(k)
	var ratio: float = s.remaining/p.strength
	var socket_state := {"vehicle":root,"part":k,"mounted":attached and ratio>p.get("detach",0.0),
		"links":[],"blocked":[]}
	if not s.isolated and attached and ratio>p.get("disconnect",0.0):
		for other in p.get("links",[]):
			if fixed.has(other) and state.parts[other].remaining>spec.parts[other].strength*spec.parts[other].get("disconnect",0) and not state.parts[other].isolated: socket_state.links.append(other)
	else:
		socket_state.blocked = p.get("supply",[]).duplicate()
	var hold := attached and (s.braced or ratio>p.get("failure",0.0))
	var trapped: bool = not s.free and ratio<=p.get("jam",-1.0)
	var view := {"hull":{"interface":socket_state,"usable":hold and not trapped,"trapped":trapped,"revision":s.revision},
		"support":{"active":hold,"span":identity(root,k),"sample_limit":spec.tolerance,
			"bearing":capacity(state,spec,k)}}
	var solids := {}
	var clear: bool = s.open and not trapped
	if p.has("passage"):
		var link: Dictionary = p.passage.duplicate(true)
		link.erase("exterior")
		link.open = clear or s.remaining<=0
		link.width = maxf(0.0,link.width-s.strain) if not s.free else link.width
		link.key = identity(root,k)
		link.vehicle = true
		link.axis = link.get("axis",p.get("axis",0))
		link.region = p.frame*p.box
		link.capacity = link.get("capacity",1)
		view.passage = link
	if ratio>0 and not clear:
		var box: AABB = p.box
		var axis: int = p.get("axis",0)
		var size := box.size
		size[axis] = maxf(minf(spec.tolerance,size[axis]),size[axis]*ratio)
		box.position += (box.size-size)*0.5 + p.get("bend",Vector3.ZERO)*s.strain
		box.size = size
		solids[k] = {"box":box,"material":p.material,"layer":k,"uses":p.get("uses",["physical","light","sound","vibration"]),
			"features":p.get("damaged_features",[]) if ratio<1 else p.get("features",[])}
	view.geometry = {"id":identity(root,k),"version":s.revision,"deformed":s.strain>0 and not s.free,"physical":not solids.is_empty(),
		"uses":[] if solids.is_empty() else ["light","sound","vibration"],"solids":solids}
	if p.has("passage"):
		view.geometry.aperture = p.box
		view.geometry.uses.append("aperture")
	return view

# The vibration path belongs to this load-bearing vehicle instance.
static func signals(root: String,profiles: Dictionary) -> Dictionary:
	var local := profiles.duplicate(true)
	if local.has("vibration"): local.vibration.data.medium = root
	return local

static func absorb(state: Dictionary,spec: Dictionary,k: String,work: float,at: int) -> void:
	var p: Dictionary = spec.parts[k]
	var s: Dictionary = state.parts[k]
	var old: float = s.remaining
	s.remaining = maxf(0,old-work)
	if s.remaining==old: return
	s.strain = (1.0-s.remaining/p.strength)*p.get("deformation",0.0)
	s.revision += 1
	s.free = false
	s.braced = false
	if p.has("release") and not state.released.has(k) and s.remaining<=p.release.get("threshold",0):
		state.released[k] = true
		state.sources[k] = {"remaining":float(p.release.reserve),"rooms":{},"since":at,"due":at+spec.period}

static func uses_for(root: String,spec: Dictionary,state: Dictionary,rows: Dictionary,capacity: Callable,station: Callable,cut: Dictionary) -> Dictionary:
	var values := {}
	for name in spec.get("uses",{}):
		var use: Dictionary = spec.uses[name]
		var value := {"fixed":true,"devices":{},"operator":"","available":true,"review":-1}
		for k in use.get("fixed",[]):
			if not projection(root,k,spec,state).hull.usable: value.fixed = false
		value.available = value.fixed
		for k in use.get("devices",{}):
			var id := identity(root,k)
			var result := {"status":"absent"}
			for child in rows[id].get("members",[]):
				if not rows.has(child) or rows[child].kind!="device": continue
				result = capacity.call(child,use.devices[k],cut)
				result.erase("seq")
				result.erase("at")
				result.erase("revision")
				if result.status in ["missing_basis","forbidden","obsolete","not_ready"]: return {"error":"device/"+result.status}
				if result.get("until",-1)>=0: value.review = earlier(value.review,result.until)
			value.devices[k] = result
			value.available = value.available and result.status in ["ok","limited"] and projection(root,k,spec,state).hull.interface.mounted
		if use.has("station"):
			var seat := identity(root,use.station)
			for actor in rows[seat].get("members",[]):
				if not rows.has(actor) or rows[actor].kind!="person": continue
				var able: Dictionary = station.call(actor,use.get("action",name),cut)
				if able.status=="missing_basis": return {"error":"station_basis"}
				if able.status=="ok": value.operator = actor
				value.review = earlier(value.review,able.get("until",-1))
			value.available = value.available and value.operator!="" and projection(root,use.station,spec,state).hull.usable
		values[name] = value
	return {"values":values}

static func earlier(a: int,b: int) -> int:
	return b if a<0 else (a if b<0 else mini(a,b))
