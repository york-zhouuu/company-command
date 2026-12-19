extends RefCounted
## X3. An adapter may return a result now or enqueue work externally and
## reply on the simulation thread. Only drain() can release a reply.
var _run:String
var _pools:Dictionary
var _work:={}
var _serial:=0
var _launch:Callable
var trace:=[]

func _init(run:String,pools:Dictionary,launch:Callable):
	_run=run
	_pools=pools.duplicate(true)
	_launch=launch

func pending(key:String) -> bool:
	return _work.has(key)

func _mark(job:Dictionary,state:String,at:int) -> void:
	trace.append({"who":job.data.who,"kind":job.data.kind,"at":at,"phase":state,"attempt":job.data.attempt})

func submit(input:Dictionary) -> void:
	var key:String=input.key
	if _work.has(key): _mark(_work[key],"superseded",input.at)
	var rule:Dictionary=_pools.get(input.kind,{})
	_serial+=1
	var work:={"data":input,"queued":input.at,"pool":rule.get("pool","instant"),
		"priority":rule.get("priority",0),"sequence":_serial,"spent":0}
	if rule.has("timeout"): work.deadline=input.at+rule.timeout
	_work[key]=work
	if _pools.has(input.kind): _mark(work,"requested",input.at)

func returned(run:String,key:String,attempt:int,now:int,elapsed:int,reply:Dictionary) -> bool:
	var w:Dictionary=_work.get(key,{})
	if run!=_run or not w.has("start") or w.has("due") or elapsed<0: return false
	if attempt!=w.data.attempt or now<w.start or now>=w.get("deadline",9223372036854775807): return false
	w.due=maxi(now,w.start+elapsed)
	w.compute=elapsed
	w.answer=reply.duplicate(true)
	return true

func next_due(end:int) -> int:
	for w in _work.values():
		end=mini(end,mini(w.get("due",end),w.get("deadline",end)))
	return end

func _ordered(a:Dictionary,b:Dictionary) -> bool:
	if a.priority!=b.priority: return a.priority>b.priority
	return a.sequence<b.sequence

func _admit(at:int) -> void:
	var busy:={}
	var waiting:=[]
	for w in _work.values():
		if w.has("start"): busy[w.pool]=busy.get(w.pool,0)+1
		else: waiting.append(w)
	waiting.sort_custom(_ordered)
	for w in waiting:
		var count:int=busy.get(w.pool,0)
		if count>=_pools.get("limits",{}).get(w.pool,2147483647): continue
		busy[w.pool]=count+1
		w.start=at
		w.waited=at-w.queued-w.spent
		if w.waited>0 or _pools.has(w.data.kind): _mark(w,"computing",at)
		var envelope:={"run":_run,"key":w.data.key,"attempt":w.data.attempt,"start":at,
			"deadline":w.get("deadline",-1),"request":w.data.duplicate(true)}
		var answer:Dictionary=_launch.call(envelope)
		if answer.has("choice") or answer.has("error"):
			returned(_run,w.data.key,w.data.attempt,at,answer.get("delay",0),answer)

func drain(at:int) -> Array:
	var ready:=[]
	while true:
		var freed:=false
		for key in _work.keys():
			var w:Dictionary=_work[key]
			if w.has("deadline") and w.deadline<=at and w.get("due",w.deadline)>=w.deadline:
				w.due=w.deadline
				w.answer={"error":"expired"}
			if not w.has("due") or w.due>at: continue
			_work.erase(key)
			freed=true
			if w.answer.has("error"): _mark(w,w.answer.error,w.due)
			elif w.due>w.queued: _mark(w,"answered",w.due)
			ready.append(w)
		if not freed:
			_admit(at)
			if not _work.values().any(func(w):return w.has("due") and w.due<=at): break
	ready.sort_custom(func(a,b):return a.due<b.due or (a.due==b.due and a.data.key<b.data.key))
	return ready

func save() -> Dictionary:
	return {"sequence":_serial,"pending":_work.duplicate(true),"trace":trace.duplicate(true)}

func restore(snapshot:Dictionary,at:int,versions:Dictionary) -> bool:
	if not snapshot.has_all(["sequence","pending","trace"]): return false
	_serial=snapshot.sequence
	trace=snapshot.trace.duplicate(true)
	_work=snapshot.pending.duplicate(true)
	for key in _work:
		var w:Dictionary=_work[key]
		if w.data.key!=key or w.queued>at or w.data.attempt>versions.get(w.data.who,0): return false
		if w.has("due"):
			if w.due<at or not w.has("answer"): return false
		elif w.has("start"):
			if w.start>at: return false
			w.spent+=at-w.start
			w.erase("start")
			_mark(w,"recompute",at)
	return true
