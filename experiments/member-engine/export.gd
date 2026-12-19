extends SceneTree
# Run in a disposable copy of game/. No model is given review(), the world or the results.
const Battle = preload("res://station/battle.gd")
const Parts = preload("res://assembly.gd")
const D = Battle.Deployment
const S = D.S

func visible(m, who, at):
	var out := {}
	for e in m.review(who,at).entries:
		var b = m.brief(who,at,"取一个本人片段",[e.field],68)
		var item = m.latest(who,e.field,at)
		if b.complete and not b.text.is_empty():
			out[e.field] = {"quote":b.text,"seen":item.seen,"processed":item.processed,
				"kind":item.kind,"id":item.id}
	return out

func trial(priority, order, issued, mode, allowed, hidden=false):
	var config = D.options()
	config.priority = priority
	var initial = D.initial(config)
	if hidden:
		initial.erase("manual")
		initial.supply["fault"] = "unseen"
	var g = Battle.new(Parts.new(),initial,"",config)
	g.watch.work.choice = mode
	g.start(0)
	var run = g.session.run
	g.pump(run,issued)
	if not allowed:
		g.watch.work.set_access(issued,false)
	assert(g.order(order))
	var at = issued + S
	g.pump(run,at)
	var m = g.watch.memory
	var w = g.watch.work.state
	assert(w.requests.size()==1 and w.active.is_empty())
	var before = {"at":at,"checked":w.checked,"allowed":w.allowed,"promise":w.promise,
		"cards":visible(m,"platform",at)}
	var mark = m.review("platform",at).attempts.size()
	g.pump(run,at+1600000)
	return {"input":before,"result":{"pending":w.promise,"checked":w.checked,
		"attempts":m.review("platform",at+1600000).attempts.slice(mark),
		"history":w.history.filter(func(e): return e.at>at)}}

func probes():
	var m = Parts.new().memory(["a","b"])
	m.remember("a",{"id":"first","seen":1,"field":"aid","kind":"口述","value":"担架已到"},2)
	m.remember("a",{"id":"echo","origin":"first","seen":1,"field":"aid","kind":"转述","value":"担架已到"},3)
	m.remember("a",{"id":"ind","seen":3,"field":"aid","kind":"目击","value":"尚未见到担架"},4)
	m.remember("b",{"id":"private","seen":1,"field":"door","kind":"目击","value":"他人私有"},2)
	m.deliver("a","secret","未读",3)
	assert(not m.read_source("a","secret",{"field":"mail","seen":1,"value":"未授权"},4,false))
	m.brief("a",5,"复核",["aid"],68)
	var draft = m.review("a",5).briefs.back()
	var count = m.accounts("a","aid",5).size()
	m.remember("a",{"id":"fix","corrects":"first","seen":5,"field":"aid","kind":"更正","value":"到的是空车"},7)
	var small = m.brief("a",7,"复核",[],1,["aid"])
	var out = {"independent":count,"other_excluded":m.latest("a","door",7).is_empty(),
		"unread_excluded":m.latest("a","mail",7).is_empty(),"pre":m.current("a",draft,6),
		"expired":not m.current("a",draft,7),"budget_blocked":not small.complete,
		"origins":m.accounts("a","aid",7).map(func(e):return e.origin)}
	m.recall("a","aid",8,"forgot")
	out.forgot_excluded = not visible(m,"a",8).has("aid")
	return out

func _initialize():
	var trials = {}
	for p in ["watch","list"]:
		for order in ["verify","ask"]:
			for issued in [2500000,5500000]:
				for allowed in [true,false]:
					if not allowed and (p=="watch" or issued>3000000):
						continue
					var key = "%s-%s-%d-%d"%[p,order,issued/1000000,int(allowed)]
					var entry = {"outputs":{}}
					for mode in ["recall","read","look","auto"]:
						if not allowed and mode=="read":
							continue
						var branch = trial(p,order,issued,mode,allowed)
						assert(entry.get("input",branch.input)==branch.input)
						entry.input = branch.input
						entry.outputs[mode] = branch.result
					assert(trial(p,order,issued,"auto",allowed,true).input==entry.input)
					trials[key] = entry
	var views = {}
	for screen in [true,false]:
		var config = D.options()
		config.screen = screen
		var g = Battle.observation(Parts.new(),config)
		g.start(0)
		g.pump(g.session.run,3*S)
		for who in ["room","platform","west"]:
			views[who+"-"+str(int(screen))] = visible(g.watch.memory,who,3*S)
	print("EXPORT ",JSON.stringify({"trials":trials,"views":views,"probes":probes()}))
	quit()
