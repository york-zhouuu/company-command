extends Control

var host
var modes:=[]
var quality:Button
var flight:Button
var combat:Button
var clear:Button
var state:Label
var info:Label
var hint:Label
var confirm_until:=0
var pointer:=Vector2(-500,-500)
var can_aim:=false

func text_node(parent,caption:String,size_px:int,color:String):
    var label=Label.new()
    label.text=caption
    label.mouse_filter=MOUSE_FILTER_IGNORE
    label.add_theme_font_size_override("font_size",size_px)
    label.add_theme_color_override("font_color",Color(color))
    parent.add_child(label)
    return label

func style(color:String,margin:=10):
    var s=StyleBoxFlat.new()
    s.bg_color=Color(color)
    s.set_corner_radius_all(6)
    s.content_margin_left=margin
    s.content_margin_right=margin
    s.content_margin_top=7
    s.content_margin_bottom=7
    return s

func button(parent,caption:String,fn,tip:String):
    var b=Button.new()
    b.focus_mode=Control.FOCUS_NONE
    b.text=caption
    b.tooltip_text=tip
    b.add_theme_font_size_override("font_size",16)
    b.add_theme_stylebox_override("normal",style("263741"))
    b.add_theme_stylebox_override("pressed",style("eeb878"))
    b.add_theme_stylebox_override("hover_pressed",style("f7ca93"))
    b.add_theme_stylebox_override("hover",style("445c67"))
    for key in ["font_pressed_color","font_hover_pressed_color"]:b.add_theme_color_override(key,Color("10212a"))
    b.pressed.connect(fn)
    parent.add_child(b)
    return b

func band(top:bool):
    var panel=PanelContainer.new()
    add_child(panel)
    panel.set_anchors_and_offsets_preset(PRESET_TOP_WIDE if top else PRESET_BOTTOM_WIDE)
    panel.offset_top=14 if top else -87
    panel.offset_bottom=73 if top else -14
    panel.offset_left=22
    panel.offset_right=-22
    panel.add_theme_stylebox_override("panel",style("101d25f6",16))
    var row=HBoxContainer.new()
    panel.add_child(row)
    row.add_theme_constant_override("separation",9)
    return row

func spacer(parent):
    var s=Control.new()
    s.size_flags_horizontal=SIZE_EXPAND_FILL
    parent.add_child(s)

func setup(root):
    host=root
    mouse_filter=MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    var bar=band(true)
    text_node(bar,"07   /   连续炮击",21,"edbc84")
    spacer(bar)
    for idx in 3:
        var b=button(bar,["白模  1","基础损伤  2","SDXS  3"][idx],host.mode.bind(idx),"切换同一面墙的显示方式，保持命中历史")
        modes.append(b)
        b.toggle_mode=true
    spacer(bar)
    quality=button(bar,"",host.switch_size,"下一炮选择 256 或 384 像素。两档覆盖相同的实际面积")
    flight=button(bar,"",host.switch_time,"下一组炮弹的飞行时间。已发射时锁定，避免后发先至")
    clear=button(bar,"重置墙体",ask_clear,"再次点击才会清除本墙的所有炮痕和已缓存贴图")
    combat=button(bar,"守墙演练  B",host.battle,"保留当前破口并进入守墙战斗")
    var dock=band(false)
    var box=VBoxContainer.new()
    dock.add_child(box)
    state=text_node(box,"准备墙面",17,"eff2ed")
    hint=text_node(box,"",15,"a4b9c1")
    spacer(dock)
    info=text_node(dock,"",17,"f3c386")
    info.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    update_ui()

func ask_clear():
    if host.in_battle:return
    if confirm_until>Time.get_ticks_msec():
        confirm_until=0
        host.clear_wall()
    else:
        confirm_until=Time.get_ticks_msec()+3000

func update_ui():
    for i in modes.size():modes[i].set_pressed_no_signal(i==host.layer)
    flight.text="飞行 %.1f 秒"%host.travel
    quality.text="局部 %d"%host.res
    clear.text="确认清除？" if confirm_until>Time.get_ticks_msec() else "重置墙体"
    clear.disabled=host.in_battle or not host.online
    flight.disabled=not host.air.is_empty()
    combat.text="返回墙面  B" if host.in_battle else "守墙演练  B"
    combat.disabled=not host.online
    state.text=host.message()
    hint.text="裁判视角  ·  选择部署开战，左键可继续炮击。返回看墙时战斗继续，暂停只停演练。" if host.in_battle else "左键点射  ·  左拖旋转  ·  右拖平移  ·  滚轮缩放  ·  空格看白模  ·  R 复位  ·  自动保存"
    info.text="命中 %02d   /   飞行 %02d   /   待贴图 %02d\n%d FPS    ·    %s"%[host.revision,host.air.size(),host.pending_count(),Engine.get_frames_per_second(),host.battle_status()]

func _process(_dt):
    if not visible:return
    update_ui()
    var pos=get_local_mouse_position()
    var active=host.online and get_viewport().gui_get_hovered_control()==null and host.pick(pos).x>=0
    if pos!=pointer or active!=can_aim:
        pointer=pos
        can_aim=active
        queue_redraw()

func _draw():
    if not can_aim:return
    for color in [Color("121b22cb"),Color("ffd397")]:
        var width=3. if color.r<.5 else 1.35
        draw_arc(pointer,14.,0,TAU,52,color,width,true)
        for p in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
            draw_line(pointer+p*8,pointer+p*20,color,width,true)
