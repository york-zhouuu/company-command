extends "res://checks/combat_trial.gd"
var inbox:=[]

func delayed(packet:Dictionary) -> Dictionary:
	inbox.append(packet)
	return {}

func battle(index:int,parts=Parts.new()):
	var g=start(index,{},parts)
	step(g,5000000)
	assert(g.dispatch(0))
	step(g,6800000)
	return g

func result(g,label:String) -> Dictionary:
	step(g,END)
	var choices:Array=g.roles.decisions.log.filter(func(e):return e.kind=="order")
	return record(g,label,{"choices":choices})

func _initialize():
	var parallel:=result(battle(4),"parallel")
	var serial:=result(battle(5),"serial")
	var timeout:=result(battle(6),"timeout")
	assert(parallel.detail.choices.all(func(e):return e.at==9800000 and e.waited==0))
	assert(serial.detail.choices.back().at==13800000 and serial.detail.choices.back().waited==4000000)
	assert(timeout.detail.choices.back().status=="expired")
	assert("advance" not in phases(timeout,timeout.detail.choices.back().who))
	var restored:=result(recover(battle(5)),"queue saved")
	assert(restored.actions==serial.actions and restored.losses==serial.losses)
	var parts=Parts.new()
	parts.decision_ports.order=delayed
	var g=battle(4,parts)
	assert(inbox.size()==2)
	var run:String=g.session.run
	g.session.pause(run)
	for p in inbox:
		assert(p.request.at==5800000 and not p.request.has("world"))
		assert(g.roles.decisions.answer(run,p.key,p.attempt,6800000,4000000,"go"))
		assert(not g.roles.decisions.answer(run,p.key,p.attempt,6800000,0,"wait"))
	var frozen=g.save()
	g.pump(run,68000000)
	assert(g.save()==frozen)
	g=Battle.load_game(parts,frozen,0)
	g.session.resume(g.session.run,6800000)
	step(g,9799999)
	assert(g.roles.destinations.is_empty())
	step(g,9800000)
	assert(g.roles.destinations.size()==2)
	var cached:=result(g,"paused backend")
	assert(cached.losses==parallel.losses and cached.actions==parallel.actions)
	inbox.clear()
	g=battle(5,parts)
	assert(inbox.size()==1)
	var old:Dictionary=inbox[0]
	g=recover(g,parts)
	step(g,7000000)
	assert(inbox.size()==2)
	assert(not g.roles.decisions.answer(old.run,old.key,old.attempt,7000000,0,"go"))
	var fresh:Dictionary=inbox.back()
	assert(g.roles.decisions.fail(fresh.run,fresh.key,fresh.attempt,7000000))
	step(g,7300000)
	assert(inbox.size()==3)
	var b:Dictionary=inbox.back()
	assert(g.roles.decisions.answer(b.run,b.key,b.attempt,7300000,0,"go"))
	var failed:=result(g,"unavailable, next proceeds")
	assert(failed.detail.choices.front().status=="unavailable" and failed.detail.choices.back().status=="approved")
	var cancel=battle(4)
	assert(cancel.dispatch(-1))
	var withdrawn:=result(cancel,"cancel in flight")
	assert(withdrawn.detail.choices.all(func(e):return e.status=="reconsider"))
	assert(cancel.roles.destinations.is_empty())
	var abandoned:=result(battle(6,parts),"no callback")
	assert(abandoned.detail.choices.all(func(e):return e.status=="expired"))
	print("PASS compute, wait, stale, reissue, paused callback and timeout")
	quit()
