extends RefCounted
## A movement is still an attempt until the owner of position confirms it.
const Permits=preload("res://action/permits.gd")
var permits:=Permits.new()
var active:={}
var history:=[]
var geometry
var _site:Dictionary

func _init(provider,site:Dictionary):
	geometry=provider.new()
	_site=site

func _mark(a:Dictionary,phase:String,at:int) -> void:
	a.phase=phase
	history.append({"at":at,"who":a.who,"version":a.version,"phase":phase})

func _release(a:Dictionary) -> void:
	if a.token:
		permits.release(_site.id,a.who,a.version,a.token)
		a.token=0

func stop(who:String,at:int,reason:String) -> void:
	if not active.has(who): return
	var a:Dictionary=active[who]
	_release(a)
	_mark(a,reason,at)
	active.erase(who)

func start(who:String,order:Dictionary,goal:Vector2,width:float,at:int) -> void:
	stop(who,at,"replaced")
	var a:={"who":who,"version":order.version,"goal":goal,"lane":order.lane,"width":width,"token":0}
	active[who]=a
	_mark(a,"advance",at)

func choose(who:String,version:int,method:String,at:int) -> bool:
	var a:Dictionary=active.get(who,{})
	if a.get("version")!=version or a.phase not in ["blocked","surveyed"]: return false
	match method:
		"search":
			if a.phase!="blocked": return false
			a.until=at+_site.search
			_mark(a,"search",at)
		"detour":
			if a.phase!="surveyed": return false
			_mark(a,"queue",at)
		_: _mark(a,"hold",at)
	return true

func advance(who:String,u:Dictionary,step:float,at:int,world,notice:Callable) -> Dictionary:
	if not active.has(who):
		return {"moving":false} if u.moving else {}
	var a:Dictionary=active[who]
	var entering:bool=_site.get("lane")==a.lane
	var next:Vector2=u.p.move_toward(a.goal,step)
	match a.phase:
		"advance":
			if entering and geometry.entering(u.p,next,_site.edge) and not geometry.fits(world.read(_site.id,["width"]).width,a.width):
				_mark(a,"blocked",at)
				notice.call(who,at,{})
				return {"moving":false}
		"search":
			if at>=a.until:
				_mark(a,"surveyed",at)
				notice.call(who,at,{"width":world.read(_site.id,["side"]).side,"via":_site.via})
			return {}
		"queue","cross":
			if not geometry.fits(world.read(_site.id,["side"]).side,a.width):
				_release(a)
				_mark(a,"blocked",at)
				notice.call(who,at,{})
				return {"moving":false}
			if a.phase=="queue":
				a.token=permits.claim(_site.id,who,a.version)
				if not a.token: return {}
				_mark(a,"cross",at)
			next=u.p.move_toward(_site.via,step)
		"finish": pass
		_: return {}
	return {"p":next,"moving":next!=a.goal,"lane":a.lane}

func committed(rows:Dictionary,at:int) -> void:
	for who in active.keys():
		var a:Dictionary=active[who]
		if a.phase=="cross" and rows[who].p==_site.via:
			_release(a)
			_mark(a,"finish",at)
		if rows[who].p==a.goal and rows[who].lane==a.lane:
			stop(who,at,"arrived")

func save() -> Dictionary:
	return {"actions":active.duplicate(true),"permits":permits.save(),"history":history.duplicate(true)}

func restore(data:Dictionary,orders:Dictionary,at:int) -> bool:
	if not data.has_all(["actions","permits","history"]): return false
	permits.restore(data.permits)
	var held:=0
	for who in data.actions:
		var a:Dictionary=data.actions[who]
		if a.who!=who or orders.get(who,{}).get("version")!=a.version: return false
		if a.phase=="cross":
			if _site.is_empty() or not permits.valid(_site.id,who,a.version,a.token): return false
			held+=1
		elif a.token: return false
	if held!=permits.active.size(): return false
	if data.history.any(func(e): return e.at>at): return false
	active=data.actions.duplicate(true)
	history=data.history.duplicate(true)
	return true
