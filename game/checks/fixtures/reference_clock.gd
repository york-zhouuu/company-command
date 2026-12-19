extends RefCounted
## An independent X1 for battle comparisons. Project wall stamps onto
## the active interval without importing the production clock or its drivers.
var run:String
var paused:=true
var now:=0
var _anchor_device:=-1
var _anchor_sim:=0

func _init(instance:String):
	run=instance

func resume(instance:String,device:int) -> bool:
	if run!=instance or not paused or device<_anchor_device+(now-_anchor_sim): return false
	_anchor_device=device
	_anchor_sim=now
	paused=false
	return true

func sample(instance:String,device:int,stop_at:=-1) -> Dictionary:
	if instance!=run or paused: return {}
	var end:=_anchor_sim+(device-_anchor_device)
	if end<=now: return {}
	var start:=now
	if stop_at>=now and end>=stop_at:
		end=stop_at
		paused=true
	now=end
	return {"start":start,"end":now}

func freeze() -> void:
	paused=true

func save() -> Dictionary:
	return {"now":now,"paused":paused}

func restore(state:Dictionary,device:int) -> bool:
	if not state.get("now") is int or state.now<0 or not state.get("paused") is bool: return false
	_anchor_sim=state.now
	_anchor_device=device
	now=_anchor_sim
	paused=state.paused
	return true
