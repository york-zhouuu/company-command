extends RefCounted
## Independent B1 reference implementation. Reconstruct the due set directly
## from outstanding legs, without an in-memory schedule or dedup index.
var legs:=[]
var peak:=0
var _events:=[]
var _pending:=0

func send(key:String,source:String,target:String,message:Dictionary,at:int,delay:int,ttl:int=-1) -> int:
	for row in legs:
		if row.key==key: return row.id
	var expires:=at+ttl if ttl>=0 else -1
	var id:=legs.size()
	legs.append({"id":id,"key":key,"source":source,"target":target,"body":message.duplicate(true),
		"sent":at,"due":at+maxi(0,delay if ttl<0 else mini(delay,ttl)),"expires":expires,"state":"flight"})
	_pending+=1
	peak=maxi(peak,_pending)
	return id

func next_due(end:int) -> int:
	for row in legs:
		if not row.has("at"): end=mini(end,row.due)
	return end

func receive(at:int,qualify:Callable) -> Array:
	var result:=[]
	for row in legs:
		if row.has("at") or row.due>at: continue
		var decision:Dictionary=qualify.call(row.target,row.source,row.body,at)
		var end:int=row.expires
		var wake:int=decision.get("retry",-1)
		if end>=0 and at>=end: row.state="expired"
		elif decision.get("recipient","")!="":
			row.state="arrived"
			row.recipient=decision.recipient
			result.append(row.duplicate(true))
		elif wake>at:
			row.state="held"
			row.due=mini(wake,end) if end>=0 else wake
		else: row.state="failed"
		_events.append({"id":row.id,"at":at,"state":row.state})
		if row.state!="held":
			row.at=at
			_pending-=1
	return result

func trace(at:int) -> Array:
	return _events.filter(func(e):return e.at<=at).duplicate(true)

func save() -> Dictionary:
	var active:=legs.filter(func(l):return not l.has("at"))
	return {"size":legs.size(),"legs":legs.duplicate(true),"events":_events.duplicate(true),"peak":peak,"mail":active.map(func(l):return l.id)}

func restore(data:Dictionary,at:int) -> bool:
	if not data.has_all(["legs","events","peak","mail"]): return false
	if data.legs.size()!=data.get("size"): return false
	legs=data.legs.duplicate(true)
	_events=data.events.duplicate(true)
	peak=data.peak
	_pending=data.mail.size()
	for i in legs.size():
		var row:Dictionary=legs[i]
		if row.id!=i or row.sent>at or row.body.get("kind","")=="" or row.get("at",0)>at: return false
		if row.has("at")==data.mail.has(i): return false
	return trace(at)==_events
