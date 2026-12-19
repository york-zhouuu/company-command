extends Control
const Battle = preload("res://bridges/battle.gd")
const Board = preload("res://bridges/board.gd")
const Field = preload("res://bridges/field.gd")
const Assembly = preload("res://assembly.gd")
const Slot = preload("res://core/slot.gd")
var parts = Assembly.from_launch_options()
var game = Battle.new(parts)
var device_time: Callable = Time.get_ticks_usec
var slot = Slot.new("user://twin-bridges-v2.save")
var board = Board.new()
var controls := {}
var scrub := HSlider.new()
var _expires := 0
var _last := -1
var _score := ""
var _layout := ""
var _rows := {
	"setup":[["primary",206],["watch",248],["attack",221],["drill",230],["load",146]],
	"live":[["primary",175],["north",208],["south",208],["save",120],["load",120],["reset",152]],
	"review":[["primary",160],["ally",162],["enemy",162],["facts",144],["radio",144],["people",144]]}

func _ready() -> void:
	get_window().title = "双桥阻击战 · 连队指挥"
	add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var names := {"primary":"开始战斗","watch":"","attack":"","drill":"","north":"1    增援北桥","south":"2    增援南桥",
		"save":"存档","load":"读档","reset":"重新部署","facts":"伤亡记录","radio":"连长收件",
		"people":"个人记忆","ally":"我方首次阵亡","enemy":"敌方首次阵亡"}
	for key in names:
		_button(key,names[key])
	scrub.position = Vector2(32,621)
	scrub.size = Vector2(1212,26)
	scrub.max_value = Field.END
	scrub.step = Field.STEP
	scrub.value = Field.END
	scrub.value_changed.connect(func(_v): _last = -1)
	add_child(scrub)
	_redraw()

func _button(key: String, title: String) -> void:
	var b := Button.new()
	b.name = key
	b.text = title
	b.position.y = 675
	b.size.y = 52
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font",board.font)
	b.add_theme_font_size_override("font_size",17)
	for state in ["normal","hover","pressed","disabled"]:
		var style := StyleBoxFlat.new()
		var color := Board.MINT if key=="primary" else Color("28424b")
		if state=="hover":
			color = color.lightened(0.16)
		elif state=="pressed":
			color = color.darkened(0.15)
		elif state=="disabled":
			color = Color("1a2d33")
		style.bg_color = color
		style.set_corner_radius_all(6)
		b.add_theme_stylebox_override(state,style)
		var tint := Board.INK if key=="primary" else Board.LIGHT
		b.add_theme_color_override("font_color" if state=="normal" else "font_"+state+"_color",Board.DIM if state=="disabled" else tint)
	b.pressed.connect(handle.bind(key))
	add_child(b)
	controls[key] = b

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var keys := {KEY_SPACE:"primary",KEY_1:"north",KEY_2:"south",KEY_S:"save",KEY_L:"load",KEY_R:"reset"}
		if keys.has(event.keycode):
			handle(keys[event.keycode])
			get_viewport().set_input_as_handled()

func _notify(message: String) -> void:
	board.notice = message
	_expires = device_time.call()+2400000

func _setup(watch: int, main: int) -> void:
	game = Battle.new(parts,watch,main)
	board.page = "facts"
	board.notice = ""
	scrub.value = Field.END

func handle(code: String) -> void:
	if not controls[code].visible or controls[code].disabled:
		return
	var t: int = device_time.call()
	var s = game.session
	game.pump(s.run,t)
	if s.phase!=board.phase:
		_redraw()
		return
	match code:
		"primary":
			match s.phase:
				"preparing": s.begin(t)
				"running": s.pause(s.run)
				"paused": s.resume(s.run,t)
				"finished": _setup(game.intel.watch,game.main)
		"drill":
			parts.exercise=Field.exercise((game.config.get("mode",0)+1)%Field.MODES.size())
			_setup(game.intel.watch,game.main)
		"watch": _setup(1-game.intel.watch,game.main)
		"attack": _setup(game.intel.watch,1-game.main)
		"reset": _setup(game.intel.watch,game.main)
		"north","south":
			var lane := int(code=="south")
			var amended: bool=game.config.get("mode")==3 and lane==0 and game.orders.is_empty()
			if game.dispatch(lane,"先等贺宁" if amended else ""):
				_notify("已下令增援"+Field.NAME[lane]+"，命令传递中。")
		"save":
			_notify("战斗进度已保存" if slot.store(game.save()) else "存档失败")
		"load":
			var restored = Battle.load_game(parts,slot.load_data(),t)
			if restored==null:
				var old := FileAccess.file_exists("user://twin-bridges-v1.save")
				_notify("旧版存档缺少个人决定，已保留原档与当前对局。" if old else "没有可用的双桥存档，当前对局已保留。")
			else:
				game = restored
				if game.session.phase=="running":
					game.session.pause(game.session.run)
					game.session.resume(game.session.run,device_time.call())
				_notify("已恢复战斗进度")
		"radio","people","facts": board.page = code
		"ally","enemy":
			var losses: Array = game.review(Field.END).losses
			for e in losses:
				if e.hp==0 and (e.id in Field.BLUE)==(code=="ally"):
					board.page = "facts"
					scrub.value = e.at
					_redraw()
					return
			_notify("本局该方无人阵亡。")
	_redraw()

func _process(_delta: float) -> void:
	var t: int = device_time.call()
	game.pump(game.session.run,t)
	if not board.notice.is_empty() and t>=_expires:
		board.notice = ""
		_last = -1
	if game.session.phase!=board.phase or game.session.clock.now-_last>=33000 or _last<0:
		_redraw()

func _redraw() -> void:
	var phase: String = game.session.phase
	var review := phase=="finished"
	var layout := "review" if review else ("setup" if phase=="preparing" else "live")
	if review and board.phase!="finished":
		board.page = "facts"
		board.notice = ""
		scrub.value = Field.END
		var r: Dictionary = game.review(Field.END).result
		_score = "上一局    %s    /    我方阵亡 %d 人    /    敌方阵亡 %d 人"%["守住双桥" if r.held else "防线失守",r.down[0],r.down[1]]
	board.phase = phase
	board.previous = _score
	_last = game.session.clock.now
	var at := int(scrub.value) if review else _last
	board.view = game.review(at) if review and board.page!="radio" else game.situation(at)
	if review and board.page=="people":
		board.view.people = game.witnesses(at)
	if review and board.page!="radio":
		for e in game.events:
			for change in e.losses:
				if change.hp==0:
					var ours: bool = change.id in Field.BLUE
					board.view.get_or_add("deaths",[]).append({"at":e.at,"ours":ours})
	controls.primary.text = {"preparing":"开始战斗","running":"暂停","paused":"继续战斗","finished":"重新部署"}[phase]
	board.mode=game.config.get("mode",0)
	controls.drill.text="接令    /    "+Field.MODES[board.mode]+"   ⇄"
	controls.watch.text = "重点警戒    /    "+Field.NAME[game.intel.watch]+"   ⇄"
	controls.attack.text = "敌情    /    预案 "+("A" if game.main==0 else "B")+"   ⇄"
	if _layout!=layout:
		_layout = layout
		for b in controls.values():
			b.visible = false
		var row: Array = _rows[layout]
		var gap: float = (1224.0-row.reduce(func(v,item): return v+item[1],0))/(row.size()-1)
		var x := 28.0
		for item in row:
			var b: Button = controls[item[0]]
			b.visible = true
			b.position.x = x
			b.size.x = item[1]
			x += gap+item[1]
	for key in ["facts","radio","people"]:
		controls[key].disabled = key==board.page
	var last := -1
	if not board.view.orders.is_empty():
		last = board.view.orders.back().lane
	var available := Field.RESERVE.any(func(id): return board.view.markers[id].hp>0)
	controls.north.disabled = phase!="running" or not available or last==0
	controls.south.disabled = phase!="running" or not available or last==1
	scrub.visible = review
	board.queue_redraw()
