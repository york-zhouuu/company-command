extends RefCounted
## Replaceable exercise policy. Input is the same document an Agent receives.
## No session, physical object lookup or access to another actor's records.
var settings: Dictionary
func _init(options: Dictionary = {}) -> void:
	settings=options.duplicate(true)

func choose(input: Dictionary) -> Dictionary:
	var rule: Dictionary = settings
	var choice := "wait"
	var delay: int = rule.get(input.kind+"_delay",0)
	match input.kind:
		"command":
			choice="request"
			for option in input.options:
				if option.has("member"):
					choice=option.id
					break
			choice=rule.get("command",choice)
		"route":
			var methods:Array=input.options.map(func(item):return item.id)
			choice=rule.get("route","detour" if "detour" in methods else ("search" if "search" in methods else "report"))
		"notice": choice=rule.get("notice","read")
		"forward": choice=rule.get("forward","forward")
		"confirmed": choice=rule.get("confirmed","forward")
		"verify": choice=rule.get("verify","confirm")
		"delegate": choice=rule.get("delegate","relay")
		"reply": choice=rule.get("reply","reply")
		"shared": choice=rule.get("shared","check")
		"aim":
			if not input.moving:
				var best := INF
				for item in input.options:
					# Keep tracking when the change is within one observed grid cell.
					var cost: float = item.get("distance",INF)
					if item.id==input.previous: cost-=4.0
					if cost<best:
						best=cost
						choice=item.id
			choice=rule.get("aim",choice)
		"report":
			choice=rule.get("report","send")
			if rule.get("corrections",false) and input.options.any(func(o):return o.id=="correct"):
				choice="correct"
		"plan":
			choice=rule.get("plan","prepare")
		"order":
			if input.order.limit.is_empty():
				choice=rule.get("order","go")
	return {"choice":choice,"delay":delay}
