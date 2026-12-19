extends RefCounted
## C3. A proposal has no effect until the owner of the action checks it.
static func interpret(w:Dictionary) -> Dictionary:
	var input:Dictionary=w.data
	var raw:Dictionary=w.answer
	var valid:bool=not raw.has("error") and input.options.any(func(x):return x.id==raw.get("choice"))
	var entry:={"who":input.who,"kind":input.kind,"at":w.due,"attempt":input.attempt,
		"requested":input.at,"choice":raw.choice if valid else "wait","basis":input.material.fields,
		"status":"selected" if valid else raw.get("error","invalid"),"waited":w.get("waited",w.due-w.queued),
		"compute":w.get("compute",0),"prior":w.spent,"source":w.get("source","local")}
	if valid and input.kind=="command" and raw.get("review_after") is int:
		entry.review_after=raw.review_after
	var extra=raw.get("also",[])
	return {"input":input,"decision":entry,"valid":valid,"also":extra if valid and extra is Array else []}
