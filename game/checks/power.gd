extends SceneTree
const Parts = preload("res://assembly.gd")
const Battle = preload("res://station/battle.gd")
const Gates = preload("res://station/gates.gd")
const S = 1000000

func _initialize() -> void:
	var parts = Parts.new()
	var base = Battle.new(parts)
	var variant = Battle.new(parts,Gates.with_supply())
	for game in [base,variant]:
		game.start(0)
		game.pump(game.session.run,3*S)
	var w = variant.session.world
	assert(not w.read("supply",["working"]).working and not w.read("door",["open"]).open)
	assert(w.read("manual",["open"]).open and not w.read("manual",["jam"]).jam)
	assert(variant.commander()==base.commander() and variant.reports.route()==base.reports.route())
	Gates.operate(w,"manual",false,"manual/close")
	assert(not w.read("manual",["open"]).open)
	Gates.operate(w,"manual",true,"manual/reopen")
	assert(w.read("manual",["open"]).open)
	var next = Parts.new()
	next.storage = Parts.Streams
	var loaded = Battle.load_game(next, variant.save(),3*S)
	assert(loaded.order("open"))
	loaded.pump(loaded.session.run,4*S)
	assert(loaded.reports.route().blocked)
	assert(loaded.commander().reports==base.commander().reports)
	loaded.pump(loaded.session.run,20*S)
	assert(loaded.review(5*S).facts.team.blocked)
	assert(loaded.review(5*S).reports.back().text.contains("受阻"))
	assert(loaded.review(5*S).events.filter(func(e): return e.source=="outage/3000000").size()==2)
	print("PASS independent supply / unaffected manual door / delayed report / alternate restore")
	quit()
