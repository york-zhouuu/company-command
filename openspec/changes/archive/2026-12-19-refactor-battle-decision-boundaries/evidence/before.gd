extends SceneTree
# Only run with the frozen v1 source in a throwaway project.
const B=preload("res://bridges/battle.gd")
const A=preload("res://assembly.gd")
const P=preload("res://core/progress.gd")
const Slot=preload("res://core/slot.gd")
const END=B.Field.END
func start(w=0,a=0):
	var g=B.new(A.new(),w,a,"reference")
	g.session.begin(0)
	return g
func tick(g,t):
	g.pump(g.session.run,t)
func _initialize():
	var f=FileAccess.open("res://original.jsonl",FileAccess.WRITE)
	var ref
	var snap
	for x in [[0,0,-1,0],[0,0,0,5],[0,0,1,5],[0,0,0,11],[1,0,0,5],[1,1,1,5]]:
		var g=start(x[0],x[1])
		tick(g,x[3]*1000000)
		if x[2]>=0: g.dispatch(x[2])
		if x==[0,0,0,5]:
			ref=g
			tick(g,5800000)
			print("R9 ",g.session.world.read("陈越",["moving"])," personal ",g.intel.memory.review("陈越",5800000).entries.size())
			tick(g,8050000)
			g.session.pause(g.session.run)
			snap=g.save()
			assert(Slot.new("res://v1.save").store(snap))
			g.session.resume(g.session.run,8050000)
		tick(g,END)
		var v=g.review(END)
		f.store_line(JSON.stringify({"input":x,"result":v.result,"losses":v.losses,"people":g.witnesses(END),"inbox":g.situation(END).reports}))
		print(x,v.result)
	f.close()
	for k in [0,1]:
		var parts=A.new()
		if k==0: parts.time_source=A.Intervals
		else: parts.storage=A.Streams
		var g=B.load_game(parts,snap,40000000)
		g.session.resume(g.session.run,72000000)
		for t in range(72000000,95000000,16667): tick(g,t)
		print("R1 ",k," same ",g.session.world.history()==ref.session.world.history() and g.witnesses(END)==ref.witnesses(END) and g.situation(END)==ref.situation(END))
		var world=g.session.world
		for field in ["hp","absent"]:
			print("R3 ",k,field,world.commit(g.session.run,END,field,"check",{},world.basis({"陈越":[field]})))
	var p=P.new("run")
	for t in [5000000,5600000]:
		p.request("a",t,{"version":t})
		p.start_work("a",t)
	p.returned("run","a",6000000,1000000,"first")
	print("R2 ",p.take_through(6600000))
	snap.events=[]
	var split=B.load_game(A.new(),snap,0)
	split.session.resume(split.session.run,0)
	tick(split,END)
	print("R4 ",split.review(END).result.down," recorded deaths ",split.review(END).losses.filter(func(e):return e.hp==0).size())
	var alt=start()
	alt.ids[0]="方原"
	alt.ids[1]="林川"
	tick(alt,500000)
	var m=alt.intel.memory
	var doc=m.brief("林川",500000,"watch",["敌北1"],50)
	var draft=m.review("林川",500000).briefs.back()
	tick(alt,600000)
	print("R5 ",m.latest("敌北1","林川",600000))
	print("R6 ",doc," still current ",m.current("林川",draft,600000))
	var recall=m.recall("林川","敌北1",600000)
	m.attempt("林川",600000,recall,"目击 · "+recall.value,true,"")
	print("R7 ",m.review("林川",600000).attempts)
	tick(alt,5000000)
	alt.dispatch(0)
	tick(alt,6000000)
	m.recall("林川","敌北1",6000000)
	tick(alt,END)
	for g in [ref,alt]:
		print("R8 ",g.situation(4400000).reports.filter(func(r):return r.text.contains("敌北4")))
		print("R10 ",g.witnesses(6000000)[0])
	var clean=start()
	tick(clean,5000000)
	clean.dispatch(0)
	tick(clean,6000000)
	clean.intel.memory.recall("林川","敌北1",6000000)
	tick(clean,END)
	print("R10 recall only: ",clean.witnesses(6000000)[0]," same packets ",clean.packets==ref.packets," same world ",clean.session.world.history()==ref.session.world.history())
	for packet in ref.packets: packet.reports=[]
	print("R11 ",ref.situation(1400000).markers["敌北1"])
	for packet in ref.packets:
		if packet.at==1400000: packet.at=6150000
	ref.packets.sort_custom(func(a,b):return a.at<b.at)
	for t in [6100000,6150000,6200000]: print(t," ",ref.situation(t).markers["敌北1"].hp)
	print("R12 same providers ",A.new().perception("r",[]).get_script()==A.Perception," ",A.new().memory([]).get_script()==A.Memory)
	quit()
