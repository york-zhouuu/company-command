extends SceneTree
const Assembly = preload("res://assembly.gd")
const Session = preload("res://core/session.gd")
const Progress = preload("res://core/progress.gd")
const S = 1000000
var deliveries := []
var consumers := []

func accept_span(_from: int, to: int) -> void:
	for owner in consumers:
		deliveries.append_array(owner.take_through(to))
	deliveries.sort_custom(func(a,b): return a.due < b.due)

func _initialize() -> void:
	call_deferred("exercise")

func exercise() -> void:
	var parts = Assembly.new()
	var s = Session.new(parts, {})
	var mail = Progress.new(s.run)
	var job = Progress.new(s.run)
	var action = Progress.new(s.run)
	consumers = [mail, job, action]
	s.begin(0)
	mail.schedule("report",0,3*S,{"text":"到站"})
	job.request("judgment",0,{"owner":"leader"},1)
	assert(job.start_work("judgment",0,1))
	action.schedule("walk",0,6*S,{})
	s.advance(s.run, S, accept_span)
	s.pause(s.run)
	# External result fixture, delivered by the event loop, not an AI decision.
	job.returned.call_deferred(s.run, "judgment", s.clock.now, 4*S, "answer",1)
	await process_frame
	s.advance(s.run, 31*S, accept_span)
	assert(deliveries.is_empty())
	var resumed = Session.new(parts, {}, s.battle)
	assert(resumed.restore_clock(s.clock.save(), 800*S))
	for i in consumers.size():
		var saved = consumers[i].save()
		consumers[i] = Progress.new(resumed.run)
		consumers[i].restore(saved)
	assert(consumers[0].left("report", resumed.clock.now) == 2*S)
	assert(consumers[1].left("judgment", resumed.clock.now) == 3*S)
	assert(consumers[2].left("walk", resumed.clock.now) == 5*S)
	assert(resumed.resume(resumed.run, 810*S))
	resumed.advance(resumed.run, 812*S-1, accept_span)
	assert(deliveries.is_empty())
	resumed.advance(resumed.run, 813*S-1, accept_span)
	assert(deliveries.size() == 1 and deliveries[0].key == "report")
	resumed.advance(resumed.run, 815*S, accept_span)
	assert(deliveries.size() == 3 and deliveries[1].due == 4*S and deliveries[2].due == 6*S)
	var queued = Progress.new(resumed.run)
	queued.request("other",0,{},1)
	assert(queued.start_work("other",2*S,1))
	assert(not queued.returned(s.run,"other",3*S,S,0,1))
	assert(queued.returned(resumed.run,"other",3*S,S,0,1))
	assert(queued.take_through(3*S-1).is_empty())
	var reply = queued.take_through(3*S)[0]
	assert(reply.waited == 2*S and reply.compute == S and reply.due == 3*S)
	print("PASS paused asynchronous return, save/load: +2 report, +3 answer, +5 action / queue 2+1")
	quit()
