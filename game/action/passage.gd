extends RefCounted
## No world handle here. Planning receives a personal observation. Execution
## alone supplies a measured span for the segment being entered.
func fits(span:float, load_width:float) -> bool:
	return span >= load_width

func estimate(here:Vector2, path:Array, evidence:Dictionary, width:float) -> Dictionary:
	var length:=0.0
	for point in path:
		length+=here.distance_to(point)
		here=point
	var state:="unknown"
	if evidence.has("width"):
		state="passable" if fits(evidence.width,width) else "blocked"
	return {"distance":roundi(length),"state":state}

func entering(start:Vector2,finish:Vector2,boundary:float) -> bool:
	return start.x<boundary and finish.x>=boundary
