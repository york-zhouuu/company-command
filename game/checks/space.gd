extends SceneTree
const Assembly = preload("res://assembly.gd")
const Site = preload("res://station/site.gd")
const Motion = preload("res://station/motion.gd")

func _initialize() -> void:
	var parts = Assembly.new()
	for x in [345,360,375]:
		var previous: Array = []
		for pair in [["walk","collapse"],["collapse","walk"]]:
			var initial := Site.initial()
			initial.team.x = x
			var w = parts.world("r",initial)
			w.advance("r", Site.STEP)
			Motion.passage(w,pair)
			assert(w.read("door",["open"],0).open)
			assert(not w.read("door",["open"],Site.STEP).open)
			var team = w.read("team",["x","blocked","limits"])
			assert(team.x == (x if x <= Site.DOOR_RIGHT else x+3))
			assert(team.limits.has("impact") == (x==360))
			assert(team.blocked == (x <= Site.DOOR_RIGHT))
			assert(previous.is_empty() or previous == w.history())
			previous = w.history()
	for option in ["open","closed","moving"]:
		var w = parts.world("r", Site.initial())
		for tick in range(1,241):
			w.advance("r",tick*Site.STEP)
			if tick == 110 and option == "closed":
				w.commit("r",w.now,"switch","door",{"door":{"open":false}})
			if tick >= 120 and option == "moving":
				Motion.move_truck(w)
			Motion.flight(w)
		var result = w.read("round",["x","state"])
		assert(result.x == {"open":600,"closed":360,"moving":744}[option])
		assert(w.read("radio",["send"]).send == (option != "open"))
		assert(w.read("round",["x"],4*Site.SECOND).x == 200)
		print("flight ", option, " ", result)
	var world = parts.world("r", Site.initial())
	for impact in [["door","jam",true],["radio","send",false],["driver","limits",{"hand":"operate"}]]:
		assert(world.commit("r",0,"event",impact[0],{impact[0]:{impact[1]:impact[2]}}) == "applied")
	world.advance("r",1)
	assert(world.commit("r",1,"event","radio/secondary",{"radio":{"receive":false}}) == "applied")
	assert(world.commit("r",1,"event","radio",{"radio":{"send":true}}) == "duplicate")
	assert(not world.read("radio",["send"]).send)
	for outcome in ["blocked","touch_only","miss"]:
		assert(world.commit("r",1,outcome,"observation",{},{},{"result":outcome}) == "applied")
	assert(world.history().size()==7 and world.read("truck",["power"]).power)
	print("PASS causal outcomes, historical reads and passage in both callback orders")
	quit()
