extends SceneTree
## Each comparison runs an actual two-sided bridge battle. No scripted wounds.
const Parts=preload("res://assembly.gd")
const Battle=preload("res://bridges/battle.gd")
const Channels=Battle.Channels
const Field=Battle.Field
const Scan=preload("res://checks/fixtures/scan_delivery.gd")
const Replay=preload("res://checks/fixtures/replay_knowledge.gd")
const S=1000000
const END=Field.END
const A="林川"
const B="方原"
const H="贺宁"
const C="陈越"
const X="许晴"
var evidence
var count:=0
var groups:=0

func _initialize():
	var path:=OS.get_environment("BRIDGE_EVIDENCE")
	if path!="": evidence=FileAccess.open(path.path_join("phase3.jsonl"),FileAccess.WRITE)
	transmission()
	reports()
	casualties()
	receipts()
	sources()
	visibility()
	handover()
	versions()
	permissions()
	recovery()
	replacement()
	opponent()
	if evidence: evidence.close()
	if groups!=12:
		quit(1)
		return
	print("PASS T01–T12  combat runs=",count)
	quit()

func begin(cfg:Dictionary,parts=Parts.new()):
	parts.exercise=cfg
	var g=Battle.new(parts)
	g.session.begin(0)
	return g

func advance(g,at:int):
	g.pump(g.session.run,at)
	assert(g.session.clock.now==at)
	return g.situation(at)

func deploy(cfg:Dictionary,parts=Parts.new()):
	var g=begin(cfg,parts)
	advance(g,5*S)
	assert(g.dispatch(0))
	return g

func start(g,who:String):
	for event in g.session.world.history("move"):
		if event.write.has(who): return event.at
	return -1

func finish(g,label:String):
	advance(g,END)
	var review=g.review(END)
	var dead=[0,0]
	for loss in review.losses:
		assert(not loss.by.is_empty() and g.session.world.read(loss.id,["hp"],loss.at).hp==loss.hp)
		assert(loss.by.all(func(w):return (w in Field.BLUE)!=(loss.id in Field.BLUE)))
		if loss.hp==0: dead[int(loss.id not in Field.BLUE)]+=1
	assert(dead==review.result.down and dead.min()>0)
	var stats={"name":label,"config":g.config,"orders":g.orders,"first":start(g,C),"losses":review.losses,"result":review.result,
		"peak":g.radio.transport.peak,"paths":g.radio.transport.legs.size(),"receipts":g.radio.deliveries,
		"feedback":g.situation(END).feedback,"failures":g.radio.failed}
	if label=="T11 original":
		var watch=Time.get_ticks_usec()
		for i in 30: g.situation(END)
		print("30 views (us) ",Time.get_ticks_usec()-watch)
	var actions=g.roles.decisions.log.filter(func(e):return e.kind not in ["aim","report","notice"])
	stats.actions=actions
	assert(g.communications(END).size()>0)
	assert(g.communications(5*S).all(func(e):return e.begin<=5*S and e.get("read",0)<=5*S))
	stats.contacts=g.situation(END).reports.filter(func(e):return e.tone=="enemy").slice(0,3)
	stats.first_shot=-1
	for e in g.events:
		if e.shots.any(func(shot):return shot.by==C):
			stats.first_shot=e.at
			break
	stats.mail=g.radio.transport.legs.filter(func(l):return l.body.kind not in ["telemetry"] and (l.source in [A,B,C,H,X,"连部"] or l.target=="敌北5")).map(func(l):
		return [l.source,l.target,l.sent,l.get("at",-1),l.state,l.body.kind,l.body.get("report",{}).get("ref","")])
	count+=1
	if evidence: evidence.store_line(JSON.stringify(stats))
	print(label," CH=",stats.first," outcome=",dead," held=",review.result.held," peak=",stats.peak)
	return stats

func transmission():
	var times:={}
	for op in ["wait","ask","repeat","via"]:
		var g=deploy(Channels.setup(3))
		advance(g,6*S)
		if op!="wait":
			assert(g.contact(op,C,1,"click"))
			var after=g.radio.transport.legs.size()
			assert(g.contact(op,C,1,"click") and after==g.radio.transport.legs.size())
		var result=finish(g,"T01 "+op)
		times[op]=result.first
		if op=="ask": assert(str(result.feedback).contains("未见该令"))
		if op=="via": assert(result.actions.any(func(e):return e.who==H and e.choice=="relay"))
		assert(g.orders.size()==1)
	assert(times.via>0 and times.wait<0 and times.repeat<0 and times.ask<0)
	var g=deploy(Channels.setup(0))
	advance(g,6*S)
	assert(g.contact("repeat",C,1))
	var view=advance(g,6600000)
	assert(view.feedback["1/"+C].back().attempt=="issue/1/"+C)
	assert(not str(view.feedback).contains("本人回复"))
	finish(g,"T01 early retry")
	assert(g.witnesses(END).back().orders.size()==1)

	groups+=1

func reports():
	var times:=[]
	for mode in [1,0,2]:
		var cfg=Channels.setup(mode)
		# Same independent observation remains available to the leader, but
		# his personally initiated report is held in all three runs.
		cfg.get_or_add("rules",{}).get_or_add(B,{}).report="wait"
		var g=begin(cfg)
		for at in range(100000,10*S,100000):
			var v=advance(g,at)
			var north=v.reports.filter(func(m):return m.tone=="enemy" and m.text.contains("北桥"))
			if north.is_empty(): continue
			if mode==0: assert(north.front().quoted==A and north.front().seen==600000)
			times.append(at)
			assert(g.dispatch(0))
			break
		assert(g.orders.size()==1)
		finish(g,"T02 mode="+str(mode))
	print("T02 dispatch times ",times)
	assert(times[0]<times[1] and times[1]<times[2])
	var observed=[]
	var parts=Parts.new()
	parts.on_choice=func(i):
		if i.who==B and i.kind=="notice": observed.append(i)
	var cfg=Channels.setup(0)
	cfg.rules={B:{"notice":"wait"}}
	var g=deploy(cfg,parts)
	finish(g,"T02 wait")
	assert(not observed.is_empty() and observed.all(func(i):return i.material.facts.is_empty() or i.material.facts.all(func(f):return f.field=="body")))
	assert(not g.radio.sent.any(func(r):return r.has("via") and r.quoted==A))

	groups+=1

func casualties():
	for delay in [7000000,8000000]:
		var cfg=Channels.setup(1)
		cfg.links[X]={"operation":delay,"report_delay":2*S}
		var g=deploy(cfg)
		var result=finish(g,"T03 op="+str(delay))
		var death=result.losses.filter(func(x):return x.id==X and x.hp==0).front().at
		var reports=g.situation(END).reports.filter(func(e):return e.who==X and e.at>death)
		print("T03 ",death," late=",reports.size())
		assert((not reports.is_empty())==(delay==7*S))
		assert(reports.all(func(r):return r.sent<death))
	for until in [6999999,7000000]:
		var cfg=Channels.setup(0)
		cfg.links[C]={"offline_until":until,"hold":true,"ttl":2*S}
		var g=deploy(cfg)
		var result=finish(g,"T03 pickup="+str(until))
		assert((result.first>0)==(until<7*S))

	groups+=1

func receipts():
	var reference={}
	for mode in ["no return","waiting","silent"]:
		var cfg=Channels.setup(0)
		cfg.acks=false
		cfg.links[C]={"position":false}
		cfg.rules={C:{"order_delay":3*S}}
		match mode:
			"no return": cfg.links[C]["return"]=false
			"waiting": cfg.links[C].attention=2*S
			"silent": cfg.rules[C].reply="wait"
		var g=deploy(cfg)
		var v=advance(g,6900000)
		if reference.is_empty(): reference=v
		for k in v:
			assert(v[k]==reference[k])
		finish(g,"T04 "+mode)
	var g=deploy(Channels.setup(6))
	var result=finish(g,"T04 single direction")
	assert(result.first==5800000 and result.feedback["1/"+C].size()==1)

	groups+=1

func sources():
	var cfg=Channels.setup(1)
	cfg.links[A]={"contacts":true,"delays":[{"start":600000,"end":800000,"delay":5450000}]}
	var g=deploy(cfg)
	advance(g,6300000)
	for at in [6100000,6150000]:
		var v=g.situation(at)
		assert(v.markers[A+"/接触1"].status=="down")
		assert(v.markers.has(B+"/接触1"))
	var old=g.situation(6150000)
	assert(old.reports.filter(func(m):return m.get("ref")==A+"/1").size()==2)
	finish(g,"T05 two paths")
	var normal=deploy(Channels.setup(1))
	finish(normal,"T05 direct")
	assert(normal.situation(END).sources==g.situation(END).sources)
	cfg=Channels.setup(1)
	cfg.rules={A:{"corrections":true}}
	var fix=deploy(cfg)
	var before=fix.situation(5*S)
	advance(fix,7*S)
	var changed=fix.situation(7*S)
	assert(changed.reports.any(func(r):return r.get("corrects")==A+"/1"))
	assert(changed.markers[A+"/接触1"].status=="down")
	assert(fix.situation(5*S)==before)
	finish(fix,"T05 correction")
	# Feed two incompatible authorised descriptions to the original projection.
	# Only publication data changes; preserve the entire engagement.
	var conflict=deploy(Channels.setup(1))
	var a=conflict.situation(5*S).markers[A+"/接触1"].duplicate(true)
	var other=conflict.situation(5*S).markers[B+"/接触1"].duplicate(true)
	assert(a.p!=other.p)
	other.contact=a.contact
	other.seen=a.seen
	var claim={"who":B,"channel":"report","tone":"enemy","ref":"disputed","text":"位置有分歧","seen":a.seen}
	other.ref=claim.ref
	conflict.knowledge.accept(5*S,{"kind":"report","report":claim,"point":other})
	var joined=conflict.situation(5*S)
	assert(a.contact in joined.conflicts and not joined.markers.has(a.contact))
	assert(joined.markers.has(B+"/接触1"))
	finish(conflict,"T05 conflicting claims")

	groups+=1

func visibility():
	for mode in [0,4,5]:
		var g=deploy(Channels.setup(mode))
		var v=advance(g,15*S)
		if mode==4: assert(v.markers[X].hp==2 and not v.markers[X].health_current and not v.markers[X].old)
		if mode==5:
			assert(v.markers[H].old and v.markers[H].hp==1 and not v.markers[H].follow)
			assert(v.reports.any(func(m):return m.text==H+"负伤"))
		finish(g,"T06 "+str(mode))
	var cfg=Channels.setup(5)
	cfg.links[H].start_position=false
	cfg.links[H].health=false
	cfg.links[H].start_health=false
	var g=deploy(cfg)
	assert(not g.situation(0).markers.has(H))
	finish(g,"T06 unknown")

	groups+=1

func handover():
	for mode in [0,7,9]:
		var g=deploy(Channels.setup(mode))
		var v=advance(g,6100000)
		if mode==7:
			assert(v.term==2 and not v.markers[C].has("p") and v.fired.is_empty())
			assert(g.situation(5*S).term==2)
		if mode==9:
			var routes=g.radio.transport.legs.filter(func(l):return l.target==Channels.NORTH)
			assert(routes.front().at==3*S)
		finish(g,"T07 "+str(mode))
		if mode==7: assert(g.situation(5*S).term==1)
	var cfg=Channels.setup(9)
	cfg.posts.pop_back()
	var vacant=deploy(cfg)
	finish(vacant,"T07 no successor")
	assert(vacant.radio.transport.legs.filter(func(l):return l.target==Channels.NORTH).front().state=="expired")
	cfg=Channels.setup(0)
	cfg.links[B]={"attention":S}
	cfg.posts=[{"at":2*S,"post":Channels.NORTH,"actor":H}]
	var replaced=deploy(cfg)
	finish(replaced,"T07 change before opening")
	assert(not replaced.radio.sent.any(func(r):return r.who==B and r.get("quoted")==A))
	assert(replaced.intel.memory.review(H,END).entries.any(func(e):return e.get("sender")==A))

	groups+=1

func versions():
	for action in ["amend","cancel","late"]:
		var cfg=Channels.setup(0,1)
		if action=="late": cfg.links[C]={"delivery":4*S,"revision_delay":800000}
		var g=deploy(cfg)
		advance(g,6*S)
		assert(g.dispatch(-1 if action=="cancel" else 1))
		finish(g,"T08 "+action)
		assert(g.intel.memory.latest(C,"order",END).id=="order/2")
		if action=="cancel": assert(not g.roles.destinations.has(C))
		else: assert(g.roles.destinations.get(C)==1)

	groups+=1

func permissions():
	var cfg=Channels.setup(11)
	var g=deploy(cfg)
	var v=g.situation(5*S)
	assert(not v.unread.is_empty() and v.markers.size()==6)
	var ticket=v.unread.keys().front()
	assert(g.inspect(ticket) and not g.inspect(ticket))
	assert(g.situation(5*S).markers.size()==7)
	finish(g,"T09 read")
	cfg.access=[{"at":4*S,"term":2,"originals":false,"contacts":false,"audio":false}]
	g=deploy(cfg)
	assert(not g.inspect(ticket))
	assert(g.situation(5*S).markers.size()==6)
	finish(g,"T09 restricted")
	var same={}
	for shift in [0,7]:
		cfg=Channels.setup(1)
		cfg.positions={"敌北5":Vector2(418+shift,56)}
		cfg.access=[{"at":6*S,"term":2,"effects":false,"audio":false,"position":false}]
		g=deploy(cfg)
		var early=advance(g,5800000)
		if same.is_empty(): same=early
		assert(early==same)
		var flash=early.effects.front()
		assert(g.allow_effect(flash))
		var cut=advance(g,6*S)
		assert(not g.allow_effect(flash) and cut.effects.is_empty() and cut.fired.is_empty())
		finish(g,"T09 hidden offset "+str(shift))
	var sound=deploy(Channels.setup(1))
	var v2=advance(sound,8*S)
	var cues=v2.effects.filter(func(e):return e.has("sound"))
	assert(not cues.is_empty() and cues.all(func(e):return not e.has("p") and not e.has("who")))
	finish(sound,"T09 direction only")

	groups+=1

func recovery():
	for at in [650000,1550000,2050000,6050000,8050000]:
		var cfg=Channels.setup(7)
		cfg.links[B]={"attention":300000}
		var g=begin(cfg)
		if at>5*S:
			advance(g,5*S)
			assert(g.dispatch(0))
		advance(g,at)
		var s=g.session
		s.pause(s.run)
		var snapshot=g.save()
		var other=Battle.load_game(Parts.new(),bytes_to_var(var_to_bytes(snapshot)),40*S)
		assert(other!=null and other.situation(at)==g.situation(at))
		other.pump(s.run,42*S)
		assert(other.session.clock.now==at)
		s.resume(s.run,at)
		other.session.resume(other.session.run,40*S)
		other.pump(other.session.run,40*S+END-at)
		var loss=finish(g,"T10 original "+str(at))
		var replay=finish(other,"T10 restore "+str(at))
		loss.erase("name")
		replay.erase("name")
		assert(loss==replay and other.situation(END)==g.situation(END))
		assert(other.radio.save()==g.radio.save())
		if at>5*S:
			var broken=snapshot.duplicate(true)
			broken.knowledge.erase("terms")
			assert(Battle.load_game(Parts.new(),broken,0)==null)
			broken=snapshot.duplicate(true)
			broken.radio.legs.pop_back()
			assert(Battle.load_game(Parts.new(),broken,0)==null)
			broken=snapshot.duplicate(true)
			broken.radio.originals.clear()
			assert(Battle.load_game(Parts.new(),broken,0)==null)
			assert(g.situation(END)==other.situation(END))
		print("T10 bytes ",at," ",var_to_bytes(snapshot).size())

	groups+=1

func replacement():
	var original=deploy(Channels.setup(0))
	var base=finish(original,"T11 original")
	for supply in ["B1","B4"]:
		for first in [true,false]:
			var other=Parts.new()
			if supply=="B1": other.delivery_provider=Scan
			else: other.knowledge_provider=Replay
			var g=deploy(Channels.setup(0),other if first else Parts.new())
			var early=advance(g,6100000)
			assert(early==original.situation(6100000))
			var restored=Battle.load_game(Parts.new() if first else other,g.save(),6100000)
			assert(restored!=null and restored.situation(6100000)==early)
			var stats=finish(restored,"T11 "+supply+" "+str(first))
			assert(stats.losses==base.losses and stats.actions==base.actions and stats.mail==base.mail)
			for at in [5*S,10*S,END]:
				assert(restored.situation(at)==original.situation(at) and restored.review(at)==original.review(at))

	groups+=1

func opponent():
	for mode in ["all","no share","no return"]:
		var cfg=Channels.setup(8)
		cfg.links["敌北1"]={"send":mode!="no share"}
		cfg.acceptance=true
		if mode=="no return": cfg.links[C]={"return":false}
		var g=deploy(cfg)
		var result=finish(g,"T12 share="+str(mode))
		var checks=result.actions.filter(func(e):return e.who=="敌北5" and e.choice=="check")
		assert((not checks.is_empty())==(mode!="no share"))
		assert(g.situation(END).reports.all(func(r):return r.who!="敌北1"))
		assert(result.feedback["1/"+C].any(func(e):return e.kind=="accepted")==(mode!="no return"))

	groups+=1
