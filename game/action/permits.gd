extends RefCounted
## Exclusive use for the duration of a crossing, not its physical position.
var active:={}
var _number:=0

func claim(place:String, actor:String, attempt:int) -> int:
	if active.has(place): return 0
	_number+=1
	active[place]={"who":actor,"attempt":attempt,"token":_number}
	return _number

func valid(place:String, who:String, attempt:int, token:int) -> bool:
	return active.get(place)=={"who":who,"attempt":attempt,"token":token}

func release(place:String,who:String,attempt:int,token:int) -> bool:
	return valid(place,who,attempt,token) and active.erase(place)

func save() -> Dictionary:
	return {"active":active.duplicate(true),"serial":_number}

func restore(data:Dictionary) -> void:
	active=data.active.duplicate(true)
	_number=data.serial
