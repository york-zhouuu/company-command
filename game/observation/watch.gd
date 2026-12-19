extends RefCounted
## Station adapter. The two domain modules never see a radio or a session.
const D = preload("res://observation/deployment.gd")
const Cues = preload("res://observation/cues.gd")
const Assignment = preload("res://observation/assignment.gd")
var config: Dictionary
var roster := D.crew()
var perception
var memory
var work = Assignment.new()
var previous := {"open":true, "blocked":false, "route":""}
var timeline := []
var _run: String
var _seq := 0
var _pending := []
var _last := -1

func _init(parts, run: String, setup: Dictionary) -> void:
	config = setup.duplicate(true)
	_run = run
	perception = parts.perception(run,roster.keys())
	perception.attention.forced = config.interrupt
	memory = parts.memory(roster.keys()+["commander"])
	memory.association="alternative"
	memory.expression=preload("res://observation/retention.gd").describe
	for id in roster:
		memory.remember(id,{"id":"duty","field":"task","value":roster[id].job,
			"kind":"任务","seen":0},0)
	memory.deliver("platform","notice","站务旧通告",0)

func accept(messages: Array) -> void:
	for message in messages:
		if message.has("to"):
			if message.to in roster and "query" in roster[message.to].accepts:
				work.received(message,memory)
		elif message.has("field"):
			memory.remember("commander",{"id":message.key,"seen":message.seen,
				"arrived":message.at,"field":message.field,"kind":"转述","origin":message.origin,
				"value":message.text,"speaker":message.from},message.at)

func _receive(who: String, piece: Dictionary) -> bool:
	if not memory.receive(who,piece):
		return false
	if piece.field == "route":
		previous.route = piece.value
	_pending.append({"who":who,"field":piece.field,"at":piece.seen})
	return true

func _report(world, radio, who: String, field: String, reason: String, mode := "clear") -> void:
	var at: int = world.now
	var source: Dictionary = memory.latest(who,field,at)
	if source.is_empty():
		return
	var recalled: Dictionary = memory.recall(who,field,at,mode)
	var text: String = recalled.value
	if text.is_empty():
		text = "暂时想不起来"
	elif mode != "clear" or reason == "凭印象":
		text = "印象中 · "+text
	_seq += 1
	var key := "witness/%d" % _seq
	var msg := {"key":key,"from":D.NAMES[who]+" · "+recalled.kind,"text":text,
		"seen":recalled.seen,"field":field,"origin":source.origin}
	if field == "route":
		msg.x = source.position.x
		msg.y = source.position.y
	var sent: bool = radio.submit(world,key,msg)
	memory.attempt(who,at,recalled,text,sent,reason)

func _reply(world, radio, action: String) -> void:
	var now: int = world.now
	var who := "platform"
	var seen: Dictionary = memory.latest(who,"door",now)
	if action == "look" and seen.get("seen",-1)==now:
		work.state.promise = false
		work.state.erase("retried")
		work.event(now,"已复看门况")
		memory.remember(who,{"id":"confirmed/%d"%now,"field":"commitment",
			"value":"已核实当时门况","kind":"责任","seen":now},now)
		_report(world,radio,who,"door","现场复核")
	elif action == "read":
		_report(world,radio,who,"notice","查阅原件")
	else:
		var field := "door" if not seen.is_empty() else "sound"
		if memory.latest(who,field,now).is_empty():
			field = "unsure"
			memory.remember(who,{"id":"unknown/%d"%now,"field":field,
				"value":"没有门况依据","kind":"自述","seen":now},now)
		_report(world,radio,who,field,"凭印象",work.retention)
	if work.state.promise:
		work.event(now,"核实门况的责任仍在")

func _publish(world, radio, task: Dictionary) -> void:
	var now: int = world.now
	var changed := {}
	for event in _pending:
		var who: String = event.who
		var field: String = event.field
		changed.get_or_add(who,[]).push_front(field)
		match field:
			"door":
				if not task.review and (now > D.Site.STEP or not previous.open):
					_report(world,radio,who,field,"入口观察约定")
			"route","lamp":
				_report(world,radio,who,field,"进度约定")
			"sound":
				if memory.latest(who,"door",now).get("seen",-1) != now:
					_report(world,radio,who,field,"动静约定")
			"list":
				if work.state.checked in [1,3,D.CHECKLIST.size()]:
					_report(world,radio,who,field,"名单约定")
	_pending.clear()
	if not task.reply.is_empty():
		_reply(world,radio,task.reply)
		changed.get_or_add("platform",[]).append_array(["request","notice","unsure"])
	for who in changed:
		var required := ["task"]
		if who=="platform" and work.state.promise:
			required.append("commitment")
		memory.brief(who,now,"输入预览",changed[who]+["door","sound","layout"],68,required)

func step(world, radio, dispatched: bool, extra: Array = []) -> void:
	var at: int = world.now
	if at <= _last or world.run != _run:
		return
	var query := func(t): return D.scene(world,t)
	var frame: Dictionary = perception.align(world.run,at,D.scene(world,at),query)
	if frame.is_empty():
		return
	_last = at
	var task: Dictionary = work.advance(at,config.priority,memory,"platform",perception.interrupted("platform",at))
	if timeline.is_empty() or task.job != timeline.back().job:
		timeline.append({"at":at,"job":task.job})
	var public_cues := Cues.around(frame,previous,extra)
	var own := Cues.personal(frame,previous,task,dispatched)
	for who in roster:
		var current := {"look":true,"focus":0.2,"condition":roster[who].condition}
		if who=="platform":
			current.merge(task,true)
		perception.observe(who,frame,current,public_cues+own[who])
		perception.handover(who,_receive)
	_publish(world,radio,task)
	previous.open = frame.open
	previous.blocked = frame.team.blocked

func review(at: int) -> Dictionary:
	var rows := {}
	for who in roster:
		var row: Dictionary = perception.review(who,at)
		row.merge(memory.review(who,at))
		row.post = roster[who].post
		rows[who] = row
	var duties := timeline.filter(func(t): return t.at<=at)
	return {"people":rows,"duty":"" if duties.is_empty() else duties.back().job,
		"work":work.state.history.filter(func(x): return x.at <= at).duplicate(true),
		"finished":work.state.finished if work.state.finished <= at else -1}

func save() -> Dictionary:
	return {"config":config,"people":roster,"time":_last,"previous":previous,"seq":_seq,
		"senses":perception.save(),"knowledge":memory.save(),"timeline":timeline,
		"work":work.state,"choice":work.choice,"retention":work.retention}.duplicate(true)

func restore(data: Dictionary, at: int) -> bool:
	if not data.has_all(["config","people","time","previous","seq","senses","knowledge","timeline",
			"work","choice","retention"]) or not data.people.has_all(D.PEOPLE):
		return false
	if data.time > at or (at >= D.Site.STEP and at-data.time >= D.Site.STEP):
		return false
	if not perception.restore(data.senses,at) or not memory.restore(data.knowledge,at) or not work.restore(data.work):
		return false
	for id in roster:
		if data.senses[id].last != data.time:
			return false
	roster = data.people.duplicate(true)
	previous = data.previous.duplicate(true)
	timeline = data.timeline.duplicate(true)
	work.choice = data.choice
	work.retention = data.retention
	_last = data.time
	_seq = data.seq
	return true
