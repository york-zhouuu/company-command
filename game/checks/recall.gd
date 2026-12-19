extends SceneTree
## Compare the same inquiry, old notice and reopening. Vary the requested
## *role-side input*, never an order's wording or the answer it produces.
const Battle = preload("res://station/battle.gd")
const Parts = preload("res://assembly.gd")
const D = Battle.Deployment
const S = D.S

func _initialize() -> void:
	provenance()
	budget()
	question()
	interruption()
	print("PASS delivery, conflict, retention, consultation and response choices")
	quit()

func provenance() -> void:
	var m = Parts.new().memory(["runner","lead"])
	m.association="alternative"
	m.expression=preload("res://observation/retention.gd").describe
	m.deliver("runner","archive","通告",100)
	var old := {"seen":50,"field":"access","value":"东梯停用"}
	assert(not m.read_source("runner","archive",old,150,false))
	assert(m.latest("runner","access",150).is_empty())
	assert(m.read_source("runner","archive",old,200,true))
	assert(m.recall("runner","access",250,"confused").value=="东梯停用")
	m.remember("runner",{"id":"map","seen":10,"field":"alternative","kind":"旧图","value":"西梯"},300)
	m.fade("runner","access",310)
	assert(m.recall("runner","access",315).value=="有一处停用，地点没把握")
	var wrong: Dictionary = m.recall("runner","access",350,"confused")
	assert(wrong.value.contains("西梯") and wrong.basis.size()==2)
	m.attempt("runner",350,wrong,wrong.value,true,"凭印象")
	assert(not m.brief("runner",350,"判断",["access"],30).text.contains("东梯"))
	assert(m.recall("runner","access",360,"forgot").value.is_empty())
	assert(m.brief("runner",360,"判断",["access"],30).text.is_empty())
	m.attempt("runner",360,{"basis":[],"value":""},"原文写了西梯",false,"无据")
	assert(m.review("runner",360).attempts.back().unsupported)
	assert(m.read_source("runner","archive",old,400,true))
	assert(m.recall("runner","access",400).value=="东梯停用")
	assert(m.review("runner",400).attempts.front().text==wrong.value)
	assert(m.latest("lead","access",400).is_empty())
	assert(m.infer("runner",405,"hypothesis","所有入口不可用","access"))
	assert(m.latest("runner","hypothesis",410).kind=="推断")
	for key in ["a","a-relay","b"]:
		var same: bool = key.begins_with("a")
		m.remember("lead",{"id":key,"origin":"a" if same else "b","kind":"转述",
			"seen":350,"arrived":420,"field":"access","value":wrong.value if same else "东梯停用"},450)
	assert(m.accounts("lead","access",449).is_empty())
	assert(m.accounts("lead","access",450).size()==2)
	var draft: Dictionary = m.brief("lead",460,"计划",["access"],30)
	m.remember("lead",{"id":"health","kind":"检查","seen":320,"field":"body","value":"右臂伤"},470)
	assert(m.current("lead",draft,470))
	m.remember("lead",{"id":"corrected","corrects":"a","seen":400,"arrived":490,"field":"access",
		"value":"东梯停用","kind":"更正"},500)
	assert(not m.current("lead",draft,500))
	assert(m.accounts("lead","access",500).size()==2 and m.latest("lead","body",500).seen==320)
	print("记三 same-source relay + independent conflict=2, correction invalidated related draft only, ",wrong.value," → ",m.latest("runner","access",500).value)

func budget() -> void:
	var m = Parts.new().memory(["leader"])
	for field in ["task","limit","status","past","layout"]:
		var value: String = {"task":"去车站","limit":"五秒内回报","status":"尚未确认接到人","past":"紧张","layout":"已知入口连接站台"}[field]
		m.remember("leader",{"id":field,"field":field,"seen":1,"value":value,"kind":"简报"},2)
	var essential := ["task","limit","status"]
	var first: Dictionary = m.brief("leader",5,"短报",["layout"],19,essential)
	assert(first.complete and first.text.contains("尚未确认") and not first.text.contains("站台"))
	assert(m.review("leader",5).briefs.back().omitted==["layout"])
	assert(not m.brief("leader",6,"短报",[],4,essential).complete)
	m.deliver("leader","extra","待查资料",7)
	assert(m.brief("leader",8,"展开",["layout","extra"],60,essential).text.contains("站台"))
	assert(m.latest("leader","extra",8).is_empty() and m.latest("leader","past",8).value=="紧张")
	print("记四 budget=19 ",first.text," / budget=4 incomplete, unread material excluded")

func setup(choice: String, order := "ask"):
	var config := D.options()
	config.priority = "list"
	var g = Battle.observation(Parts.new(),config)
	g.watch.work.choice = choice
	g.start(0)
	g.pump(g.session.run,2500000)
	assert(g.order(order))
	g.pump(g.session.run,3500000)
	assert(g.watch.work.state.active.is_empty() and g.watch.work.state.requests.size()==1)
	assert(g.watch.work.state.checked==3)
	return g

func question() -> void:
	for mode in ["recall","read","look"]:
		var g = setup(mode)
		g.pump(g.session.run,4050000)
		assert(g.order("move") and g.order("open"))
		g.pump(g.session.run,20*S)
		var row: Dictionary = g.review(5*S).audit.people.platform
		var answer: Dictionary = row.attempts.back()
		var arrived: Array = g.commander().reports.filter(func(e): return e.text==answer.text)
		assert(not arrived.is_empty() and arrived.front().at==answer.at+S)
		if mode=="recall":
			assert(answer.text.contains("没有门况依据"))
		elif mode=="read":
			assert(answer.text==D.NOTICE and arrived.front().seen==-S)
		else:
			assert(answer.text.contains("开") and arrived.front().seen==4300000)
		assert(g.review(5*S).facts.door.open)
		print("记二 ",mode," ",answer.text," seen=",arrived.front().seen," inbox=",arrived.front().at," list=",g.watch.work.state.finished)
	var called = setup("recall","verify")
	called.pump(called.session.run,5*S)
	assert(called.watch.work.state.promise)
	var failed = setup("read")
	var w = failed.session.world
	w.commit(w.run,w.now,"test","mute",{"radio":{"send":false}})
	failed.pump(failed.session.run,20*S)
	assert(not failed.watch.memory.review("platform",5*S).attempts.back().sent)
	assert(not str(failed.commander()).contains("旧通告"))
	print("记二 pending commitment preserved, no receipt after transmitter failure")

func interruption() -> void:
	var g = setup("read")
	g.pump(g.session.run,4150000)
	g.watch.work.set_access(4150000,false)
	g.pump(g.session.run,5*S)
	assert(not g.watch.memory.latest("platform","heading",5*S).is_empty())
	assert(g.watch.memory.latest("platform","notice",5*S).is_empty())
	g.watch.work.set_access(5*S,true)
	assert(g.order("ask"))
	g.pump(g.session.run,6800000)
	assert(g.watch.memory.latest("platform","notice",6800000).is_empty())
	g.pump(g.session.run,6850000)
	assert(g.watch.memory.latest("platform","notice",6850000).value==D.NOTICE)
	print("记二 access lost after 650ms, resumed 850ms, no early original")
