extends SceneTree
## Paired station runs. Exercise observation sources, delivery and authorized views together.
const Battle = preload("res://station/battle.gd")
const Parts = preload("res://assembly.gd")
const D = Battle.Deployment
const S = D.S
const Slot = preload("res://core/slot.gd")

func _initialize():
	perspective()
	attention()
	access()
	late_report()
	print("PASS observation, attention, isolation and position cases")
	quit()

func play(screen: bool, priority: String, fine := false, hidden := false):
	var plan := D.options()
	plan.screen = screen
	plan.priority = priority
	var data := D.initial(plan)
	if hidden:
		data.erase("manual")
		data.supply["fault"] = "unseen"
	var game = Battle.new(Parts.new(),data,"",plan)
	game.start(0)
	if fine:
		for t in range(0,20*S,16667):
			game.pump(game.session.run,t)
			game.pump(game.session.run,t)
	game.pump(game.session.run,20*S)
	return game

func perspective() -> void:
	var blocked = play(true,"list")
	var open = play(false,"list")
	var peek: Dictionary = open.review(3*S).audit.people
	var hidden: Dictionary = blocked.review(3*S).audit.people
	assert(peek.west.recalls.back().value=="目击主门落下")
	assert(peek.room.recalls.back().kind=="听觉")
	assert(peek.platform.observations.filter(func(o): return o.field=="door").is_empty())
	assert(hidden.west.recalls.back().kind=="听觉" and hidden.room==peek.room and hidden.platform==peek.platform)
	assert(blocked.watch.memory.latest("platform","door",7*S).value=="主门关着")
	assert(blocked.watch.memory.latest("platform","door",3*S).is_empty())
	var watch = play(true,"watch")
	var all := {}
	for row in watch.review(20*S).audit.people.values():
		for fragment in row.observations:
			all[fragment.kind] = true
	assert(all.has_all(["视觉","听觉","行动反馈","空间","身体","社会","时间"]))
	var small = play(true,"watch",true)
	assert(small.watch.save()==watch.watch.save() and small.commander()==watch.commander())
	var after = watch.review(5*S)
	watch.watch.roster.room.post = "替任观察"
	assert(watch.watch.memory.latest("room","door",5*S).is_empty())
	assert(after.audit.people.platform.observations==watch.review(5*S).audit.people.platform.observations)
	var world = watch.session.world
	var sense = watch.watch.perception
	var query = func(at): return D.scene(world,at)
	assert(sense.align(world.run,3*S,D.scene(world,2*S),query).open==false)
	assert(sense.align(world.run,21*S,{},query).is_empty() and sense.diagnostics.size()==1)
	assert(sense.align("departed",3*S,{},query).is_empty() and sense.diagnostics.size()==1)
	print("观一 / 观三 3s clear=",peek.west.recalls.back().value," screened=",hidden.west.recalls.back().value," channels=",all.keys()," fine=coarse")

func attention() -> void:
	for params in [[1.0,0.85,1.0],[1.25,0.85,1.0],[1.0,0.4,1.0],[1.0,0.4,0.5],[2.0,0.4,1.0]]:
		var game = Battle.observation(Parts.new(),D.options())
		var w = game.session.world
		var observer = game.watch.perception
		var frame := D.scene(w,0)
		var task := {"look":false,"focus":params[1],"condition":params[2]}
		var cue := {"kind":"听觉","point":D.GATE,"field":"sound","strength":params[0],"value":"响声"}
		observer.observe("platform",frame,task,[cue,cue])
		observer.observe("platform",frame,task,[cue])
		observer.handover("platform",func(_who,_item): return false)
		var state: Dictionary = observer.save().platform
		assert(state.pending.size()==state.observations.size() and state.pending.size()<=1)
		observer.handover("platform",game.watch.memory.receive)
		assert(observer.save().platform.pending.is_empty())
		print("观二 strength,focus,condition=",params," heard=",state.observations.size()," interrupted=",state.interrupts.size())
	var config := D.options()
	config.priority = "list"
	config.interrupt = true
	var game = Battle.observation(Parts.new(),config)
	game.start(0)
	game.pump(game.session.run,4*S)
	assert(game.order("close"))
	game.pump(game.session.run,20*S)
	assert(game.watch.work.state.finished==6750000)
	assert(game.review(20*S).audit.people.platform.interrupts.size()==1)

func access() -> void:
	var direct = play(true,"list")
	var altered = play(true,"list",false,true)
	assert(direct.watch.save()==altered.watch.save())
	assert(direct.commander()==altered.commander() and direct.reports.route()==altered.reports.route())
	assert(not str(direct.commander()).contains("侧门"))
	print("记一 hidden door, supply cause: same briefs, delivery, map and estimate input")

func late_report() -> void:
	var old = Slot.new(ProjectSettings.globalize_path("res://checks/fixtures/station-v1.save"))
	var loaded = Battle.load_game(Parts.new(),old.load_data(),250000)
	assert(loaded!=null and loaded.watch==null)
	loaded.pump(loaded.session.run,20*S)
	assert(loaded.commander(5*S).known.team==D.Site.START)
	assert(loaded.commander(8*S).known.team.x==375 and loaded.commander(8*S).reports.back().seen==250000)
	assert(not loaded.review(8*S).has("audit"))
	print("记三 format 1 x at 6s / 8s=",loaded.commander(6*S).known.team.x," / ",loaded.commander(8*S).known.team.x," old seen=",loaded.commander(8*S).reports.back().seen)
