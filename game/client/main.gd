extends "scenes.gd"
## System pages only. The battlefield and personnel pages own their own disclosures.
const INK := Color("edf4ec")
const DIM := Color("a9c0bc")
const AMBER := Color("fac872")
const LABELS := {"back":"返回或暂停","settings":"设置","records":"存档与战报","save":"保存"}
const HEAD := {"idle":"连队指挥","paused":"战斗暂停","running":"正在指挥","finished":"战斗已结束","history":"只读历史","settling":"战果结清中"}
const FAILURE := {"obsolete":"这次操作已失效，请重新选择。","selection_changed":"所选记录已改变，请重新选择。",
	"publication_changed":"可恢复进度或发布状态已改变，请重新确认。","root_unconfirmed":"正在核对战役初始点，不能撤销或退出。",
	"busy":"当前还有工作未结清，请稍后重新操作。","unavailable_reason":"尚未满足正常结束条件。可以继续战斗或明确放弃。",
	"missing_scene_version":"缺少这份记录对应的原版画面。","scene_capacity":"当前设备的画面资源余量不足。",
	"missing_texture":"必要画面资源不可用。","required_models_unavailable":"必需模型不可用。可稍后继续或返回主菜单。",
	"power_pending":"正在连接系统休眠通知。","power_notifications_unavailable":"系统休眠通知中断，战斗已暂停。",
	"unsettled_boundary":"原局工作尚未结清，无法切换。","settlement_fault":"同一时刻的工作未能结清，已暂停。","save_failed":"未能保存。原有记录保留。",
	"history/unavailable":"历史详情已撤回或无法核实。","missing_preparation":"指定准备单不可用，请重新选择。",
	"wrong_definition":"所选关卡与原战役不匹配。","campaign_concluded":"这个战役已经结束。","list_unavailable":"暂时无法读取目录。"}
var _port: Callable
var _panel: PanelContainer
var _list: VBoxContainer
var _scope_id := 0
var _state := {}
var _page_name := ""
var _ticker: Label
var _message: Label
var _draft := {}
var _background := false
var _battle_title := ""

func start_menu(_plane: Control) -> void:
	close_requested.connect(_window_close)
	_home(controls.notice)

func _send(action: String, data := {}) -> Dictionary:
	return _port.call(action,data)

func _reason(code: String) -> String:
	if code in FAILURE: return FAILURE[code]
	if code.contains("model") or code.begins_with("X3/"): return "模型准备失败，请检查本机安装与可用容量。"
	return "操作未完成，请重新选择。"

func _style(color: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.border_width_left = 3
	style.set_corner_radius_all(4)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 9
	style.content_margin_bottom = 9
	return style

func _line(value: String, size := 18, color := DIM) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",color)
	_list.add_child(label)
	return label

func _button(title: String, handle: Callable, shortcut := "", accent := false) -> void:
	var action := shortcut if shortcut!="" else "control"+str(_list.get_child_count())
	var send: Callable = controls.register(_scope_id,action,func(_ticket,_value):
		handle.call()
		return {"status":"done"})
	if not send.is_valid(): return
	var button := Button.new()
	button.text = title+("      "+OS.get_keycode_string(controls.keys[shortcut]) if controls.keys.has(shortcut) else "")
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size.y = 43
	button.add_theme_font_size_override("font_size",18)
	button.add_theme_color_override("font_color",AMBER if accent else INK)
	button.add_theme_stylebox_override("normal",_style(Color("233936"),AMBER if accent else Color("39524e")))
	button.add_theme_stylebox_override("hover",_style(Color("36524b"),AMBER))
	button.pressed.connect(send.bind({}))
	_list.add_child(button)

func _page(kind: String, heading: String, text := "") -> void:
	_page_name = kind
	_port = Battle.page(self)
	_state = _send("status")
	_scope_id = controls.enter(_menu)
	if is_instance_valid(_panel):
		_panel.hide()
		_panel.queue_free()
	_panel = PanelContainer.new()
	_menu.add_child(_panel)
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	var small: bool = kind=="home" and _state.phase=="running" and not _state.loading
	_panel.offset_left = -608 if small else -335
	_panel.offset_top = -370 if small else -352
	_panel.offset_right = -225 if small else 335
	_panel.offset_bottom = -62 if small else 352
	var style := _style(Color("112421"),Color("5c9283"))
	style.content_margin_top = 22
	style.content_margin_bottom = 22
	style.content_margin_left = 28
	style.content_margin_right = 28
	_panel.add_theme_stylebox_override("panel",style)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation",10)
	scroll.add_child(_list)
	_line("连队指挥    /    "+HEAD.get(_state.phase,"准备中"),15,AMBER)
	_line(heading,26 if small else 32,INK)
	_ticker = _line("",16)
	_message = _line(text,17,AMBER)
	_message.visible = text!=""
	_update_time(_state)

func _update_time(info: Dictionary) -> void:
	_ticker.visible = info.phase!="idle"
	if _ticker.visible:
		var seconds := int(info.at/1000000)
		_ticker.text = "战斗时间   %02d ︰ %02d ︰ %02d"%[seconds/3600,(seconds/60)%60,seconds%60]
		if info.get("local_only",false): _ticker.text += "    仅限本场"

func update_menu(info: Dictionary) -> void:
	if info.is_empty(): return
	if info.scope!=_state.scope or info.locked!=_state.locked or info.publication!=_state.publication:
		var notice := ""
		if info.transition not in ["","running","paused","finished","history","preparing","root_unconfirmed"]:
			notice = _reason(info.transition)
		_home(notice)
	elif info.issue!="" and not _message.visible:
		_message.text = _reason(info.issue)
		_message.show()
	_update_time(info)

func _home(message := "") -> void:
	_port = Battle.page(self)
	var info := _send("status")
	if not info.loading: _send("reset")
	var title: String = "指挥菜单" if info.phase=="idle" else HEAD[info.phase]
	if info.loading: title = "正在建立新对局"
	if info.blocked: title = "核对历史详情权限"
	_page("home",title,message)
	if info.loading:
		_line("正在核对所选原件与运行条件。原对局保持暂停。" if info.phase!="idle" else "正在准备所选对局、画面与必要资源。")
		if _battle_title!="": _line(_battle_title,19,INK)
		if info.lookup: _line(_reason("root_unconfirmed"),18,AMBER)
		else: _button("取消加载",_cancel_load,"back")
		return
	if info.blocked:
		_line("暂时无法确定详情是否已撤回，已停止显示。")
		_button("返回主菜单",_exit_prompt.bind(false),"back")
		return
	if info.locked:
		var uncertain: bool = info.publication=="unknown"
		_line("只查询原战果，不会再次结算。" if uncertain else "已确认战斗结束意图。原请求尚未办完。")
		_button("查询原发布结果" if uncertain else "继续办理原请求",_simple.bind("retry"),"",true)
		if info.phase=="settling": _button("了解损失并离开",_exit_prompt.bind(false))
		return
	if info.phase=="running":
		_button("暂停与管理",_simple.bind("pause"),"back",true)
		_button("设备与设置",_settings,"settings")
		return
	if info.phase=="paused":
		_button("继续战斗",_simple.bind("resume"),"back",true)
		_button("保存进度",_records.bind(0,"save"),"save")
		_button("重新开始本场",_ask.bind("restart",{},"重新开始本场"))
		_button("按关卡规则结束",_finish.bind("rules"))
		_button("放弃战斗",_finish.bind("abandon"))
	if info.phase in ["finished","history"]:
		_button("查看已授权战报",_report.bind(""))
		if info.phase=="finished":
			_button("另存战果",_records.bind(0,"save"),"save")
			_button("重开本场",_ask.bind("restart",{},"重新开始本场"))
	_button("选择关卡",_catalog,"",info.phase=="idle")
	_button("读取存档与战报",_records.bind(0,"read"),"records")
	_button("本机设置",_settings,"settings")
	if info.phase!="idle": _button("返回主菜单",_exit_prompt.bind(false))
	_button("退出游戏",_exit_prompt.bind(true))

func _simple(action: String, data := {}) -> void:
	var result := _send(action,data)
	var status: String = result.get("error",result.get("status",""))
	_home("" if status in ["paused","running","finished","cancelled"] else _reason(status))

func _cancel_load() -> void:
	_simple("cancel_loading")

func _window_close() -> void:
	_port = Battle.page(self)
	var info := _send("status")
	if info.lookup:
		_home(_reason("root_unconfirmed"))
		return
	if info.loading:
		if _send("cancel_loading").get("status")!="cancelled": return
		_port = Battle.page(self)
	_send("reset")
	if _send("status").phase=="running":
		if _send("pause").get("status")!="paused": return
		_port = Battle.page(self)
	_exit_prompt(true)

func _exit_prompt(quit: bool) -> void:
	_ask("quit" if quit else "leave",{},"退出游戏" if quit else "返回主菜单")

func _ask(action: String, data: Dictionary, title: String) -> void:
	var answer := _send(action,data)
	if answer.has("error"):
		_home(_reason(answer.error))
		return
	if answer.get("status")=="management":
		_battle_title = title
		_plans(0)
		return
	_prompt(answer,title)

func _prompt(answer: Dictionary, title: String) -> void:
	_page("confirm",title)
	if answer.action in ["load","start","restart"]: _battle_title = title
	if answer.local: _line("此旧档只允许完成本场，不能延续战役。",18,AMBER)
	if answer.publication!="":
		_line("本场未取得发布确认。离开将放弃再次办理的机会，无法保证恢复当前进度。",18,AMBER)
		if answer.publication=="unknown": _line("战果也可能已经发布，离开不会撤销原记录。")
	if answer.status=="dependencies_readable":
		_line("最近可读保存点在第 %s 秒。此后的进度将丢失。"%str(answer.through/1000000.0))
	elif answer.status!="":
		_line("原保存依据已变化，无法保证恢复。" if answer.status=="changed_or_unavailable" else "没有可确认的保存点。离开可能丢失本场全部进度。",18,AMBER)
	if answer.action=="remove": _line("所有副本将同时失去历史详情。独立战报仍保留。")
	if answer.action in ["quit","leave"]: _line("离开不会产生战果。")
	if answer.action in ["start","restart","load"]: _line("加载成功后直接进入所选对局。中断或失败时原局保持暂停。")
	_button("确认",_confirm.bind(answer.ticket),"",true)
	if answer.action=="quit" and _state.phase=="paused" and not _state.locked:
		_button("保存后退出",_records.bind(0,"quit"))
	_button("取消",_home,"back")

func _confirm(ticket: String) -> void:
	var reply := _send("confirm",{"ticket":ticket})
	if reply.has("detail"):
		_home({"unknown":"撤回结果未明，相关详情停止使用。","removed":"详情已撤回。","retained":"详情未撤回。"}.get(reply.detail,"无法确定详情状态。"))
	elif reply.has("error"): _home(_reason(reply.error))
	elif reply.get("status")=="quit":
		controls.enter(_menu)
		get_tree().quit()
	else: _home("已保存。" if reply.get("status")=="saved" else "")

func _finish(mode: String) -> void:
	var result := _send("finish",{"mode":mode})
	if result.has("error"):
		_home(_reason(result.error))
		return
	_page("end","确认主动放弃" if mode=="abandon" else "按规则结束战斗")
	_line(result.warning)
	for area in result.zones:
		var bounds = result.zones[area]
		_line("撤离区  %s    中心 %s    范围 %s"%[area,str(bounds.get_center()),str(bounds.size)])
	for item in result.visible: _disclosed(item)
	_button("确认放弃" if mode=="abandon" else "确认结束",_simple.bind("confirm_end",{"token":result.token}),"",true)
	_button("取消并保持暂停",_simple.bind("cancel_end",{"token":result.token}),"back")

func _stamp(at: int) -> String:
	return "%.2f 秒"%(at/1000000.0)

func _disclosed(item: Dictionary) -> void:
	match item.kind:
		"objective":
			var goal: Dictionary = item.goal.value
			var status := "结果未公开"
			if goal.has("met"):
				status = "已达成" if goal.met else "未达成"
				if not goal.closed: status += "，仍在变化"
			var label: String = ("必要目标" if goal.required else "目标")+(" · 接管条件" if goal.control else "")
			_line("%s    %s    %s"%[label,goal.label,status],18,INK)
			_line("公布于 %s    期限 %s"%[_stamp(item.goal.at),_stamp(goal.deadline)],16)
		"briefing":
			var report: Dictionary = item.report
			var caption: String = str(report.get("text",report.get("result","位置简报")))
			if report.has("location"): caption += "    "+str(report.location)
			_line(caption,18,INK)
			var notes := PackedStringArray(["记录于 "+_stamp(report.at)])
			if report.stale: notes.append("已过时")
			if report.get("disputed",false): notes.append("存在争议")
			for field in ["limits","source_gaps","precision","uncertain"]:
				if report.get(field): notes.append(str(report[field]))
			_line("    ".join(notes),16)
		"device":
			_line("%s    进展采样于 %s%s"%[item.source,_stamp(item.at),"   已过时" if item.stale else ""],17,AMBER)
			for entry in item.value:
				var signed: String = "已签收" if entry.signed else "未签收"
				if entry.has("progress"):
					signed += ("    达成" if entry.progress.met else "    未达成")+" · "+_stamp(entry.progress.at)
				_line("%s    %s"%[entry.order,signed])

func _catalog() -> void:
	_page("catalog","选择关卡")
	var reply := _send("catalog")
	if not _problem(reply):
		for item in reply.items:
			var title := "%s    ·    %s"%[item.title,str(item.version)]
			for mode in item.modes:
				var data := {"ref":item.ref,"mode":mode}
				if mode=="point": _button(title+"    选择战役起点",_records.bind(0,"point",data,title))
				else:
					var caption := title+("    独立战斗" if mode=="independent" else "    新战役")
					_button(caption,_ask.bind("scenario",data,caption))
		if reply.items.is_empty(): _line("当前发行目录没有可用关卡。")
	_button("返回",_home,"back")

func _problem(reply: Dictionary) -> bool:
	if reply.has("error"):
		_line(_reason(reply.error),18,AMBER)
		return true
	if reply.get("incomplete",false): _line("部分条目无法读取，以下列表可能不完整。",16,AMBER)
	return false

func _pages(reply: Dictionary, offset: int, change: Callable) -> void:
	_line("第 %d 页    ·    共 %d 条"%[1+int(offset/6),reply.total],16)
	if offset>0: _button("上一页",change.bind(offset-6))
	if offset+6<reply.total: _button("下一页",change.bind(offset+6))

func _records(offset: int, mode: String, plan := {}, title := "") -> void:
	var writing := mode in ["save","quit"]
	_page("records",{"save":"选择保存位置","quit":"保存后退出","read":"存档与战报","legacy":"旧版原档","point":"选择战役起点"}[mode])
	_button("返回",_home,"back")
	if writing:
		_button("另存到新位置",_ask.bind("save_new",{"quit":mode=="quit"},"新建存档"+("并退出" if mode=="quit" else "")),"",true)
		if _state.fresh:
			_line("从旧版记录进入的对局只允许另存。")
			return
	elif mode=="read": _button("选择旧版原档",_records.bind(0,"legacy"))
	var reply := _send("records",{"offset":offset,"legacy":mode=="legacy"})
	if _problem(reply): return
	for row in reply.items:
		var name := "%s    ·    %s"%[row.title if row.title!="" else "未命名记录",Time.get_datetime_string_from_unix_time(row.saved_at,true)+" UTC"]
		name += "    #"+row.number
		if row.relation!="": name += "\n"+row.relation
		var data := {"ref":row.ref}
		if writing:
			if row.use=="resume" and row.available: _overwrite(name,row.ref,mode=="quit")
			for index in row.slots.size(): _overwrite(name+"  战果副本 "+str(index+1),row.slots[index],mode=="quit")
		elif mode=="point":
			if not row.campaign: continue
			var selection := plan.duplicate()
			selection.point = row.ref
			_button(name,_ask.bind("scenario",selection,title+" · "+name))
		elif row.use=="history":
			_line(name,19,INK)
			_button("查看战报",_report.bind(row.ref))
			if row.campaign: _button("从这里续战",_continue_campaign.bind(row.ref,name))
			if row.detail=="retained":
				_button("只读查看历史",_ask.bind("load",data,"查看历史 · "+name))
				_button("撤回历史详情",_ask.bind("remove",data,"撤回详情 · "+name))
			else: _line("已撤回详情" if row.detail=="removed" else "详情状态未明")
		elif row.use=="root": _button("战役起点 · "+name,_continue_campaign.bind(row.ref,name))
		elif not row.available: _line(name+"    快照缺失",17,AMBER)
		else:
			var label := ("旧版历史 · " if row.use=="legacy_history" else "继续 · ")+name
			_button(label,_ask.bind("load",data,label))
	_pages(reply,offset,func(page): _records(page,mode,plan,title))

func _overwrite(title: String, ref: String, quit: bool) -> void:
	var label := ("覆盖并退出 · " if quit else "覆盖 · ")+title
	_button(label,_ask.bind("save",{"ref":ref,"quit":quit},label))

func _continue_campaign(point: String, name: String) -> void:
	_page("point","选择本次战斗")
	var reply := _send("levels")
	if not _problem(reply):
		for item in reply.items:
			if "point" not in item.modes: continue
			_button(item.title,_ask.bind("scenario",{"ref":item.ref,"mode":"point","point":point},item.title+" · "+name))
	_button("返回",_home,"back")

func _plans(offset: int) -> void:
	_page("plans","战前准备")
	_line(_battle_title)
	_button("不采用准备单",_ask.bind("start",{},_battle_title+" · 原编制"))
	var reply := _send("plans",{"offset":offset})
	if not _problem(reply):
		for row in reply.items:
			var name := "分支 %s   第 %d 版   批次 %s"%[row.branch,row.revision,row.batch]
			_button(name,_sheet.bind(row.ref,name,offset))
		_pages(reply,offset,_plans)
	_button("返回",_home,"back")

func _sheet(ref: String, name: String, offset: int) -> void:
	_page("sheet",name)
	var reply := _send("sheet",{"ref":ref})
	if reply.get("status")=="available":
		for person in reply.events: _line("%s   ·   %d 项变动"%[person,reply.events[person].size()])
		for post in reply.posts: _line("%s    %s"%[post,reply.posts[post].person])
		_button("采用本版",_ask.bind("use_sheet",{"ref":ref},_battle_title+" · "+name),"",true)
	else: _line("本版准备单已不可用。")
	_button("返回",_plans.bind(offset),"back")

func _report(ref: String) -> void:
	_page("result","战斗报告")
	var reply := _send("report",{"ref":ref}) if ref!="" else _send("outcome")
	if not _problem(reply):
		if not reply.has("persons"): _line("此记录没有可公开的战报。")
		else:
			_line("主动放弃" if reply.reason=="abandon" else "按规则结束")
			for person in reply.persons:
				var status: String = str(reply.persons[person].outcome)
				_line("%s    ·    %s"%[person,{"killed":"阵亡","dead":"阵亡","missing":"失踪","returned":"归队","wounded":"负伤"}.get(status,status)],18,INK)
			if not reply.revealed.is_empty():
				_line("上场失踪人员的新消息",20,AMBER)
				for person in reply.revealed:
					_line("%s    ·    %s"%[person,"归队" if reply.revealed[person]=="returned" else "确认死亡"])
	_button("返回",_home,"back")

func _settings() -> void:
	_draft = controls.keys.duplicate()
	_background = controls.background
	_edit_settings()

func _edit_settings(message := "") -> void:
	_page("settings","本机设置",message)
	_button("返回，不保存",_home,"back")
	_button("失去焦点时    "+("保持后台运行" if _background else "暂停，手动继续"),_toggle)
	for action in LABELS:
		_button(LABELS[action]+"    "+OS.get_keycode_string(_draft[action]),_capture.bind(action))
	_button("恢复默认值",_defaults)
	_button("保存设置",_save_settings,"",true)
	if _state.phase not in ["running","paused"]: return
	var binding := _port
	controls.bind_device(binding.bind("device",{}),func(backend,purpose,enabled):
		return binding.call("policy",{"backend":backend,"purpose":purpose,"enable":enabled}))
	_line("本局模型",21,INK)
	var device: Dictionary = controls.status()
	if device.has("required"):
		var extra := {"ready":"可用","fault":"不可用","deferred":"暂缓","unconfigured":"未配置","insufficient":"容量不足"}
		_line("%s   ·   必需服务%s   ·   辅助服务%s"%[device.id,"可用" if device.required else "中断",extra.get(device.auxiliary,"状态更新中")])
	else: _line("当前无法取得设备摘要。")
	_button("刷新设备状态",_edit_settings)
	_line("当前发行配置未批准外送。输入后端和用途只向本局 X3 请求许可，暂停时仅可撤销。")
	var backend := LineEdit.new()
	backend.placeholder_text = "后端标识"
	_list.add_child(backend)
	var purpose := OptionButton.new()
	for option in ["choose","plan","organize","process"]: purpose.add_item(option)
	_list.add_child(purpose)
	if _state.phase=="running": _button("明确允许此用途",_permission.bind(backend,purpose,true))
	_button("撤销此用途",_permission.bind(backend,purpose,false))

func _permission(backend: LineEdit, purpose: OptionButton, enable: bool) -> void:
	var result: Dictionary = controls.permission(backend.text.strip_edges(),purpose.get_item_text(purpose.selected),enable)
	var message: String = {"disabled":"许可已撤销","enabled":"许可已启用","unknown_use":"后端或用途无效"}.get(result.get("status"),"此操作未获批准")
	if result.has("version"): message += "    许可版本 "+str(result.version)
	_edit_settings(message)

func _toggle() -> void:
	_background = not _background
	_edit_settings()

func _defaults() -> void:
	_draft = controls.DEFAULTS.duplicate()
	_background = false
	_edit_settings("已恢复默认选择，保存后生效。")

func _save_settings() -> void:
	_home(controls.save_settings(_draft,_background))

func _capture(action: String) -> void:
	_page("capture","为「"+LABELS[action]+"」按下新键")
	_button("取消",_edit_settings)
	controls.capture_key(_key_chosen.bind(action))

func _key_chosen(code: int, action: String) -> void:
	var other = _draft.find_key(code)
	if other!=null and other!=action:
		_page("conflict","此键已用于「"+LABELS[other]+"」")
		_button("交换两个操作的按键",_swap.bind(action,other))
		_button("取消",_edit_settings,"back")
		return
	var changed := _draft.duplicate()
	changed[action] = code
	if controls.conflict(changed)!="":
		_edit_settings("该按键不可用。")
		return
	_draft = changed
	_edit_settings()

func _swap(action: String, other: String) -> void:
	var old: int = _draft[action]
	_draft[action] = _draft[other]
	_draft[other] = old
	_edit_settings()
