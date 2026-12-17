extends Control
const Battle = preload("res://station/battle.gd")
const Board = preload("res://ui/board.gd")
const Assembly = preload("res://assembly.gd")
const Slot = preload("res://core/slot.gd")
const Site = preload("res://station/site.gd")
var parts = Assembly.from_launch_options()
var slot = Slot.new()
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
	var wall := Time.get_ticks_usec()
	var s = game.session
	game.pump(s.run,wall)
	match code:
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
					_reset()
		"save":
			if s.phase in ["running","paused"]:
				_notify("已保存本局进度" if slot.store(game.save()) else "保存失败，请检查存储空间")
		"load":
			var loaded = Battle.load_game(parts,slot.load_data(),Time.get_ticks_usec())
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
					game.session.resume(game.session.run,Time.get_ticks_usec())
					_start_probe()
				_notify("已恢复上一份完整存档" if slot.fallback else "已读取存档")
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
	var wall := Time.get_ticks_usec()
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
	controls.primary.text = {"preparing":"开始接应","paused":"继续","running":"暂停","finished":"再试一局"}[phase]
	for code in ["close","open","move"]:
		controls[code].disabled = phase != "running"
		controls[code].visible = phase in ["running","paused"]
	controls.save.disabled = phase not in ["paused","running"]
	controls.variant.visible = phase in ["preparing","finished"]
	scrub.visible = review
	board.queue_redraw()

func stamp_order(order: Dictionary) -> String:
	return "%.2f s     %s" % [order.at/1000000.0, Battle.ORDERS[order.code]]
