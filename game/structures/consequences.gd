extends RefCounted
## H2 owns physical consequences. The recipient owns any injury,
## re-planning, equipment loss or completion decision.
const Blueprint = preload("blueprint.gd")
const Fracture = preload("fracture.gd")
const Solid = preload("solids.gd")
var result = {"edits":{},"births":{},"messages":{},"responses":{},"impacted":{},"signals":[],
	"record":{},"interrupt":{},"anchor":""}
var kit
var stamp: String
var current: Dictionary
var _at: int
var _signals = {}

func _init(catalog, rows: Dictionary, cut: Dictionary, generation: int) -> void:
	kit = catalog
	current = rows
	_at = cut.at
	stamp = str(generation)+"/"+str(cut.seq+1)
	result.anchor = rows.keys().front()
	result.record = {"version":1,"at":cut.at,"basis":cut.seq,"removed_mass":{},"derived":{},
		"areas":{},"sources":[],"measures":{},"intervals":{},"reactions":[]}

func notify(id: String, target: String, data: Dictionary) -> void:
	result.messages.get_or_add(id,[]).append({"role":target,"data":data})

func stimulus(part: Dictionary, kind: String, where: Vector3, from: int) -> void:
	var identity = JSON.stringify([part.key,kind])
	if _signals.has(identity):
		return
	_signals[identity] = true
	result.record.reactions.append({"part":part.key,"kind":kind,"from":from,"to":_at,"point":where})
	var senses = kit.data.materials[part.material].get("signals",{}).get(kind,{})
	for name in senses:
		var sense = senses[name]
		result.signals.append({"kind":name,"start":mini(_at,from+1) if kind in ["travel","strain"] else _at,"point":where,"radius":sense.radius,"data":sense.data.duplicate(true)})

func lost(id: String, kind: String, reason: String, details: Dictionary) -> void:
	var message = {"type":reason,"subject":id,"at":_at,"basis":details}
	if reason != "pressure" or details.change != "end":
		result.interrupt[id] = reason
	result.impacted[id] = true
	notify(id,"E3",message)
	var receiver = {"vehicle":"H3","component":"H3","device":"E5","person":"H4"}.get(kind)
	if receiver!=null:
		notify(id,receiver,message)

func _delta(key: String, row: Dictionary, parent: String, sampled := false) -> void:
	if not current.has(key):
		row.parent_source = parent
		result.births[key] = row
		result.record.derived[key] = {"source":parent,"parent":row.structure.get("parent",parent)}
	else:
		for field in ["structure","geometry","placement","support","passage"]:
			if row.has(field) and current[key].get(field)!=row[field]:
				result.edits.get_or_add(key,{})[field] = row[field]
	if not sampled and (result.births.has(key) or result.edits.has(key)):
		for role in ["D3","D4"]:
			notify(key,role,{"type":"structural_change","target":key,"source":parent,
				"supported":row.get("support",{}).get("active"),"opening":row.get("passage",{}).get("open"),
				"at":_at,"version":row.geometry.version,"prior":current.get(key,{}).get("geometry",{}).get("version")})

func publish(parts: Dictionary, graph: Dictionary, source: Callable, sampled: Dictionary) -> void:
	var changed = {}
	for id in parts:
		var p = parts[id]
		var before = current.get(id,{}).get("structure",{})
		if before!=p and not sampled.has(id):
			p.revision += 1
			changed[p.source] = true
		var shape = Blueprint.fixture(p,graph,kit)
		_delta(id,shape,p.source,sampled.has(id))
	for id in parts:
		var mount: Dictionary = parts[id].get("hinge",{})
		if mount.has("host") and changed.has(mount.host): changed[parts[id].source] = true
	for key in changed:
		var blueprint = source.call("original",key,{}).member
		if blueprint.sides.size()<2:
			continue
		var specification = kit.data.members[blueprint.profile]
		var axis: int = specification.axis
		var areas = Fracture.openings(blueprint,parts,axis)
		var used = {}
		for area in areas:
			if not area.has_volume():
				continue
			var box: AABB = parts.get(key,blueprint).frame*area
			var id = JSON.stringify(["opening",key,var_to_bytes(area).hex_encode()])
			used[id] = true
			var link = {"axis":axis,"key":id,"local":area,"region":box,"sides":blueprint.sides,"open":true,"leaf":key,"unrestricted":true,
				"width":area.size[2 if axis==0 else 0],"height":area.size[2 if axis==1 else 1],
				"methods":specification.get("breach_methods",[]),"directions":specification.get("directions",[]),
				"capacity":specification.get("capacity",2147483647)}
			var opening = Blueprint.aperture(link)
			_delta(id,opening,key)
			result.record.areas[id] = box
		for id in current:
			var old = current[id]
			if not old.has("passage") or old.passage.get("leaf","")!=key or used.has(id):
				continue
			var link: Dictionary = old.passage.duplicate(true)
			if old.has("parent_source"):
				link.open = false
			elif parts.has(key):
				var part: Dictionary = parts[key]
				var joint: Dictionary = part.get("hinge",{})
				if joint.has("model") and not part.get("loose",false) and not part.get("moving",false):
					var anchor: Dictionary = parts.get(joint.host,{})
					link.operable = part.pieces.any(func(p):return p.box.intersects(joint.attachment)) and anchor.get("pieces",[]).any(func(p):return p.box.intersects(joint.mount))
					link.open = joint.fraction>0 or part.pieces.is_empty()
				elif part.get("loose",false) or part.get("moving",false) or part.pieces.is_empty():
					link.operable = false
					link.open = not part.pieces.any(func(p):return (part.frame*p.box).encloses(link.region))
			_delta(id,Blueprint.aperture(link),key)
