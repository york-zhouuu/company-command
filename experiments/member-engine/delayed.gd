extends SceneTree
# Fresh game for each return. A test harness for a future C3/X3 boundary.
const Battle = preload("res://station/battle.gd")
const Parts = preload("res://assembly.gd")
const Progress = preload("res://core/progress.gd")
const D = Battle.Deployment
const S = D.S

func replay(key, pick, duration, wait):
	var args = key.split("-")
	var config = D.options()
	config.priority = args[0]
	var g = Battle.observation(Parts.new(),config)
	var issued = args[2].to_int()*S + S/2
	var at = issued + S
	g.start(0)
	var run = g.session.run
	g.pump(run,issued)
	if args[3]=="0":
		g.watch.work.set_access(issued,false)
	assert(g.order(args[1]))
	g.pump(run,at)
	var work = g.watch.work
	var m = g.watch.memory
	var request = work.state.requests.pop_front()
	assert(request!=null and work.state.active.is_empty())
	# Hold this request while other observation and roster work continue.
	work.choice = "recall"
	var fields = ["request","commitment","door","sound","list","halt","layout","task"]
	m.brief("platform",at,"本次选择",fields,256)
	var draft = m.review("platform",at).briefs.back()
	var jobs = Progress.new(run)
	jobs.request("attempt",at,{"owner":"platform"})
	assert(jobs.start_work("attempt",at+wait))
	assert(not jobs.returned("past-run","attempt",at+wait,duration,pick))
	assert(jobs.returned(run,"attempt",at+wait,duration,pick))
	var due = at+duration+wait
	assert(jobs.take_through(due-1).is_empty())
	g.pump(run,due)
	var result = jobs.take_through(due)[0]
	assert(result.waited==wait and result.compute==duration and jobs.take_through(due).is_empty())
	var valid = m.current("platform",draft,due)
	for field in fields:
		# Includes the change "no previous entry -> first observation".
		if draft.fields.get(field,"")!=m.latest("platform",field,due).get("id",""):
			valid = false
	if not work.state.allowed and pick=="read":
		valid = false
	var mark = m.review("platform",due).attempts.size()
	work.state.requests.append(request)
	work.choice = result.answer if valid else "auto"
	g.pump(run,due+2*S)
	var replies = m.review("platform",due+2*S).attempts.slice(mark)
	var times = []
	for reply in replies:
		if reply.sent:
			times.append(reply.at-at)
	return {"accepted":valid,"pending":work.state.promise,"sent_us":times,
		"checked":work.state.checked,"reply":replies[0].text if replies else ""}

func _initialize():
	var file = FileAccess.open("res://choices.json",FileAccess.READ)
	var batch = JSON.parse_string(file.get_as_text())
	var rows = []
	for item in batch:
		rows.append(replay(item[0],item[1],int(item[2]),0))
	var changed = replay("list-verify-2-1","recall",S,2*S)
	assert(not changed.accepted and not changed.pending)
	print("RESULT ",JSON.stringify({"rows":rows,"stale":changed}))
	quit()
