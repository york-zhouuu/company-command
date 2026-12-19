extends RefCounted
## D1 / D5 exercise. A publication, a transmission and an individual's
## applicable version have different identities and different owners.
const Field=preload("res://bridges/field.gd")
const Channels=preload("res://bridges/channels.gd")
var versions:=[]
var _requests:={}
var _current:={}
var _net
var _knowledge
var _config:Dictionary

func _init(cfg:Dictionary, net, knowledge):
	_config=cfg
	_net=net
	_knowledge=knowledge

func issue(at:int,lane:int,limit:String,request:String="",original:String="") -> bool:
	if lane not in [-1,0,1] or (lane==-1 and versions.is_empty()): return false
	var term:int=_knowledge.rights(at).term
	var token:="%d/%s"%[term,request]
	if request!="" and _requests.has(token): return true
	var plan:Dictionary=_config.get("plan",{})
	var version:int=versions.size()+1
	var pre:int=plan.version if plan.get("lane")==lane and version==1 else 0
	var text:String="撤销增援" if lane<0 else ("启动预案 · " if pre else "增援")+Field.NAME[lane]
	var targets:Array=_config.reserve.filter(func(w):return w not in _knowledge.rights(at).get("hidden",[]))
	if targets.is_empty(): return false
	var order:={"at":at,"version":version,"lane":lane,"plan":pre,"limit":limit,
		"text":text+(" · "+limit if limit!="" else ""),"term":term,"targets":targets,
		"previous":version-1,"original":original if original!="" else text+(" · "+limit if limit!="" else "")}
	versions.append(order)
	if request!="": _requests[token]=version
	_knowledge.accept(at,{"kind":"order","order":order})
	for target in targets: _net.transmit(order,target,at,"issue/%d/%s"%[version,target])
	return true

func contact(at:int,action:String,who:String,version:int,request:String="",via:String="") -> bool:
	if version<1 or version>versions.size(): return false
	var order:Dictionary=versions[version-1]
	var rights:Dictionary=_knowledge.rights(at)
	if who not in order.targets or who in rights.get("hidden",[]): return false
	var key:="follow/%d/%s"%[rights.term,request] if request!="" else "follow/%d"%_requests.size()
	if _requests.has(key): return true
	match action:
		"repeat":
			_net.transmit(order,who,at,key)
		"ask":
			_net.enquire(who,version,at,key)
		"via":
			if via=="":
				for candidate in order.targets:
					if candidate!=who: via=candidate
			if via not in order.targets or via==who or via in rights.get("hidden",[]) or not rights.get("relay",true): return false
			_net.delegate(order,via,who,at,key)
		_: return false
	_requests[key]=version
	return true

func apply(who:String,order:Dictionary) -> bool:
	var v:int=order.version
	if v<=_current.get(who,0) or v>versions.size() or versions[v-1]!=order or who not in order.targets: return false
	_current[who]=v
	return true

func save() -> Dictionary:
	return {"requests":_requests.duplicate(),"current":_current.duplicate()}

func restore(data:Dictionary,orders:Array,at:int) -> bool:
	if not data.has_all(["requests","current"]): return false
	for o in orders:
		if not o.has_all(["version","at","term","targets","lane","limit","plan","text"]): return false
		if o.version!=versions.size()+1 or o.at>at or _knowledge.rights(o.at).term!=o.term: return false
		versions.append(o.duplicate(true))
	for w in data.current:
		var v:int=data.current[w]
		if v<1 or v>versions.size() or w not in versions[v-1].targets: return false
	_requests=data.requests.duplicate()
	_current=data.current.duplicate()
	return true
