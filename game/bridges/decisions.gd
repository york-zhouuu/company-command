extends RefCounted
const Scheduler=preload("res://decision/scheduler.gd")
const Member=preload("res://decision/member.gd")
var _strategies:={}
var _observer:Callable
var _ports:Dictionary
var _jobs
var _serial:={}
var log:=[]

func _init(parts,run:String,settings:Dictionary,ids:Array,pools:Dictionary={}):
	# Do not retain the whole game or the assembly inside a decision backend.
	for id in ids:
		_strategies[id]=parts.strategy.new(settings.get(id,{}).duplicate(true))
	_observer=parts.on_choice
	_ports=parts.decision_ports.duplicate()
	_jobs=Scheduler.new(run,pools,_launch)

func pending(key:String) -> bool:
	return _jobs.pending(key)

func next_due(end:int) -> int:
	return _jobs.next_due(end)

func ask(input:Dictionary,key:String) -> void:
	_serial[input.who]=_serial.get(input.who,0)+1
	input=input.duplicate(true)
	input.key=key
	input.attempt=_serial[input.who]
	input.format="bridge-choice/2"
	_jobs.submit(input)

func _launch(envelope:Dictionary) -> Dictionary:
	var input:Dictionary=envelope.request
	if _observer.is_valid(): _observer.call(input.duplicate(true))
	if _ports.has(input.kind):
		var port:Callable=_ports[input.kind]
		if not port.is_valid(): return {"error":"unavailable"}
		return port.call(envelope)
	return _strategies[input.who].choose(input)

func answer(run:String,key:String,attempt:int,at:int,elapsed:int,choice:String,also:Array=[],review_after:int=-1) -> bool:
	var result:={"choice":choice,"also":also}
	if review_after>=0: result.review_after=review_after
	return _jobs.returned(run,key,attempt,at,elapsed,result)

func fail(run:String,key:String,attempt:int,at:int) -> bool:
	return _jobs.returned(run,key,attempt,at,0,{"error":"unavailable"})

func ready(at:int) -> Array:
	var out:=[]
	for w in _jobs.drain(at):
		w.source="adapter" if _ports.has(w.data.kind) else "local"
		var proposal:=Member.interpret(w)
		log.append(proposal.decision)
		out.append(proposal)
	return out

func trace(at:int) -> Array:
	return _jobs.trace.filter(func(e):return e.at<=at).duplicate(true)

func save() -> Dictionary:
	return {"serial":_serial.duplicate(),"log":log.duplicate(true),"jobs":_jobs.save()}

func restore(data:Dictionary,at:int) -> bool:
	if not data.has_all(["serial","log","jobs"]): return false
	_serial=data.serial.duplicate()
	log=data.log.duplicate(true)
	if log.any(func(e):return e.at>at): return false
	return _jobs.restore(data.jobs,at,_serial)
