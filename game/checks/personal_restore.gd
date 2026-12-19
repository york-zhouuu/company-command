extends SceneTree
const Battle = preload("res://station/battle.gd")
const Parts = preload("res://assembly.gd")
const D = Battle.Deployment
const S = D.S

func _initialize() -> void:
	var primary = Parts.new()
	var baseline := during_read(primary,primary,false)
	for alt in ["sight","memory"]:
		var other = Parts.new()
		other.local_sight = alt!="sight"
		other.indexed_memory = alt!="memory"
		assert(during_read(primary,other,true)==baseline)
		assert(during_read(other,primary,true)==baseline)
		print("联一 ",alt," swapped both ways: paused read, pending radio, reports, personal timeline and review identical")
	lamps()
	for load_case in ["idle","moving","far"]:
		for strategy in ["default","full","scan"]:
			measure(load_case,strategy)
	print("PASS independent observation/retrieval, save compatibility, local lamp and workload probes")
	quit()

func during_read(first, second, reload: bool) -> Array:
	var options := D.options()
	options.priority = "list"
	var game = Battle.observation(first,options)
	game.start(0)
	game.pump(game.session.run,2500000)
	game.order("ask")
	game.pump(game.session.run,4150000)
	var old: String = game.session.run
	game.session.pause(old)
	var snapshot: Dictionary = game.save()
	assert(snapshot.watch.work.reading==650000 and snapshot.watch.work.active.remaining==850000)
	assert(not snapshot.reports.mail.is_empty())
	assert(not game.commander().has("audit") and game.review(3*S).is_empty())
	game.pump(old,60*S)
	assert(game.save()==snapshot)
	if reload:
		for key in ["senses","knowledge","work"]:
			var broken: Dictionary = snapshot.duplicate(true)
			broken.watch[key].erase("active" if key=="work" else "room")
			assert(Battle.load_game(second,broken,13)==null)
		game = Battle.load_game(second,bytes_to_var(var_to_bytes(snapshot)),13)
		assert(game!=null and game.session.run!=old and game.session.phase=="paused")
		assert(not game.cache_estimate(old,1))
		assert(game.watch.save()==snapshot.watch)
	assert(game.session.resume(game.session.run,61*S))
	game.resume_work()
	var output := []
	for t in [4950000,5000000,6000000,7500000,20*S]:
		if reload:
			game.pump(old,100*S)
		game.pump(game.session.run,61*S+t-4150000)
		assert(game.session.clock.now==t)
		assert(game.watch.memory.latest("platform","notice",t).is_empty()==(t<5*S))
		output.append(game.commander())
		output.append(game.watch.save())
		output.append(game.reports.save())
	var before: Dictionary = game.watch.save()
	var inbox: Dictionary = game.reports.save()
	for t in [0,3*S,4150000,5*S,20*S]:
		output.append(game.review(t))
	assert(before==game.watch.save() and inbox==game.reports.save())
	return output

func lamps() -> void:
	for swap in [false,true]:
		var plan := D.options()
		plan.lamp = true
		plan.swap = swap
		var g = Battle.observation(Parts.new(),plan)
		g.start(0)
		g.pump(g.session.run,20*S)
		var messages: Array = g.commander().reports.filter(func(msg): return msg.get("field")=="lamp")
		assert(messages.size()==1)
		var viewer := "room" if swap else "platform"
		for id in D.PEOPLE:
			var personal: Dictionary = g.watch.memory.latest(id,"lamp",2*S)
			assert(personal.is_empty()==(viewer!=id))
		assert(messages.front().from.begins_with(D.NAMES[viewer]))
		print("联一 light 1.00–1.50s swapped=",swap," one witness=",messages.front().from," received=",messages.front().at)

func measure(load_case: String, strategy: String) -> void:
	var parts = Parts.new()
	parts.local_sight = strategy!="full"
	parts.indexed_memory = strategy!="scan"
	var options := D.options()
	options.outage = false
	var setup := D.initial(options)
	setup.remote = {"tick":0}
	var world = parts.world("load",setup)
	var g = Battle.new(parts,setup,"",options)
	g.start(0)
	world = g.session.world
	var started := Time.get_ticks_usec()
	for i in range(1,401):
		world.advance(world.run,i*D.Site.STEP)
		if load_case=="moving":
			var offset := Vector2(i%30,0)
			world.commit(world.run,world.now,"probe",str(i),{"team":{"x":120+i%30},
				"room":{"position":setup.room.position+offset},"platform":{"position":D.DESK+offset}})
		elif load_case=="far":
			world.commit(world.run,world.now,"probe",str(i),{"remote":{"tick":i}})
		g.watch.step(world,g.reports,true)
		g.watch.accept(g.reports.deliver(world))
	var cost := Time.get_ticks_usec()-started
	var b2 = g.watch.perception
	var b3 = g.watch.memory
	var snapshot := {"time":world.now,"world":world.save(),"watch":g.watch.save(),"mail":g.reports.save()}
	print(load_case," ",strategy," candidates=",b2.candidates," rays=",b2.sight.queries,
		" lookups=",b3.reads," visits=",b3.visits," chars=",b3.letters," us=",cost,
		" personal_bytes=",var_to_bytes(snapshot.watch).size()," with_world_bytes=",var_to_bytes(snapshot).size())
