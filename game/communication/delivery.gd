extends RefCounted
## B1. One immutable payload per transmission. A route carries references,
## never a character, a UI snapshot or a world object.
var legs: Array=[]
var _requests: Dictionary={}
var _queue: Array=[]
var _events: Array=[]
var peak:=0

func send(key:String, source:String, target:String, message:Dictionary, at:int, delay:int, ttl:int=-1) -> int:
	if _requests.has(key): return _requests[key]
	var id:=legs.size()
	var expires:=at+ttl if ttl>=0 else -1
	var due:=at+maxi(delay,0)
	var row:={"id":id,"key":key,"source":source,"target":target,"body":message.duplicate(true),
		"sent":at,"due":mini(due,expires) if expires>=0 else due,"expires":expires,"state":"flight"}
	legs.append(row)
	_requests[key]=id
	_schedule(id)
	peak=maxi(peak,_queue.size())
	return id

func _before(i:int,j:int) -> bool:
	return legs[i].due<legs[j].due or (legs[i].due==legs[j].due and i<j)

func _schedule(id:int) -> void:
	_queue.insert(_queue.bsearch_custom(id,_before),id)

func next_due(end:int) -> int:
	return end if _queue.is_empty() else mini(end,legs[_queue.front()].due)

func _take(at:int) -> Array:
	var ready:=[]
	while not _queue.is_empty() and legs[_queue.front()].due<=at:
		ready.append(_queue.pop_front())
	return ready

# qualify returns the current recipient or the next permitted pickup time.
func receive(at:int,qualify:Callable) -> Array:
	var out:=[]
	for id in _take(at):
		var leg:Dictionary=legs[id]
		var decision:Dictionary=qualify.call(leg.target,leg.source,leg.body,at)
		if leg.expires>=0 and at>=leg.expires:
			leg.state="expired"
		elif decision.get("recipient","")!="":
			leg.state="arrived"
			leg.recipient=decision.recipient
			out.append(leg.duplicate(true))
		elif decision.get("retry",-1)>at:
			leg.state="held"
			leg.due=decision.retry if leg.expires<0 else mini(leg.expires,decision.retry)
			_schedule(id)
		else:
			leg.state="failed"
		_events.append({"id":id,"at":at,"state":leg.state})
		if leg.state!="held": leg.at=at
	return out

func trace(at:int) -> Array:
	var results:=[]
	for e in _events:
		if e.at<=at: results.append(e.duplicate())
	return results

func save() -> Dictionary:
	var pending:=_queue.duplicate()
	pending.sort()
	return {"size":legs.size(),"legs":legs.duplicate(true),"mail":pending,"events":_events.duplicate(true),"peak":peak}

func restore(data:Dictionary,at:int) -> bool:
	if not data.has_all(["legs","mail","events","peak"]): return false
	if data.legs.size()!=data.get("size"): return false
	var last:={}
	for e in data.events:
		if e.at>at or e.id>=data.legs.size(): return false
		last[e.id]=e
	for row in data.legs:
		if not row.has_all(["id","key","sent","target","source","body","state","due","expires"]) or row.id!=legs.size() or row.sent>at or _requests.has(row.key): return false
		if row.body.get("kind","").is_empty(): return false
		legs.append(row.duplicate(true))
		_requests[row.key]=row.id
		if row.state in ["held","flight"]:
			if row.due<at: return false
			_schedule(row.id)
		elif not last.has(row.id) or last[row.id].state!=row.state or last[row.id].at!=row.get("at",-1): return false
	var actual:=_queue.duplicate()
	actual.sort()
	if actual!=data.mail: return false
	_events=data.events.duplicate(true)
	peak=data.peak
	return true
