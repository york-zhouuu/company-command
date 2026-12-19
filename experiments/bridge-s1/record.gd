extends SceneTree
# Runs inside a disposable snapshot. No player map, world table or referee
# data is passed to the choice function. Contact.scan invokes it before exchange.
const Game = preload("res://bridges/battle.gd")
const Parts = preload("res://assembly.gd")
const F = Game.Field
var actor = "林川"
var frames = []
var keys = {}

func sample(who, at, candidates, u, m, selected):
	if who != actor:
		return
	var senses = {}
	for e in candidates:
		senses[e.field] = {"id":e.id,"value":e.value,"seen":e.seen,"processed":e.processed,"position":[e.position.x,e.position.y]}
	assert((senses.is_empty() and selected=="") or senses.has(selected))
	var sound = m.latest(who,"sound",at)
	var heard = {} if sound.is_empty() else {"id":sound.id,"value":sound.value,"seen":sound.seen,"processed":sound.processed}
	var evidence = []
	# Consult only the fields that have been processed by this person.
	# The observer only asks for the current brief, not their old ledger.
	for e in m.review(who,at).entries:
		keys[e.field] = true
	for key in keys:
		var b = m.brief(who,at,"现场个人判断",[key],128)
		var item = m.latest(who,key,at)
		if b.complete and not b.text.is_empty():
			evidence.append([item.id,item.seen,item.processed,item.kind,key,b.text])
	frames.append({"at":at,"choices":senses,"heard":heard,"order":senses.keys(),
		"current":u.target,"ready":u.ready,"pos":[u.p.x,u.p.y],"rule":selected,"brief":evidence})

func _initialize():
	var opts=JSON.parse_string(FileAccess.get_file_as_string("res://runs.json"))
	var out=FileAccess.open("res://out.jsonl",FileAccess.WRITE)
	for trial in opts:
		actor=trial.actor
		frames=[]
		keys={}
		var g = Game.new(Parts.new(),int(trial.watch),int(trial.main))
		if trial.tap:
			g.intel.set("recorder",sample)
		var s = g.session
		assert(s.begin(0))
		if trial.send>=0:
			g.pump(s.run,int(trial.send))
			assert(g.dispatch(int(trial.lane)))
		g.pump(s.run,F.END)
		var result = g.review(F.END).result
		# Only the separate after-action record receives events and losses.
		var view = g.intel.memory.review(actor,F.END)
		var entries = []
		for e in view.entries:
			entries.append([e.id,e.seen,e.processed,e.kind,e.field,e.value])
		out.store_line(JSON.stringify({"config":trial,"entries":entries,"frames":frames,
			"events":g.events,"result":result,"line":F.LINE,"step":F.STEP,"end":F.END}))
	out.close()
	print("RECORDED ",opts.size())
	quit()
