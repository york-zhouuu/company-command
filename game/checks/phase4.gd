extends "res://checks/combat_trial.gd"

func play_case(label:String,index:int,save_at:=0,alternate:=false,cancel:=false) -> Dictionary:
	samples.clear()
	var parts=Parts.new()
	var g=start(index,{},parts)
	step(g,5000000)
	assert(g.dispatch(0))
	step(g,6400000)
	assert(not g.situation(6400000).has("timeline"))
	if alternate: parts.passage_provider=preload("res://checks/fixtures/segment_passage.gd")
	if save_at>0:
		step(g,save_at)
		g=recover(g,parts)
	if cancel:
		step(g,7100000)
		assert(g.dispatch(-1))
	var r:=record(g,label,{"damage":g.session.world.history("passage_damage")})
	var owner:=""
	for e in r.actions:
		if e.phase=="cross":
			assert(owner=="")
			owner=e.who
		elif e.who==owner and e.phase in ["finish","cancel","down"]: owner=""
	assert(owner=="")
	return r

func _initialize():
	var clear=play_case("intact",0)
	var first=samples.filter(func(d):return d.kind=="order")
	var broken=play_case("damage",1)
	assert(first==samples.filter(func(d):return d.kind=="order"))
	assert(broken.detail.damage.size()==1)
	var paths=samples.filter(func(d):return d.kind=="route" and d.options.front().id=="search")
	var closed=play_case("too narrow",3)
	assert(paths==samples.filter(func(d):return d.kind=="route" and d.options.front().id=="search"))
	var held=play_case("report",2)
	var cancelled=play_case("cancel",1,0,false,true)
	for who in Field.RESERVE:
		assert(phases(clear,who)==["advance","arrived"])
		assert("cross" in phases(broken,who))
		assert("cross" not in phases(closed,who) and "search" not in phases(held,who))
		assert("cancel" in phases(cancelled,who))
	for at in [8000000,9200000]:
		var r=play_case("restore "+str(at),1,at,true)
		assert(r.actions==broken.actions and r.losses==broken.losses)
	print("PASS personal methods, permits, execution and passage")
	quit()
