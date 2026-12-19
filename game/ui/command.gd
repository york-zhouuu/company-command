extends Control
const Battle = preload("res://station/battle.gd")
const Board = preload("res://ui/board.gd")
const Assembly = preload("res://assembly.gd")
const Slot = preload("res://core/slot.gd")
const Site = preload("res://station/site.gd")
var parts = Assembly.from_launch_options()
var device_time: Callable = Time.get_ticks_usec
var slot = Slot.new()
var watch_slot = Slot.new("user://station-watch-v2.save")
var page := "people"
var rows := {}
var game = Battle.new(parts)
var board
var controls := {}
var scrub := HSlider.new()
var _notice_until := 0
var _probe_run := ""
var _last := ""
var _review_at := Site.FINISH
var _last_phase := ""
var _last_draw := -1

func _ready() -> void:
	replace_view()
	_button("primary","开始接应",50,179,true)
	_button("close","关闭防护门",243,148)
	_button("open","开启防护门",401,148)
	_button("move","转移通信车",559,148)
	_button("variant","对照局  ·  门禁故障",243,250)
	_button("save","存档",787,119)
	_button("load","读档",917,119)
	_button("reset","重新部署",1048,178)
	_button("observe","观察分工    ↗",510,198)
	for pair in [["priority","优先监看入口"],["screen","甲有遮挡"],["interrupt","综合注意"],["outage","短时断电"],
			["ask","你确定吗？"],["verify","核实门况"],["people","个人经历"],["context","取用材料"],
			["scene","现场与收件"],["drop","落门时刻"],["receipt","首份门况"]]:
		_button(pair[0],pair[1],0,160)
	rows = {
		"normal":[["primary",179],["variant",250],["observe",198],["save",119],["load",119],["reset",178]],
		"live":[["primary",179],["close",148],["open",148],["move",148],["save",119],["load",119],["reset",178]],
		"setup":[["primary",174],["priority",188],["screen",150],["interrupt",164],["outage",154],["load",108],["reset",142]],
		"watch":[["primary",116],["close",130],["open",130],["move",133],["ask",123],["verify",115],["save",86],["load",86],["reset",120]],
		"review":[["primary",172],["people",150],["context",150],["scene",158],["drop",150],["receipt",150],["reset",130]]}
	scrub.position = Vector2(105,630)
	scrub.size = Vector2(1055,24)
	scrub.min_value = 0
	scrub.max_value = Site.FINISH
	scrub.step = Site.STEP
	scrub.value = Site.FINISH
	scrub.value_changed.connect(func(v): _review_at = int(v))
	add_child(scrub)
	_redraw()

func replace_view() -> void:
	if board != null:
		remove_child(board)
		board.queue_free()
	board = Board.new()
	add_child(board)
	move_child(board,0)
	board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_last_draw = -1

func _button(code: String, title: String, x: int, width: int, primary := false) -> void:
	var b := Button.new()
	b.name = code
	b.text = title
	b.position = Vector2(x,674)
	b.size = Vector2(width,49)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font",board.font)
	b.add_theme_font_size_override("font_size",17)
	for state in ["normal","hover","pressed","disabled"]:
		var style = StyleBoxFlat.new()
		var bg := Color("28404b")
		if primary:
			bg = Board.MINT
		if state == "hover":
			bg = bg.lightened(0.14)
		if state == "pressed":
			bg = bg.darkened(0.13)
		if state == "disabled":
			bg = Color("1c3039")
		style.bg_color = bg
		style.set_corner_radius_all(5)
		b.add_theme_stylebox_override(state,style)
		var key = "font_color" if state == "normal" else "font_" + state + "_color"
		b.add_theme_color_override(key,Color("809398") if state=="disabled" else (Board.INK if primary else Board.LIGHT))
	b.pressed.connect(handle.bind(code))
	add_child(b)
	controls[code] = b

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var shortcut := {KEY_SPACE:"primary", KEY_S:"save", KEY_L:"load", KEY_R:"reset",
			KEY_1:"close", KEY_2:"open", KEY_3:"move"}
		if shortcut.has(event.keycode):
			handle(shortcut[event.keycode])
			get_viewport().set_input_as_handled()

func _notify(value: String) -> void:
	board.notice = value
	_notice_until = Time.get_ticks_usec()+3000000

func _start_probe() -> void:
	var instance: String = game.session.run
	if instance == _probe_run or not game.needs_estimate():
		return
	_probe_run = instance
	var began := Time.get_ticks_usec()
	# Controlled four-second asynchronous transport example, not a model.
	await get_tree().create_timer(4.0,true,false,true).timeout
	if is_inside_tree() and game.session.run == instance and game.session.phase != "finished":
		game.cache_estimate(instance,Time.get_ticks_usec()-began)

func handle(code: String) -> void:
	var wall: int = device_time.call()
	var s = game.session
	game.pump(s.run,wall)
	var active_slot = watch_slot if game.watch != null else slot
	match code:
		"observe":
			_setup(Battle.Deployment.options())
		"priority","screen","interrupt","outage":
			if game.watch != null and s.phase=="preparing":
				var plan: Dictionary = game.watch.config.duplicate(true)
				if code=="priority":
					plan.priority = "list" if plan.priority=="watch" else "watch"
				else:
					plan[code] = not plan[code]
				_setup(plan)
		"people","context","scene":
			if s.phase=="finished":
				page = code
		"drop","receipt":
			if s.phase=="finished" and game.watch != null:
				var end: Dictionary = game.review(Site.FINISH)
				var times: Array = end.reports.filter(func(e): return e.get("field")=="door" and e.seen>=3*Site.SECOND)
				if code=="drop":
					times = end.events.filter(func(e): return e.source.begins_with("outage/"))
				if times.is_empty():
					_notify("本局没有这项记录")
				else:
					scrub.value = times.front().at
		"primary":
			match s.phase:
				"preparing":
					game.start(wall)
					_start_probe()
				"paused":
					s.resume(s.run,wall)
					game.resume_work()
					_start_probe()
				"running":
					s.pause(s.run)
				"finished":
					if game.watch != null:
						_setup(game.watch.config)
					else:
						_reset()
		"save":
			if s.phase in ["running","paused"]:
				_notify("已保存本局进度" if active_slot.store(game.save()) else "保存失败，请检查存储空间")
		"load":
			var loaded = Battle.load_game(parts,active_slot.load_data(),device_time.call())
			if loaded == null:
				_notify("没有可恢复的存档，当前对局已保留")
			else:
				game = loaded
				_last = ""
				_review_at = Site.FINISH
				scrub.value = Site.FINISH
				if game.session.phase == "running":
					# Loading and reconstructing the store takes no battle time.
					game.session.pause(game.session.run)
					game.session.resume(game.session.run,device_time.call())
					_start_probe()
				_notify("已恢复上一份完整存档" if active_slot.fallback else "已读取存档")
		"reset":
			_reset()
		"variant":
			if s.phase in ["preparing","finished"]:
				_reset()
				game = Battle.new(parts,Battle.Gates.with_supply())
				game.start(wall)
				_start_probe()
		_:
			if game.order(code):
				_notify("已下令    " + Battle.ORDERS[code])
	_redraw()

func _setup(plan: Dictionary) -> void:
	game = Battle.observation(parts,plan)
	board.notice = ""
	page = "people"
	scrub.value = Site.FINISH
	_review_at = Site.FINISH

func _reset() -> void:
	if game.session.phase=="finished":
		var facts: Dictionary = game.review(Site.FINISH).facts
		_last = "上一局    " + ("接应成功" if facts.team.x>=Site.EXIT_X else "未抵达") + "   /   " + (
			"发信正常" if facts.radio.send else "发信中断")
	game = Battle.new(parts)
	board.notice = ""
	_review_at = Site.FINISH
	scrub.value = Site.FINISH

func _process(_delta: float) -> void:
	var wall: int = device_time.call()
	game.pump(game.session.run,wall)
	var expired: bool = not board.notice.is_empty() and wall >= _notice_until
	if expired:
		board.notice = ""
	var displayed: int = _review_at if game.session.phase=="finished" else game.session.clock.now
	if expired or game.session.phase != _last_phase or displayed != _last_draw:
		_redraw()

func _redraw() -> void:
	var phase: String = game.session.phase
	_last_phase = phase
	var review := phase=="finished"
	board.phase = phase
	board.previous = _last if not _last.is_empty() else "1   关门      2   开门      3   移车        ·        估时样例仅验证异步计时，未接入模型"
	board.view = game.review(_review_at) if review else game.commander()
	_last_draw = board.view.at
	for order in board.view.orders:
		order.title = stamp_order(order)
	var watching: bool = board.view.has("plan")
	board.page = page
	var layout := "normal" if phase=="preparing" or review else "live"
	controls.primary.text = {"preparing":"开始接应","paused":"继续","running":"暂停","finished":"再试一局"}[phase]
	controls.reset.text = "重新部署"
	if watching:
		var config: Dictionary = board.view.plan
		layout = "review" if review else ("setup" if phase=="preparing" else "watch")
		controls.priority.text = "优先监看入口" if config.priority=="watch" else "优先核对名单"
		controls.screen.text = "甲有遮挡" if config.screen else "甲无遮挡"
		controls.interrupt.text = "综合注意" if not config.interrupt else "强制打断对照"
		controls.outage.text = "短时断电" if config.outage else "正常供电"
		controls.reset.text = "返回原版"
		if review:
			controls.primary.text = "调整分工"
	var active: Array = rows[layout].map(func(item): return item[0])
	for code in controls:
		controls[code].visible = code in active
	var x := 50
	@warning_ignore("integer_division")
	var gap: int = (1176-rows[layout].reduce(func(total,entry): return total+entry[1],0))/(rows[layout].size()-1)
	for item in rows[layout]:
		var b: Button = controls[item[0]]
		b.position.x = x
		b.size.x = item[1]
		b.disabled = (item[0] in ["close","open","move","ask","verify"] and phase!="running") or (item[0]=="save" and phase!="running" and phase!="paused")
		x += item[1]+gap
	scrub.visible = review
	board.queue_redraw()

func stamp_order(order: Dictionary) -> String:
	return "%.2f s     %s" % [order.at/1000000.0, Battle.ORDERS[order.code]]
