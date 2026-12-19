extends RefCounted
## Playable station engagement. UI commands are timed intentions. Every
## physical change enters E2; command view is built only from known records.
const Session = preload("res://core/session.gd")
const Progress = preload("res://core/progress.gd")
const Site = preload("res://station/site.gd")
const Motion = preload("res://station/motion.gd")
const Gates = preload("res://station/gates.gd")
const Reports = preload("res://station/reports.gd")
const Watch = preload("res://observation/watch.gd")
const Deployment = preload("res://observation/deployment.gd")
const ORDERS = {"dispatch":"一班前往接应点", "close":"关闭防护门", "open":"开启防护门", "move":"通信车移至北侧",
	"ask":"你确定吗？","verify":"请核实当前门况并回复。"}
var watch
var session
var reports
var _actions
var _external
var _log: Array = []
var _orders: Array = []
var _walking := false
var _driving := false

func _init(parts, initial: Dictionary = Site.initial(), original: String = "", plan: Dictionary = {}) -> void:
	session = Session.new(parts, initial, original)
	if not plan.is_empty():
		watch = Watch.new(parts,session.run,plan)
	reports = Reports.new(session.run,watch == null)
	_actions = Progress.new(session.run)
	_external = Progress.new(session.run)

static func observation(parts, plan: Dictionary):
	return new(parts,Deployment.initial(plan),"",plan)

func start(device: int) -> void:
	if session.begin(device):
		order("dispatch")
		_external.request("estimate",0,{"from":"参谋","input":reports.route()},1)
		_external.start_work("estimate",0,1)

func cache_estimate(instance: String, duration: int) -> bool:
	# Explicit latency probe, no AI or hidden-world query.
	var distance: int = Site.EXIT_X - Site.START.x
	return _external.returned(instance,"estimate",session.clock.now,duration,
		"按简报路线，畅通时约 %.1f 秒抵达。" % (distance / 60.0),1)

func needs_estimate() -> bool:
	return _external.computing("estimate")

func order(code: String) -> bool:
	if session.phase != "running" or not ORDERS.has(code):
		return false
	var id := "order/%d" % _orders.size()
	var now: int = session.clock.now
	if code in ["ask","verify"]:
		if watch == null:
			return false
		reports.ask(id,now,{"to":"platform","issued":now,"key":id,
			"text":ORDERS[code],"required":code=="verify"})
		_orders.append({"at":now,"code":code})
		return true
	_orders.append({"at":now,"code":code})
	_actions.schedule(id,now,250000,{"code":code})
	return true

func pump(instance: String, device: int) -> void:
	session.advance(instance,device,_consume,Site.FINISH)

func _act(action: Dictionary) -> void:
	var w = session.world
	match action.data.code:
		"dispatch":
			_walking = true
		"move":
			_driving = true
		"open","close":
			Gates.operate(w,"door",action.data.code=="open",action.key)

func _consume(start_at: int, end_at: int) -> void:
	# Anchor steps to game time, never to the number of process callbacks.
	@warning_ignore("integer_division")
	var first := (start_at / Site.STEP + 1) * Site.STEP
	var w = session.world
	for t in range(first,end_at+1,Site.STEP):
		w.advance(session.run,t)
		Gates.update(w,"door")
		if watch != null:
			Deployment.restore_power(w)
		for action in _actions.take_through(t):
			_act(action)
		if _driving:
			Motion.move_truck(w)
		Motion.flight(w)
		if _walking:
			Motion.passage(w,["walk"])
		if watch == null:
			reports.check_in(w,_walking)
			reports.deliver(w)
		else:
			var cues := Deployment.signal_light(w) if watch.config.get("lamp",false) else []
			watch.step(w,reports,_walking,cues)
			watch.accept(reports.deliver(w))
		for reply in _external.take_through(t):
			_log.append({"at":t,"from":"估时样例","text":reply.answer})

func commander(at: int = -1) -> Dictionary:
	var time: int = session.clock.now if at < 0 else mini(at,session.clock.now)
	var messages: Array = reports.inbox(time)
	for e in _log:
		if e.at <= time:
			messages.append(e.duplicate(true))
	messages.sort_custom(func(a,b): return a.at < b.at)
	var known := {"team":Site.START, "truck":Vector2i(600,162), "seen":0}
	for e in messages:
		if e.has("x") and e.seen >= known.seen:
			known.team = Vector2i(e.x,e.y)
			known.seen = e.seen
		var field: String = e.get("field","")
		if field in ["door","list"] and e.seen >= known.get(field,{}).get("seen",-1):
			known[field] = {"seen":e.seen,"text":e.text}
	var sent := []
	for item in _orders:
		if item.at <= time:
			sent.append(item.duplicate(true))
	var view := {"at":time, "reports":messages, "known":known, "orders":sent}
	if watch != null:
		view.plan = watch.config.duplicate(true)
	return view

# Historical record only. Never advance a clock, call inference or re-judge.
func review(at: int) -> Dictionary:
	if session.phase != "finished":
		return {}
	var w = session.world
	var t := clampi(at,0,session.clock.now)
	var data := commander(t)
	var facts := {}
	for id in ["team","round","truck"]:
		facts[id] = w.read(id,["x","y","state","blocked"],t)
	facts.door = w.read("door",["open","jam"],t)
	facts.radio = w.read("radio",["send","receive"],t)
	data.facts = facts
	var events := []
	for entry in w.history():
		if entry.at <= t and entry.detail.has("text"):
			events.append({"at":entry.at,"text":entry.detail.text,"source":entry.source})
	data.events = events
	if watch != null:
		data.audit = watch.review(t)
	return data

func save() -> Dictionary:
	if session.phase not in ["running","paused"] or session.world.now != session.clock.now:
		return {}
	var snapshot := {"format":1, "battle":session.battle, "clock":session.clock.save(),
		"world":session.world.save(), "reports":reports.save(), "actions":_actions.save(),
		"external":_external.save(), "log":_log.duplicate(true), "orders":_orders.duplicate(true),
		"walking":_walking,"driving":_driving}
	if watch != null:
		snapshot.format = 2
		snapshot.watch = watch.save()
	return snapshot

static func load_game(parts, data: Dictionary, device: int):
	if data.get("format") not in [1,2] or not data.has_all(["battle","clock","world","reports",
			"actions","external","log","orders","walking","driving"]):
		return null
	if not data.world.has("initial") or not data.clock.has("now") or data.world.get("now") != data.clock.now:
		return null
	var plan: Dictionary = data.get("watch",{}).get("config",{})
	if data.format==2 and not plan.has_all(Deployment.options().keys()):
		return null
	if (data.format==2) != data.world.initial.has("platform") or (data.format==1 and not plan.is_empty()):
		return null
	var next = new(parts,data.world.initial,data.battle,plan)
	if not next.session.world.recover(data.world) or not next.reports.restore(data.reports):
		return null
	if next.watch != null and not next.watch.restore(data.watch,data.clock.now):
		return null
	next._actions.restore(data.actions)
	next._external.restore(data.external,data.clock.now)
	next._log = data.log.duplicate(true)
	next._orders = data.orders.duplicate(true)
	next._walking = data.walking
	next._driving = data.driving
	if not next.session.restore_clock(data.clock,device):
		return null
	if next.session.phase=="running":
		next.resume_work()
	return next

func resume_work() -> void:
	_external.start_work("estimate",session.clock.now,1)
