extends SceneTree
## Repeat actual inputs, not final states. The only external answer arrives
## while paused. All stores receive the same initial content and accepted inputs.
const Parts = preload("res://assembly.gd")
const Battle = preload("res://station/battle.gd")
const Site = preload("res://station/site.gd")
const S = 1000000

func observe(game) -> Dictionary:
	var w = game.session.world
	return {"clock":game.session.clock.save(), "team":w.read("team",["x","blocked"]),
		"seat":w.read("seat",["occupant","y"]), "rack":w.read("rack",["unit"]),
		"radio":w.read("radio",["mount","send"]),"door":w.read("door",["open","jam"]),
		"projectile":w.read("round",["x","state"]), "orders":game.commander(),
		"route":game.reports.route(),"mail":game.reports.save()}

func exercise(first,second,order_code:String,fine:bool,restore:bool) -> Dictionary:
	var game = Battle.new(first)
	var samples := []
	var wall := 200000
	game.start(wall)
	var instance = game.session.run
	for target in [S,3*S,4*S,4750000,5*S,6*S,9*S,11*S,20*S]:
		while game.session.clock.now < target:
			var diff: int = target-game.session.clock.now
			wall += mini(16667,diff) if fine else diff
			game.pump(instance,wall)
			if fine:
				game.pump(instance,wall)
		if target==S:
			game.session.pause(instance)
			wall += 30*S
			game.pump(instance,wall)
			assert(game.cache_estimate(instance,4*S))
			var paused = game.save()
			samples.append(paused.external)
			if restore:
				wall = 17
				game = Battle.load_game(second,paused,wall)
				assert(game != null)
				game.pump(instance,100*S)
				instance = game.session.run
			assert(game.session.resume(instance,wall))
		if target==4750000 and not order_code.is_empty():
			assert(game.order(order_code))
		if target==4750000 and restore:
			# Pending command, projectile in flight, report not yet delivered.
			var saved = game.save()
			wall = 800
			game = Battle.load_game(first,saved,wall)
			assert(game != null and game.session.run != instance)
			assert(game.session.world.commit(instance,target,"late","door",{"door":{"open":false}})=="old_run")
			instance = game.session.run
		samples.append(observe(game))
	var original = game.session.world.history()
	for at in [0,3*S,6*S,9*S,20*S]:
		samples.append(game.review(at))
	assert(game.session.world.history()==original)
	return {"samples":samples, "history":original}

func check(name:String, alt) -> void:
	var primary = Parts.new()
	for code in ["","close","move"]:
		var base = exercise(primary,primary,code,false,false)
		assert(base == exercise(alt,alt,code,true,false))
		assert(base == exercise(primary,alt,code,true,true))
		assert(base == exercise(alt,primary,code,false,true))
		var final = base.samples.back().facts
		print(name, " order=",code," contact=",final.round.x,
			" send=",final.radio.send," checkpoints=",base.samples.size()," effects=",base.history.size())
	print("PASS ",name," replacement, coarse vs fine refresh, both save directions")

func _initialize() -> void:
	var intervals = Parts.new()
	intervals.time_source = Parts.Intervals
	check("X1",intervals)
	var streams = Parts.new()
	streams.storage = Parts.Streams
	check("E2",streams)
	quit()
