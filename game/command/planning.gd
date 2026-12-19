extends RefCounted
## C1. Responsibilities wake the officer. The decision backend chooses.
var reviews:={}
var history:=[]

func methods(actor:String,brief:Dictionary) -> Array:
	var choices:=[]
	for id in brief.mission.grant:
		if id!=actor and id not in brief.assigned:
			choices.append({"id":"assign/"+id,"member":id})
	choices.append({"id":"request"})
	return choices

func decided(actor:String,version:int,at:int,choice:String,delay:int) -> void:
	history.append({"who":actor,"version":version,"at":at,"phase":"request" if choice=="request" else "plan","choice":choice})
	if delay>0:
		reviews[actor]={"actor":actor,"version":version,"at":at+delay}

func due(at:int) -> Array:
	var ready:=[]
	for actor in reviews.keys():
		if at>=reviews[actor].at:
			ready.append(reviews[actor])
			reviews.erase(actor)
	return ready

func save() -> Dictionary:
	return {"reviews":reviews,"history":history}.duplicate(true)

func restore(state:Dictionary,at:int) -> bool:
	if not state.has_all(["reviews","history"]): return false
	for r in state.reviews.values():
		if r.at<=at: return false
	if state.history.any(func(h):return h.at>at): return false
	reviews=state.reviews.duplicate(true)
	history=state.history.duplicate(true)
	return true
