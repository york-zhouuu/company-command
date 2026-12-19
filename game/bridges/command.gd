extends Control
const Battle = preload("res://bridges/battle.gd")
const Board = preload("res://bridges/board.gd")
const Field = preload("res://bridges/field.gd")
const Assembly = preload("res://assembly.gd")
const Channels=preload("res://bridges/channels.gd")
const Slot = preload("res://core/slot.gd")
var parts = Assembly.from_launch_options()
var game
var selected:=""
var recipient:=""
var follow:=false
var effects:Array=[]
var epoch:=-1
var version:=0
var _channel:=0
var _drill:=0
const Drills=preload("res://bridges/drills.gd")
var device_time: Callable = Time.get_ticks_usec
var slot = Slot.new("user://twin-bridges-v6.save")
var board = Board.new()
var controls := {}
var scrub := HSlider.new()
var _expires := 0
var _last := -1
var _score := ""
var _layout := ""
var _rows := {
	"setup":[["primary",160],["watch",194],["attack",158],["drill",181],["channel",215],["scenario",164],["load",110]],
	"live":[["primary",132],["north",149],["south",149],["entrust",155],["cancel",140],["save",102],["load",102],["reset",135]],
	"review":[["primary",160],["ally",162],["enemy",162],["facts",144],["radio",144],["people",144],["paths",133],["timeline",120]]}

func _ready() -> void:
	parts.exercise=Channels.setup(0)
	game=Battle.new(parts)
	get_window().title = "双桥阻击战 · 连队指挥"
	add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var names := {"entrust":"3   委派一班","scenario":"","timeline":"行动记录","paths":"传递记录","channel":"","cancel":"撤销增援","recipient":"","ask":"追问","repeat":"重发","via":"请人转达","version":"","follow":"跟随","read":"查原件","primary":"开始战斗","watch":"","attack":"","drill":"","north":"1    增援北桥","south":"2    增援南桥",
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
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed and board.phase in ["running","paused"]:
		var point:Vector2=event.position-Vector2(28,148)
		var current:Dictionary=game.situation(game.session.clock.now)
		if current.epoch!=epoch: return
		for who in current.roster:
			var u:Dictionary=current.markers.get(who,{})
			if u.has("p") and point.distance_to(u.p*Board.Chart.SCALE)<=16:
				selected=who
				if who in current.can_contact: recipient=who
				follow=false
				_redraw()
				return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_J and game.session.phase=="preparing":
			_drill=Drills.JOINT
			parts.exercise=Drills.configure(Channels.setup(_channel,game.config.get("mode",0)),_drill)
			_setup(game.intel.watch,game.main)
			_redraw()
			get_viewport().set_input_as_handled()
			return
		var keys := {KEY_3:"entrust",KEY_B:"scenario",KEY_SPACE:"primary",KEY_1:"north",KEY_2:"south",KEY_S:"save",KEY_L:"load",KEY_R:"reset",KEY_Q:"ask",KEY_T:"via",KEY_D:"repeat",KEY_TAB:"recipient",KEY_M:"channel"}
		if keys.has(event.keycode):
			handle(keys[event.keycode])
			get_viewport().set_input_as_handled()

func _notify(message: String) -> void:
	board.notice = message
	_expires = device_time.call()+2400000

func _setup(watch: int, main: int) -> void:
	_clear_selection()
	game = Battle.new(parts,watch,main)
	board.page = "facts"
	board.notice = ""
	scrub.value = Field.END

func _clear_selection() -> void:
	recipient=""
	selected=""
	follow=false
	epoch=-1
	version=0
	board.notice=""

func handle(code: String) -> void:
	if not controls[code].visible or controls[code].disabled:
		return
	var t: int = device_time.call()
	var s = game.session
	game.pump(s.run,t)
	if s.phase!=board.phase:
		_redraw()
		return
	var view:Dictionary=game.situation(s.clock.now)
	if s.phase in ["running","paused"] and view.epoch!=epoch:
		_clear_selection()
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
			parts.exercise=Drills.configure(Channels.setup(_channel,(game.config.get("mode",0)+1)%Field.MODES.size()),_drill)
			_setup(game.intel.watch,game.main)
		"channel","scenario":
			if code=="channel": _channel=(_channel+1)%Channels.MODES.size()
			else: _drill=(_drill+1)%Drills.LABELS.size()
			parts.exercise=Drills.configure(Channels.setup(_channel,game.config.get("mode",0)),_drill)
			_setup(game.intel.watch,game.main)
		"recipient":
			recipient=view.can_contact[(view.can_contact.find(recipient)+1)%view.can_contact.size()]
			selected=recipient
			follow=false
		"follow": follow=not follow
		"version":
			version=version%view.orders.size()+1
		"read":
			if not view.unread.is_empty(): game.inspect(view.unread.keys().front())
		"ask","repeat","via":
			var ok:bool=game.contact(code,recipient,version)
			var message:String={"ask":"已点名追问","repeat":"已重发原令","via":"已请同伴转达给"}[code]
			_notify(message+recipient+" · 第%d版"%version if ok else "当前授权无法发送此请求")
		"entrust":
			if game.entrust():
				version=view.orders.size()+1
				_notify("委派已发往一班长岗位，等待回报")
		"cancel":
			if game.dispatch(-1):
				version=view.orders.size()+1
				_notify("撤销令已发出，逐人送达后生效")
		"watch": _setup(1-game.intel.watch,game.main)
		"attack": _setup(game.intel.watch,1-game.main)
		"reset": _setup(game.intel.watch,game.main)
		"north","south":
			var lane := int(code=="south")
			var amended: bool=game.config.get("mode")==3 and lane==0 and view.orders.is_empty()
			if game.dispatch(lane,"先等贺宁" if amended else ""):
				version=view.orders.size()+1
				_notify("已下令增援"+Field.NAME[lane]+"，命令传递中。")
		"save":
			_notify("战斗进度已保存" if slot.store(game.save()) else "存档失败")
		"load":
			var restored = Battle.load_game(parts,slot.load_data(),t)
			if restored==null:
				var old := FileAccess.file_exists("user://twin-bridges-v5.save") or FileAccess.file_exists("user://twin-bridges-v4.save") or FileAccess.file_exists("user://twin-bridges-v3.save") or FileAccess.file_exists("user://twin-bridges-v1.save") or FileAccess.file_exists("user://twin-bridges-v2.save")
				_notify("旧版存档缺少当前演练记录，已保留原档与当前对局。" if old else "没有可用的双桥存档，当前对局已保留。")
			else:
				_clear_selection()
				game = restored
				parts.exercise=game.config.duplicate(true)
				_channel=game.config.get("channel",0)
				_drill=game.config.get("drill",0)
				if game.session.phase=="running":
					game.session.pause(game.session.run)
					game.session.resume(game.session.run,device_time.call())
				_notify("已恢复战斗进度")
		"paths":
			board.orders_only=not board.orders_only if board.page=="paths" else true
			board.page = code
		"radio","people","facts","timeline": board.page = code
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
	if review and board.page=="paths":
		board.view.paths=game.communications(at)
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
	board.brief=game.config.get("command",{}).get("original","")
	controls.scenario.text="演练 / "+Drills.LABELS[_drill]+"  ⇄"
	controls.channel.text="通信   /   "+Channels.MODES[_channel]+"  ⇄"
	controls.drill.text="接令    /    "+Field.MODES[board.mode]+"   ⇄"
	controls.watch.text = "重点警戒    /    "+Field.NAME[game.intel.watch]+"   ⇄"
	controls.attack.text = "敌情    /    预案 "+("A" if game.main==0 else "B")+"   ⇄"
	if _layout!=layout:
		board.selected=""
		board.follow=false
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
	controls.paths.text=("全部传递" if board.orders_only else "只看指令") if board.page=="paths" else "传递记录"
	for key in ["facts","radio","people"]:
		controls[key].disabled = key==board.page
	effects.clear()
	if layout=="live":
		_contacts(phase=="running")
		for cue in board.view.effects:
			if game.allow_effect(cue): effects.append(cue)
		board.view.fired=effects.filter(func(cue):return cue.has("visual")).map(func(cue):return cue.who)
	scrub.visible = review
	board.queue_redraw()

func _contacts(running:bool) -> void:
	var view:Dictionary=board.view
	if epoch!=view.epoch:
		if epoch>=0: _clear_selection()
		epoch=view.epoch
	if recipient not in view.can_contact:
		recipient="" if view.can_contact.is_empty() else view.can_contact.back()
	if selected not in view.roster: selected=recipient
	if version==0 or version>view.orders.size(): version=view.orders.size()
	var u:Dictionary=view.markers.get(selected,{})
	if not u.get("follow",false): follow=false
	board.selected=selected
	board.follow=follow
	board.version=version
	board.recipient=recipient
	controls.follow.text="取消跟随" if follow else "跟随"
	controls.recipient.text=recipient+"  ⇄" if recipient!="" else "无对象"
	controls.version.text="第%d版  ⇄"%version if version else "待命"
	for key in ["north","south","cancel"]:
		controls[key].disabled=not running or recipient=="" or (key=="cancel" and not version)
	var x:=28
	for item in [["recipient",112],["version",112],["ask",94],["repeat",94],["via",132],["follow",120],["read",128]]:
		var b:Button=controls[item[0]]
		b.position=Vector2(x,615)
		b.size=Vector2(item[1],42)
		b.visible=true
		b.disabled=not running or not version or recipient==""
		x+=item[1]+10
	controls.entrust.tooltip_text="部署时按 J 进入联合演练，可让一班长自行安排增援。"
	controls.entrust.disabled=not running or not game.config.has("command")
	if version>0 and view.orders[version-1].has("post"):
		for b in [controls.repeat,controls.ask,controls.via]: b.disabled=true
	controls.recipient.disabled=view.can_contact.size()<2
	controls.version.disabled=view.orders.size()<2
	controls.follow.disabled=not u.get("follow",false)
	controls.read.disabled=not running or view.unread.is_empty()
