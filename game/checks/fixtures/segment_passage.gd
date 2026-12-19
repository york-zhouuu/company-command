extends "res://action/passage.gd"
## Alternate intersection using Godot's segment query.
func entering(start:Vector2,finish:Vector2,boundary:float) -> bool:
	if start.x>=boundary or finish.x<start.x: return false
	var low:=minf(start.y,finish.y)-1
	var high:=maxf(start.y,finish.y)+1
	return Geometry2D.segment_intersects_segment(start,finish,Vector2(boundary,low),Vector2(boundary,high))!=null
