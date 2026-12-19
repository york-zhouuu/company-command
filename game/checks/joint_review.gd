extends "res://checks/combat_trial.gd"
## Play the joint drill with one player order. No injected damage or outcomes.
## Collect the complete outcome before comparing player and participant records.

class Alternative extends "res://assembly.gd":
	func clock(run:String):
		return preload("res://checks/fixtures/reference_clock.gd").new(run)

func play(label:String, changes:Dictionary={}, issued:=5000000, switch_clock:=false, ports:Dictionary={},assembly=Parts.new()) -> Dictionary:
	samples.clear()
	assembly.decision_ports=ports
	var g=start(Drills.JOINT,changes,assembly)
	step(g,issued)
	var available:Array=g.situation(issued).reports.duplicate(true)
	assert(g.entrust())
	if switch_clock:
		# A command review waits behind a member's answer. Neither may
		# advance during the pause, including when switching clocks.
		step(g,7654321)
		var prior=g.session
		prior.pause(prior.run)
		var snapshot:Dictionary=g.save()
		var parts=Parts.new() if assembly is Alternative else Alternative.new()
		parts.decision_ports=ports
		parts.on_choice=assembly.on_choice
		g=Battle.load_game(parts,bytes_to_var(var_to_bytes(snapshot)),0)
		assert(g!=null)
		g.pump(g.session.run,30000000)
		assert(g.save()==snapshot)
		g.session.resume(g.session.run,30000000)
		g.pump(prior.run,60000000)
		assert(g.session.clock.now==7654321)
		for at in [8199999,8200000,11123456,12123456]:
			var device:int=30000000+at-7654321
			g.pump(g.session.run,device)
			g.pump(g.session.run,device)
			assert(g.session.clock.now==at)
			if at in [8199999,8200000]:
				assert(g.roles.destinations.has(Field.RESERVE.front())==(at==8200000))
		# Switch back during a crossing, with the second actor approaching.
		g=recover(g,assembly)
		step(g,END)
	else:
		step(g,END)
	var v:Dictionary=g.review(END)
	var calls:Array=g.roles.decisions.log.filter(func(e):return e.kind in ["command","order","route"])
	var crossings:=[]
	var world=g.session.world
	var last:={}
	for change in world.history("move"):
		for who in change.write:
			var update:Dictionary=change.write[who]
			if who not in Field.BLUE and update.has("p") and update.p.x<=Field.LINE and not last.has(who):
				crossings.append({"who":who,"at":change.at})
				last[who]=true
	var damages:Array=world.history("passage_damage").map(func(e):return {"at":e.at,"shot":e.detail.shot})
	var options:=[]
	for request in samples:
		options.append({"at":request.at,"who":request.who,"kind":request.kind,
			"confirmed":request.get("confirmed",[]),"awaiting":request.get("awaiting",""),
			"options":request.options.map(func(o):return o.id),"fields":request.material.fields.keys()})
	var deaths:=[0,0]
	var exchanges:Array=g.events
	for loss in v.losses:
		var side:=int(loss.id not in Field.BLUE)
		var volley:Array=exchanges.filter(func(e):return e.at==loss.at).front().shots
		var shooters:Array=volley.filter(func(s):return s.to==loss.id).map(func(s):return s.by)
		assert(shooters==loss.by and not shooters.is_empty())
		assert(world.read(loss.id,["hp"],loss.at).hp==loss.hp)
		if loss.hp==0: deaths[side]+=1
	assert(deaths.min()>0 and deaths==v.result.down)
	assert(crossings.is_empty()==v.result.held)
	var summary:={"switched":switch_clock,"issued":issued,"changes":changes,"before_order":available,"crossings":crossings,
		"damage":damages,"choices":calls,"terms":g.radio.roster.terms,"confirmed":g.book.duties.confirmed,
		"arrived":g.book.duties.achievements,"options":options,
		"legs":g.communications(END).filter(func(e):return e.kind in ["assignment","acknowledge","mission","appointment"])}
	return record(g,label,summary)

func _initialize():
	var initial:=Drills.configure(Channels.setup(0),Drills.JOINT)
	var base:=play("joint")
	var intact:Dictionary=initial.approach.duplicate(true)
	intact.fragile=false
	var open:=play("intact",{"approach":intact})
	assert(open.detail.damage.is_empty() and not base.detail.damage.is_empty())
	assert(open.detail.before_order==base.detail.before_order)
	var pools:Dictionary=initial.pools.duplicate(true)
	pools.limits.reason=2
	var parallel:=play("two slots",{"pools":pools})
	assert(parallel.detail.choices.any(func(e):return e.kind=="command" and e.requested==7500000 and e.waited==0))
	assert(base.detail.choices.any(func(e):return e.kind=="command" and e.requested==7500000 and e.waited>0))
	var command:Dictionary=initial.command.duplicate(true)
	command.deputies=[]
	var vacant:=play("vacant",{"command":command})
	assert(vacant.detail.terms.back().who=="" and vacant.losses==base.losses)
	command=initial.command.duplicate(true)
	command.grant.reverse()
	var reversed:=play("same grant reversed",{"command":command})
	print("same authority, first choices ",base.detail.choices.front().choice," / ",reversed.detail.choices.front().choice)
	var links:Dictionary=initial.links.duplicate(true)
	links[Field.RESERVE.front()]["return"]=true
	var received:=play("ack enabled",{"links":links})
	assert(received.detail.confirmed.front().at==7600000)
	assert(received.detail.choices.any(func(e):return e.kind=="command" and e.requested==7500000 and e.status=="stale"))
	assert(not ("advance" in phases(received,Field.RESERVE.back())))
	var reloaded:=play("ack enabled reload",{"links":links},5000000,true)
	assert(received.actions==reloaded.actions and received.losses==reloaded.losses)
	var earlier:Dictionary=links.duplicate(true)
	earlier[Field.RESERVE.front()].return_delay=600000
	var before:=play("ack earlier",{"links":earlier})
	assert(before.detail.confirmed.front().at==7400000)
	assert(not before.detail.choices.any(func(e):return e.kind=="command" and e.requested==7500000))
	assert(before.losses==received.losses)
	var later:Dictionary=links.duplicate(true)
	later[Field.RESERVE.front()].return_delay=1500000
	var after:=play("ack after dispatch",{"links":later})
	assert(after.detail.confirmed.front().at==8300000 and after.losses==base.losses)
	var delayed=func(packet):
		var req:Dictionary=packet.request
		if req.who!=Field.POST[1]: return {"choice":"wait"}
		if req.review: return {"choice":"assign/"+Field.RESERVE.back(),"delay":500000}
		return {"choice":"assign/"+Field.RESERVE.front()}
	var in_flight:=play("ack during compute",{"links":links,"pools":pools},5000000,false,{"command":delayed})
	assert(in_flight.detail.choices.any(func(e):return e.kind=="command" and e.at==8000000 and e.status=="stale"))
	assert(not ("advance" in phases(in_flight,Field.RESERVE.back())))
	# A deliberate follow-up still belongs to the officer, even with a reply.
	var scheduled=func(packet):
		var req:Dictionary=packet.request
		if req.review:
			assert(req.confirmed==[Field.RESERVE.front()])
			return {"choice":"assign/"+Field.RESERVE.back()}
		if req.who==Field.POST[1]: return {"choice":"assign/"+Field.RESERVE.front(),"review_after":3000000}
		return {"choice":"wait"}
	var explicit:=play("officer reminder",{"links":links},5000000,false,{"command":scheduled})
	assert(explicit.actions.any(func(e):return e.phase=="dispatch" and e.at==8800000 and e.to==Field.RESERVE.back()))
	play("early",{},1700000)
	var restored:=play("switch clock while queued",{},5000000,true)
	var reverse:=play("alternative from start",{},5000000,true,{},Alternative.new())
	for replay in [restored,reverse]:
		for key in ["actions","orders","outcome","losses","reports"]:
			assert(replay[key]==base[key])
		for key in ["before_order","damage","choices","confirmed","arrived","terms","legs","crossings","options"]:
			assert(replay.detail[key]==base.detail[key])
	print("PASS joint battle evidence and clock continuity")
	quit()
