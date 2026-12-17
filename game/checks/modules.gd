extends SceneTree
const Assembly = preload("res://assembly.gd")

func _initialize() -> void:
	var parts = Assembly.new()
	var x = parts.clock("clock_only")
	assert(x.resume("clock_only", 15))
	assert(x.sample("clock_only", 20) == {"start": 0, "end": 5})
	var w = parts.world("world_only", {"door": {"width": 1}})
	assert(w.read("door", ["width"]).width == 1)
	assert(w.commit("world_only", 0, "damage", "door", {"door":{"width":0}}) == "applied")
	assert(w.read("door", ["width"]).width == 0)
	print("PASS isolated clock / world")
	quit()
