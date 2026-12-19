extends SceneTree
## All checks use the playable battle. Counterfactuals can save casualties.
const Battle=preload("res://bridges/battle.gd")
const Parts=preload("res://assembly.gd")
const Observer=preload("res://checks/fixtures/reference_observer.gd")
const Ledger=preload("res://checks/fixtures/reference_memory.gd")
const F=Battle.Field
const S=1000000
const END=F.END
const RESERVE="陈越"
const GUARD="林川"
const PLAN={"lane":0,"version":1,"text":"收到北桥预案启动信号后出发"}
var _evidence
var _samples=[]
var _inputs=[]
var _base
var _assertions:=0

func _initialize():
	var path:=OS.get_environment("BRIDGE_EVIDENCE")
	if not path.is_empty():
		_evidence=FileAccess.open(path.path_join("variants.jsonl"),FileAccess.WRITE)
	var parts=Parts.new()
	parts.on_choice=observe
	var g=begin(parts)
	g.pump(g.session.run,5*S)
	g.dispatch(0)
	g.pump(g.session.run,8050000)
	print("save @8.05 bytes ",var_to_bytes(g.save()).size())
	_base=finish("V1-V8 direct",g)
	assert(_base.review(END).result.down.min()>0)
	var t=Time.get_ticks_usec()
	for i in 30: _base.review(i*S)
	print("30 historical queries us ",Time.get_ticks_usec()-t)
	_samples=_inputs.duplicate(true)
	print("bridge-choice/2 requests ",_samples.size())
	if not path.is_empty():
		var file=FileAccess.open(path.path_join("choice-v2.jsonl"),FileAccess.WRITE)
		for who in [GUARD,RESERVE,"敌北1"]:
			for kind in ["report","order","aim"]:
				var sample=_samples.filter(func(x):return x.who==who and x.kind==kind)
				if not sample.is_empty(): file.store_line(JSON.stringify(sample.front()))
		file.close()
	perception()
	recall()
	swap()
	reports()
	orders()
	plans()
	feed()
	async_reply()
	combine()
	if _evidence: _evidence.close()
	assert(_assertions==9)
	print("PASS V1 and V3–V8")
	quit()

func observe(input):
	_inputs.append(input.duplicate(true))
	input.options.clear() # Must not change what the actual policy receives.

func begin(parts):
	var g=Battle.new(parts)
	g.session.begin(0)
	return g

func finish(label,g):
	g.pump(g.session.run,END)
	var v=g.review(END)
	var orders=g.witnesses(END).back().orders
	print(label," down=",v.result.down," held=",v.result.held," sent=",g.radio.sent.size())
	if _evidence:
		_evidence.store_line(JSON.stringify({"name":label,"config":g.config,"orders":g.orders,
			"result":v.result,"losses":v.losses,"reserve":orders,"sent":g.radio.sent.size()}))
	return g

func run_case(label,config={},limit=""):
	var parts=Parts.new()
	parts.exercise=config
	var g=begin(parts)
	g.pump(g.session.run,5*S)
	assert(g.dispatch(0,limit))
	return finish(label,g)

func same(g):
	return g.session.world.history()==_base.session.world.history() and g.review(END)==_base.review(END) and g.witnesses(END)==_base.witnesses(END) and g.roles.decisions.log==_base.roles.decisions.log and g.intel.save()==_base.intel.save() and g.radio.save()==_base.radio.save()

func perception():
	var parts=Parts.new()
	parts.exercise={"names":{"敌北1":"未识别代号"}}
	_inputs=[]
	parts.on_choice=observe
	var renamed=begin(parts)
	renamed.pump(renamed.session.run,5*S)
	renamed.dispatch(0)
	finish("V3 renamed",renamed)
	var friendly=func(x):return x.who in F.BLUE
	assert(_samples.filter(friendly)==_inputs.filter(friendly))
	assert(_base.situation(END)==renamed.situation(END))
	assert(not str(_inputs.filter(friendly)).contains("未识别代号"))
	var first=_base.intel.memory.latest(GUARD,"接触1",600000)
	assert(not first.is_empty() and first.precision=="约四米网格" and first.position.x!=_base.review(600000).markers["敌北1"].p.x)
	var cover=F.WALLS.duplicate(true)
	cover.append([Vector2(200,0),Vector2(200,112)])
	var screened=run_case("V3 north occluded",{"walls":cover})
	assert(screened.intel.memory.latest(GUARD,"接触1",600000).is_empty())
	assert(not screened.situation(1400000).markers.has(GUARD+"/接触1"))
	var reversed=begin(Parts.new())
	reversed.ids.reverse()
	reversed.pump(reversed.session.run,5*S)
	reversed.dispatch(0)
	finish("V3 reversed actors",reversed)
	assert(reversed.intel.save()==_base.intel.save())
	assert(reversed.situation(END)==_base.situation(END))
	var shots=_base.review(END).losses
	var frames=_base.events
	var burst=frames.filter(func(x):return x.shots.size()>1)
	assert(not burst.is_empty())
	var order=burst.front().shots.duplicate(true)
	var frames_seen=[]
	for i in 2:
		var contact=Battle.Contact.new(parts,_base.session,_base.ids,0)
		var rows=_base.review(burst.front().at).markers
		contact.scan(rows,burst.front().at+F.STEP,order)
		frames_seen.append(contact.save())
		order.reverse()
		order.append(order.front())
	assert(frames_seen[0]==frames_seen[1])
	var mobile=_base.intel.memory.review(RESERVE,END).entries.filter(func(e):return _base.session.world.read(RESERVE,["moving"],e.seen).moving)
	assert(mobile.any(func(e):return e.kind=="听觉" and not e.has("position")))
	var heard_only=_samples.filter(func(i):return i.kind=="report" and i.material.facts.front().kind=="听觉")
	var moving_blind=mobile.filter(func(e):return e.kind=="听觉" and not mobile.any(func(v):return v.kind=="视觉" and v.seen==e.seen))
	assert(not moving_blind.is_empty())
	assert(not heard_only.is_empty() and heard_only.all(func(i):return not i.material.facts[0].has("position")))
	print("V3 ",first.value," moving cues ",mobile.size()," sound-only requests ",heard_only.size()," losses ",shots.size())
	_assertions+=1

func recall():
	var parts=Parts.new()
	parts.exercise={"rules":{GUARD:{"report":"recall","report_delay":20000}}}
	var g=begin(parts)
	var m=g.intel.memory
	g.pump(g.session.run,500000)
	var empty=m.brief(GUARD,500000,"观察",[],80,[],"视觉")
	assert(empty.text.is_empty() and m.current(GUARD,empty,500000))
	assert(not m.brief(GUARD,500000,"接令",[],80,["order"]).complete)
	m.remember(GUARD,{"field":"other","id":"routine","value":"轮班","kind":"简报","seen":500000},500000)
	assert(m.current(GUARD,empty,500000))
	g.pump(g.session.run,600000)
	assert(not m.current(GUARD,empty,600000))
	var key="接触1"
	var direct=m.recall(GUARD,key,600000)
	var draft=m.brief(GUARD,600000,"复述",[key],80)
	g.pump(g.session.run,610000)
	m.fade(GUARD,key,610000)
	g.pump(g.session.run,620000)
	assert(not m.current(GUARD,draft,620000))
	var vague=m.recall(GUARD,key,620000)
	assert(direct.value!=vague.value and not m.material(GUARD,620000,"回想",[key]).facts.front().has("position"))
	m.attempt(GUARD,620000,vague,"我记得有动静",false,"改说法")
	m.attempt(GUARD,620000,vague,"对方已经撤退",false,"无法证实")
	var records=m.review(GUARD,620000).attempts
	assert(records[0].basis==records[1].basis and not records[1].verified)
	assert(g.radio.sent.size()==1 and g.radio.sent.front().text==vague.value)
	g.pump(g.session.run,630000)
	m.deliver(GUARD,"original","已存目击",630000)
	var original={"seen":600000,"field":key,"value":direct.value}
	g.pump(g.session.run,640000)
	assert(not m.read_source(GUARD,"original",original,640000,false))
	g.pump(g.session.run,650000)
	assert(m.read_source(GUARD,"original",original,650000,true))
	assert(m.recall(GUARD,key,650000).value==direct.value)
	assert(g.radio.sent.size()==1 and g.situation(650000).reports.is_empty())
	# The exercise supplies a follow-up prompt only. The same personal
	# strategy decides whether to reply, and the same radio must deliver it.
	g.roles.consider_report(GUARD,key,650000)
	g.pump(g.session.run,1470000)
	var prior=g.situation(1469999).reports
	var corrected=g.situation(1470000).reports
	assert(prior.size()==1 and prior.front().text==vague.value and prior.front().at==1420000)
	assert(corrected.size()==2 and corrected.front()==prior.front())
	assert(corrected.back().text==direct.value and corrected.back().ref!=prior.front().ref)
	print("V4 inbox before and after second delivery ",corrected)
	g.pump(g.session.run,5*S)
	g.dispatch(0)
	finish("V4 recall and inspect",g)
	var recall_game=run_case("V4 speak from recall",{"rules":{GUARD:{"report":"recall"}}})
	assert(recall_game.radio.sent.any(func(r):return r.who==GUARD and r.tone=="recall" and r.text==direct.value))
	print("V4 empty -> ",direct.value," -> ",vague.value," -> authorized original")
	_assertions+=1

func swap():
	assert(same(run_case("V8 capture off")))
	for provider in ["B2","B3"]:
		for first in [false,true]:
			var alt=Parts.new()
			if provider=="B2": alt.perception_provider=Observer
			else: alt.memory_provider=Ledger
			var a=alt if first else Parts.new()
			var b=Parts.new() if first else alt
			_inputs=[]
			a.on_choice=observe
			b.on_choice=observe
			var g=begin(a)
			g.pump(g.session.run,5*S)
			g.dispatch(0)
			g.pump(g.session.run,8050000)
			var next=Battle.load_game(b,bytes_to_var(var_to_bytes(g.save())),8050000)
			assert(next!=null)
			finish("V8 "+provider+" first="+str(first),next)
			assert(same(next) and _inputs==_samples)
	_assertions+=1

func reports():
	var g=begin(Parts.new())
	g.pump(g.session.run,5*S)
	g.dispatch(0)
	g.pump(g.session.run,6*S)
	var last=g.radio.sent.filter(func(r):return r.who==GUARD).back()
	g.intel.memory.recall(GUARD,"接触1",6*S)
	finish("V5 private recall",g)
	var person=g.witnesses(6*S).front()
	assert(person.last==last and person.recall.at==6*S and person.recall.field!=last.field)
	assert(g.radio.save()==_base.radio.save() and g.session.world.history()==_base.session.world.history())
	var blocked=run_case("V5 failed sender",{"links":{GUARD:{"send":false}}})
	assert(not blocked.radio.failed.is_empty() and blocked.witnesses(END).front().last.is_empty())
	assert(blocked.radio.sent.all(func(r):return r.who!=GUARD))
	assert(blocked.situation(END).reports.any(func(r):return r.who=="方原" and r.tone=="enemy"))
	var later=run_case("V5 delayed choice",{"rules":{"方原":{"report_delay":S}}})
	assert(later.radio.sent.filter(func(r):return r.who=="方原").front().sent==_base.radio.sent.filter(func(r):return r.who=="方原").front().sent+S)
	var transit=run_case("V5 sender falls",{"links":{"许晴":{"report_delay":12*S}}})
	var death=transit.review(END).losses.filter(func(l):return l.id=="许晴" and l.hp==0).front()
	var after=transit.situation(END).reports.filter(func(r):return r.who=="许晴" and r.at>death.at)
	assert(not after.is_empty() and after.all(func(r):return r.sent<death.at))
	print("V5 last sent ",last.sent," recall ",person.recall.at," death ",death.at," arrived ",after.front().at)
	_assertions+=1

func move_at(g,who):
	for e in g.session.world.history("move"):
		if e.write.has(who): return e.at
	return -1

func orders():
	var late=run_case("V6 notice later",{"links":{RESERVE:{"attention":2*S}}})
	assert(move_at(late,RESERVE)==7800000 and move_at(late,"贺宁")==5800000)
	assert(late.intel.memory.latest(RESERVE,"order",7*S).is_empty())
	var mid=late.witnesses(7*S).back()
	assert(mid.receipts.front().at==5800000 and mid.handled.is_empty())
	assert(not late.situation(7*S).has("receipts"))
	var offgrid=run_case("V6 between ticks",{"links":{RESERVE:{"delivery":850000}}})
	assert(move_at(offgrid,RESERVE)==5900000 and offgrid.witnesses(END).back().orders.front().at==5850000)
	var parts=Parts.new()
	parts.exercise={"rules":{RESERVE:{"order_delay":2*S}}}
	var g=begin(parts)
	g.pump(g.session.run,5*S)
	g.dispatch(0)
	g.pump(g.session.run,6*S)
	g.dispatch(1)
	g.pump(g.session.run,6700000)
	assert(g.intel.memory.latest(RESERVE,"order",6700000).value.contains("北桥"))
	finish("V6 replaced while pending",g)
	assert(move_at(g,RESERVE)==8800000 and g.session.world.read(RESERVE,["lane"],8800000).lane==1)
	var wrong=run_case("V6 override aim",{"rules":{GUARD:{"aim":"wait"}}})
	assert(wrong.events.all(func(e):return e.shots.all(func(x):return x.by!=GUARD)))
	assert(wrong.review(END).losses!=_base.review(END).losses)
	var red=run_case("V6 opponent wait",{"rules":{"敌北1":{"aim":"wait"}}})
	assert(red.events.all(func(e):return e.shots.all(func(x):return x.by!="敌北1")))
	var delayed=run_case("V6 delay aim",{"rules":{GUARD:{"aim_delay":2*S}}})
	assert(delayed.roles.decisions.log.any(func(e):return e.who==GUARD and e.kind=="aim" and e.at-e.requested==2*S))
	print("V6 original/notice/offgrid/replaced ",[move_at(_base,RESERVE),move_at(late,RESERVE),move_at(offgrid,RESERVE),move_at(g,RESERVE)])
	_assertions+=1

func plans():
	var config={"plan":PLAN,"rules":{RESERVE:{"order_delay":2*S}}}
	var g=run_case("V6 prepare",config)
	var actions=g.witnesses(END).back().orders
	assert(actions.size()==2 and actions[1].origin==actions[0].attempt and move_at(g,RESERVE)==5800000)
	var question=config.duplicate(true)
	question.rules[RESERVE].plan="reconsider"
	var rethink=run_case("V6 reconsider",question)
	assert(move_at(rethink,RESERVE)==7800000 and not rethink.witnesses(END).back().orders.back().has("origin"))
	var wait=run_case("V6 added restriction",config,"先等贺宁")
	assert(move_at(wait,RESERVE)==-1 and wait.witnesses(END).back().orders.back().choice=="wait")
	var parts=Parts.new()
	parts.exercise=config
	var first=begin(parts)
	first.pump(first.session.run,5*S)
	first.dispatch(0)
	first.pump(first.session.run,6*S)
	var snap=first.save()
	var broken=snap.duplicate(true)
	broken.roles.decisions.log=broken.roles.decisions.log.filter(func(e):return e.kind!="plan")
	assert(Battle.load_game(parts,broken,6*S)==null)
	var duplicate=Battle.load_game(parts,snap,6*S)
	assert(duplicate.contact("repeat",RESERVE,1))
	finish("V6 duplicate on restore",duplicate)
	assert(duplicate.roles.decisions.log==g.roles.decisions.log and duplicate.session.world.history()==g.session.world.history())
	print("V6 plan ",actions," reconsider ",rethink.witnesses(END).back().orders.back())
	_assertions+=1

func feed():
	var silent={}
	for id in F.BLUE: silent[id]={"report":"wait"}
	var g=run_case("V7 no contacts",{"rules":silent})
	assert(g.situation(END).markers.keys().all(func(k):return k in F.BLUE))
	assert(g.situation(END).shots.is_empty())
	assert(g.situation(5800000).fired.all(func(id):return id in F.BLUE))
	assert(not g.situation(5800000).fired.is_empty())
	var device=run_case("V7 authorized contact",{"rules":silent,"links":{GUARD:{"contacts":true}}})
	assert(device.situation(1400000).markers.size()>F.BLUE.size())
	assert(device.radio.sent.is_empty())
	var two=run_case("V7 same source",{"links":{GUARD:{"contacts":true}}})
	var records=two.situation(1400000).reports.filter(func(r):return r.who==GUARD)
	assert(records.size()==2 and records[0].ref==records[1].ref)
	assert(two.situation(1400000).markers.size()==device.situation(1400000).markers.size())
	var obscured=run_case("V7 position only",{"links":{"许晴":{"health":false}}})
	assert(obscured.situation(END).markers["许晴"].hp==2 and obscured.review(END).markers["许晴"].hp==0)
	# Impair only the first transmission before it flies. History is read-only.
	two=run_case("V7 delayed leg",{"links":{GUARD:{"contacts":true,"delays":[{"start":600000,"end":700000,"delay":5550000}]}}})
	var field=GUARD+"/"+records[0].field
	for t in [6100000,6150000,6200000]:
		assert(two.situation(t).markers[field].status=="down")
	assert(two.situation(6150000).reports.any(func(r):return r.at==6150000 and r.seen==600000))
	print("V7 late ",field," preserved newer down report, two paths one ref ",records[0].ref)
	for delay in [800000,10500000]:
		var parts=Parts.new()
		parts.exercise={"links":{}}
		for who in F.BLUE: parts.exercise.links[who]={"report_delay":delay}
		var on_report=begin(parts)
		for t in range(F.STEP,END,F.STEP):
			on_report.pump(on_report.session.run,t)
			if on_report.situation(t).reports.any(func(r):return r.tone=="enemy" and r.text.contains("北桥")):
				on_report.dispatch(0)
				break
		finish("V7 first report "+str(delay),on_report)
		assert(on_report.orders.front().at==600000+delay)
		print("V7 player dispatch at ",on_report.orders.front().at)
	_assertions+=1

class HoldOne extends "res://bridges/policy.gd":
	func choose(input: Dictionary) -> Dictionary:
		if input.attempt==settings.get("defer",-1):
			return {}
		return super.choose(input)

func async_reply():
	# Use a real report pending before a casualty. No injected damage.
	var death=_base.review(END).losses.filter(func(e):return e.hp==0 and e.id in F.BLUE).front()
	var item=_samples.filter(func(i):return i.who==death.id and i.kind=="report" and i.at+S<death.at and i.at+4*S>death.at).back()
	var parts=Parts.new()
	parts.strategy=HoldOne
	parts.exercise={"rules":{death.id:{"defer":item.attempt}}}
	var g=begin(parts)
	g.pump(g.session.run,5*S)
	g.dispatch(0)
	var stop=item.at+S
	g.pump(g.session.run,stop)
	var run=g.session.run
	g.session.pause(run)
	assert(g.roles.decisions.answer(run,item.key,item.attempt,stop,4*S,"send"))
	var snapshot=g.save()
	g.pump(run,40*S)
	assert(g.save()==snapshot)
	var loaded=Battle.load_game(parts,snapshot,50*S)
	assert(loaded.session.resume(loaded.session.run,60*S))
	loaded.pump(loaded.session.run,63*S-1)
	assert(loaded.roles.decisions.pending(item.key))
	loaded.pump(loaded.session.run,63*S)
	assert(not loaded.roles.decisions.pending(item.key))
	var receipt=loaded.roles.decisions.log.filter(func(e):return e.who==death.id and e.get("attempt")==item.attempt).front()
	assert(receipt.at==item.at+4*S and receipt.status=="incapacitated")
	assert(loaded.radio.sent.all(func(r):return r.who!=death.id or r.attempt!=item.attempt))
	loaded.pump(loaded.session.run,90*S)
	finish("V1 cached answer after casualty",loaded)
	assert(loaded.session.world.history()==_base.session.world.history())
	print("V1 ",death.id," start/pause/death/return ",[item.at,stop,death.at,receipt.at]," ",receipt.status)
	_assertions+=1

class Combine extends "res://bridges/policy.gd":
	var used:=false
	func choose(input: Dictionary) -> Dictionary:
		var pick=super.choose(input)
		if not used and settings.get("combine",false) and input.kind=="aim":
			used=true
			pick.also=[{"action":"report","ref":input.options.front().ref},
				{"action":"report","ref":"unknown"}]
		return pick

func combine():
	var parts=Parts.new()
	parts.strategy=Combine
	parts.exercise={"rules":{GUARD:{"report":"wait","combine":true}}}
	var g=begin(parts)
	g.pump(g.session.run,5*S)
	g.dispatch(0)
	finish("V8 combine aim and report",g)
	var outgoing=g.radio.sent.filter(func(m):return m.who==GUARD)
	assert(outgoing.size()==1)
	var msg=outgoing.front()
	var choice=g.roles.decisions.log.filter(func(d):return d.who==GUARD and d.attempt==msg.attempt).front()
	assert(choice.kind=="aim" and choice.reports==[msg.ref] and msg.ref!="unknown")
	assert(g.session.world.history()==_base.session.world.history())
	print("V8 composite action single cited report ",msg.ref," at ",msg.sent)
	_assertions+=1
