extends SceneTree
# Copies the unmodified game rule into an isolated headless project.
const Engagement = preload("res://bridges/engagement.gd")

func _initialize():
	while true:
		var line = OS.read_string_from_stdin(65536)
		if line.strip_edges().is_empty() or line.begins_with("END"):
			break
		var req: Dictionary = JSON.parse_string(line)
		var units: Dictionary = req.units
		for id in units:
			var unit: Dictionary = units[id]
			unit.hp = int(unit.hp)
			unit.ready = int(unit.ready)
			unit.lane = int(unit.lane)
			unit.p = Vector2(unit.x,unit.lane)
		var history := []
		for frame in range(int(req.start),int(req.end)):
			var contacts := {}
			for id in req.targets:
				if units[id].hp==0:
					continue
				for other in req.targets[id]:
					if units[other].hp>0:
						contacts[id] = other
						break
			var changes := Engagement.exchange(units,contacts,frame*100000)
			for id in changes.write:
				units[id].merge(changes.write[id],true)
			if not changes.shots.is_empty():
				history.append({"tick":frame,"shots":changes.shots,"losses":changes.losses})
		for unit in units.values():
			unit.erase("p")
		print("BATTLE ",JSON.stringify({"units":units,"events":history}))
	quit()
