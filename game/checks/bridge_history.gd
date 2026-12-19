extends SceneTree
const Parts=preload("res://assembly.gd")
const Battle=preload("res://bridges/battle.gd")
const Work=preload("res://core/progress.gd")
const S=1000000
const END=Battle.Field.END

func _initialize():
	var g=Battle.new(Parts.new())
	var s=g.session
	s.begin(0)
	g.pump(s.run,5*S)
	assert(g.dispatch(0))
	g.pump(s.run,5250000)
	var transit=g.save()
	g.pump(s.run,8050000)
	s.pause(s.run)
	var snap=g.save()
	s.resume(s.run,8050000)
	g.pump(s.run,END)
	var result=g.review(END)
	assert(result.result.down.min()>0)
	var restored=Battle.load_game(Parts.new(),transit,5250000)
	restored.pump(restored.session.run,END)
	assert(restored.review(END)==result and restored.witnesses(END)==g.witnesses(END))
	# At 8.05 s the new baseline has only lost enemies. Save again after
	# casualties on both sides and recover the combat history from E2 alone.
	var later=Battle.load_game(Parts.new(),transit,5250000)
	later.pump(later.session.run,12150000)
	later.session.pause(later.session.run)
	var cross=Parts.new()
	cross.storage=Parts.Streams
	var resumed=Battle.load_game(cross,bytes_to_var(var_to_bytes(later.save())),40*S)
	assert(resumed.session.clock.now==12150000)
	resumed.session.resume(resumed.session.run,40*S)
	resumed.pump(resumed.session.run,60*S)
	var fallen=resumed.review(12150000).losses.filter(func(e):return e.hp==0)
	assert(fallen.any(func(e):return e.id in Battle.Field.BLUE))
	assert(fallen.any(func(e):return e.id not in Battle.Field.BLUE))
	assert(resumed.review(END)==result and resumed.witnesses(END)==g.witnesses(END))
	print("V2 restored both sides at 12.15 ",fallen)
	transit.radio.mail.pop_back()
	assert(Battle.load_game(Parts.new(),transit,0)==null)
	for variant in ["interval","streams"]:
		var parts=Parts.new()
		if variant=="interval": parts.time_source=Parts.Intervals
		else: parts.storage=Parts.Streams
		var saved=Battle.load_game(parts,snap,40*S)
		var other=saved.session
		saved.pump(other.run,70*S)
		assert(other.clock.now==8050000)
		other.resume(other.run,72*S)
		for t in range(72*S,95*S,16667):
			saved.pump(other.run,t)
		assert(saved.review(END)==result)
		assert(saved.witnesses(END)==g.witnesses(END))
		assert(other.world.history()==s.world.history())
		basis(parts)
		print("V1/V2 ",variant," 8.05 restore = long frame; ",result.result," losses ",result.losses.size())
	assert(not snap.has("events") and not snap.has("last"))
	assert(g.events.size()>0)
	var saved_copy=snap.duplicate(true)
	for fault in ["lost","no cause","old","wrong destination","lost receipt"]:
		var bad=snap.duplicate(true)
		match fault:
			"lost": bad.world.changes.pop_back()
			"no cause":
				for e in bad.world.changes:
					if e.effect=="exchange" and not e.detail.shots.is_empty():
						e.detail.shots=[]
						break
			"old": bad.format="bridges/1"
			"wrong destination": bad.roles.destinations["陈越"]=1
			"lost receipt": bad.radio.deliveries.clear()
		assert(Battle.load_game(Parts.new(),bad,0)==null)
		assert(g.review(END)==result and saved_copy==snap)
	assert(Battle.load_game(Parts.new(),snap,0)!=null)
	work(s.run)
	refused_fire()
	print("PASS clock, attempts, effect basis")
	quit()

func basis(parts):
	var g=Battle.new(parts)
	var s=g.session
	var w=s.world
	s.begin(0)
	g.pump(s.run,5*S)
	g.dispatch(0)
	var pos=w.basis({"陈越":["p"]})
	var health=w.basis({"陈越":["hp"]})
	var missing=w.basis({"陈越":["absent"]})
	g.pump(s.run,5900000)
	assert(w.commit(s.run,w.now,"missing","probe",{},missing)=="recheck")
	assert(w.commit(s.run,w.now,"position","probe",{},pos)=="recheck")
	assert(w.commit(s.run,w.now,"health","probe",{},health)=="applied")
	assert(w.commit(s.run,w.now,"health","probe",{},health)=="duplicate")
	assert(w.commit("old",w.now,"health","probe",{},health)=="old_run")
	g.pump(s.run,END)
	assert(g.review(END).result.down.min()>0)

func work(run):
	var job=Work.new(run)
	var key="陈越/增援"
	assert(job.request(key,5*S,{},1))
	assert(job.start_work(key,5*S,1))
	assert(job.request(key,5600000,{},2))
	assert(not job.request(key,5600000,{},2))
	assert(job.start_work(key,6*S,2))
	assert(not job.returned(run,key,6*S,S,"old",1))
	assert(job.rejected.size()==1)
	var next=Work.new("next")
	next.restore(job.save(),7*S)
	assert(next.start_work(key,7*S,2))
	assert(not next.returned(run,key,7*S,2*S,"old instance",2))
	assert(next.returned("next",key,7*S,2*S,"new",2))
	assert(next.take_through(9*S-1).is_empty())
	var done=next.take_through(9*S).front()
	assert(done.waited==400000 and done.spent==S and done.compute==2*S and done.answer=="new")
	print("V1 replacement: dropped stale attempt and prior run; queue ",done.waited," prior ",done.spent," recompute ",done.compute)

# Refuse one actual exchange at the E2 boundary, keeping movement intact.
class RefuseFirst extends "res://core/world.gd":
	var refused := -1
	func commit(instance: String, at: int, source: String, effect: String,
			write: Dictionary, requires: Dictionary = {}, detail: Dictionary = {}) -> String:
		if refused<0 and effect=="exchange" and not detail.shots.is_empty():
			refused=at
			return "old_run"
		return super.commit(instance,at,source,effect,write,requires,detail)

func refused_fire():
	var g=Battle.new(Parts.new())
	var s=g.session
	s.world=RefuseFirst.new(s.run,Battle.Field.setup(0),Parts.Table)
	s.begin(0)
	g.pump(s.run,END)
	var at=s.world.refused
	assert(at>0 and g.review(END).result.down.min()>0)
	assert(g.review(at).shots.is_empty() and g.review(at).losses.is_empty())
	assert(g.situation(at+Battle.DELAY).shots.is_empty())
	for who in g.ids:
		assert(g.intel.memory.review(who,at+Battle.Field.STEP).entries.all(func(e):return e.kind!="听觉"))
	print("V2 first refused volley ",at," no hits or sound, subsequent fight ",g.review(END).result)
