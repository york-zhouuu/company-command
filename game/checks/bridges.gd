extends SceneTree
## Run the same six player inputs as v1. Assert causality, never a kill quota.
const Battle = preload("res://bridges/battle.gd")
const F = Battle.Field
const Parts = preload("res://assembly.gd")

func _initialize() -> void:
	var games := []
	for params in [[0,0,-1,0],[0,0,0,5],[0,0,1,5],[0,0,0,11],[1,0,0,5],[1,1,1,5]]:
		var game = Battle.new(Parts.new(),params[0],params[1])
		game.session.begin(0)
		game.pump(game.session.run,params[3]*F.SECOND)
		if params[2]>=0:
			assert(game.dispatch(params[2]))
		assert(game.review(0).is_empty() and game.witnesses(0).is_empty())
		game.pump(game.session.run,F.END)
		var v: Dictionary=game.review(F.END)
		print(params," ",v.result," attempts ",game.roles.decisions.log.size())
		print(v.losses.map(func(l):return [l.at,l.id,l.hp,"+".join(l.by)]))
		print("orders ",game.witnesses(F.END)[5].orders)
		var path:=OS.get_environment("BRIDGE_EVIDENCE")
		if not path.is_empty():
			var file=FileAccess.open(path.path_join("six.jsonl"),FileAccess.WRITE if games.is_empty() else FileAccess.READ_WRITE)
			file.seek_end()
			file.store_line(JSON.stringify({"input":params,"result":v.result,"losses":v.losses,"people":game.witnesses(F.END),"inbox":v.reports}))
			file.close()
		check(game)
		games.append(game)
	var north=games[1]
	assert(north.situation(5000000).markers==games[2].situation(5000000).markers)
	assert(north.review(F.END).losses!=games[0].review(F.END).losses)
	assert(north.situation(1400000).reports!=games[4].situation(1400000).reports)
	print("PASS six playable engagements, personal sight, actual wounds, both sides killed, reinforcement and focus contrasts")
	quit()

func check(game) -> void:
	var view: Dictionary=game.review(F.END)
	assert(view.result.down.min()>0)
	var dead := {}
	var wounded := [false,false]
	for e in game.events:
		for shot in e.shots:
			assert(not dead.has(shot.by) and not dead.has(shot.to))
			assert((shot.by in F.BLUE)!=(shot.to in F.BLUE))
			var selected: Array=game.roles.decisions.log.filter(func(d):return d.kind=="aim" and d.who==shot.by and d.at==e.at)
			assert(not selected.is_empty())
			var fact: Dictionary=game.intel.memory.latest(shot.by,selected.back().choice,e.at)
			assert(fact.status=="active" and fact.position.distance_to(shot.end)<3 and not str(fact).contains(shot.to))
		for loss in e.losses:
			var incoming: Array = e.shots.filter(func(x): return x.to==loss.id)
			assert(incoming.size()>0 and incoming.map(func(x): return x.by)==loss.by)
			var before: int = game.session.world.read(loss.id,["hp"],e.at-1).hp
			assert(loss.hp==maxi(0,before-incoming.size()))
			assert(game.session.world.read(loss.id,["hp"],e.at).hp==loss.hp)
			if loss.hp==0:
				assert(not dead.has(loss.id))
				dead[loss.id] = e.at
			else:
				wounded[int(loss.id not in F.BLUE)] = true
				assert(game.intel.memory.latest(loss.id,"body",e.at).seen==e.at)
	assert(wounded==[true,true] and dead.size()==view.result.down[0]+view.result.down[1])
	for id in dead:
		var stopped: Dictionary = game.session.world.read(id,F.STATS,dead[id])
		assert(stopped==game.session.world.read(id,F.STATS))
		assert(game.intel.memory.review(id,dead[id])==game.intel.memory.review(id,F.END))
	for report in game.situation(F.END).reports:
		if report.who in dead: assert(report.sent<=dead[report.who])
