extends RefCounted
## Own the choices, never the consequences. A job key belongs to one
## person and purpose. An answer must return the matching attempt number.
const Progress = preload("res://core/progress.gd")
var _strategies := {}
var _observer: Callable
var _jobs
var _run: String
var _serial := {}
var _resume := {}
var log := []

func _init(parts, run: String, settings: Dictionary, ids: Array) -> void:
	_run=run
	_jobs=Progress.new(run)
	for id in ids:
		_strategies[id]=parts.strategy.new(settings.get(id,{}).duplicate(true))
	_observer=parts.on_choice

func pending(key: String) -> bool:
	return _jobs.pending(key)

func next_due(end: int) -> int:
	return _jobs.next_due(end)

func resume_work(at: int) -> void:
	for key in _resume:
		_start(key,_resume[key],at)
	_resume.clear()

func ask(input: Dictionary, key: String) -> void:
	_serial[input.who]=_serial.get(input.who,0)+1
	input=input.duplicate(true)
	input.key=key
	input.attempt=_serial[input.who]
	input.format="bridge-choice/2"
	_jobs.request(key,input.at,input,input.attempt)
	_start(key,input,input.at)

func _start(key: String, input: Dictionary, at: int) -> void:
	_jobs.start_work(key,at,input.attempt)
	if _observer.is_valid():
		_observer.call(input.duplicate(true))
	var selection: Dictionary = _strategies[input.who].choose(input.duplicate(true))
	if selection.has("choice"):
		answer(_run,key,input.attempt,at,selection.get("delay",0),selection.choice,selection.get("also",[]))

# No immediate choice means a pending reply. The sender must echo its own
# run, logical job and attempt. A paused reply can only be cached here.
func answer(instance: String, key: String, attempt: int, at: int, elapsed: int, choice: String, also: Array=[]) -> bool:
	return _jobs.returned(instance,key,at,elapsed,{"choice":choice,"also":also},attempt)

func ready(at: int) -> Array:
	var answers: Array=[]
	for result in _jobs.take_through(at):
		var input: Dictionary=result.data
		var valid: bool=input.options.any(func(x):return x.id==result.answer.choice)
		var choice: String=result.answer.choice if valid else "wait"
		var entry := {"who":input.who,"kind":input.kind,"at":result.due,
			"requested":input.at,"attempt":result.attempt,"choice":choice,
			"basis":input.material.fields,"status":"selected" if valid else "invalid"}
		log.append(entry)
		answers.append({"input":input,"decision":entry,"also":result.answer.also if valid else []})
	return answers

func save() -> Dictionary:
	return {"serial":_serial.duplicate(),"log":log.duplicate(true),"jobs":_jobs.save()}

func restore(data: Dictionary, at: int) -> bool:
	if not data.has_all(["serial","log","jobs"]):
		return false
	_serial=data.serial.duplicate()
	log=data.log.duplicate(true)
	for entry in log:
		if entry.at>at:
			return false
	_jobs.restore(data.jobs,at)
	for key in data.jobs.get("pending",{}):
		var job: Dictionary=data.jobs.pending[key]
		if job.data.attempt!=job.attempt or job.queued>at:
			return false
		if not job.has("due"):
			_resume[key]=job.data.duplicate(true)
		elif job.due<at:
			return false
	return true
