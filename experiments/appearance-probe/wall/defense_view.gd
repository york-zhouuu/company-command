extends Control

const Defense=preload("res://defense.gd")
const ACCENT=Color("ebbe80")
const PALE=Color("e6ecee")
const DARK=Color("14212b")
const BLUE=Color("77d5eb")
const RED=Color("ff9175")
var font:=SystemFont.new()
var view
var fight
var playing:=false
var run_when_hidden:=false
var lag:=0.
var traces:=[]
var summary:=Label.new()
var order_text:=Label.new()
var logbook:=RichTextLabel.new()
var items:=[]
var written:=0

func key_button(parent,title,fn):
    var b=Button.new()
    parent.add_child(b)
    b.text=title
    b.focus_mode=Control.FOCUS_NONE
    b.custom_minimum_size=Vector2(0,39)
    b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    b.pressed.connect(fn)
    b.add_theme_font_size_override("font_size",16)
    for state in ["normal","disabled","hover","pressed"]:
        var st=StyleBoxFlat.new()
        st.set_corner_radius_all(5)
        st.bg_color=Color("334553" if state=="normal" else ("26343f" if state=="disabled" else "546775"))
        b.add_theme_stylebox_override(state,st)
    items.append(b)

func setup(root):
    view=root
    font.font_names=PackedStringArray(["Heiti SC","Noto Sans CJK SC","Microsoft YaHei","Songti SC"])
    if not font.has_char("敌".unicode_at(0)):
        var zh:=SystemFont.new()
        zh.font_names=PackedStringArray(["Hiragino Sans GB","Songti SC","Arial Unicode MS"])
        font.fallbacks=[zh]
    theme=Theme.new()
    theme.default_font=font
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    mouse_filter=MOUSE_FILTER_IGNORE
    var pane=PanelContainer.new()
    add_child(pane)
    pane.set_anchors_and_offsets_preset(PRESET_RIGHT_WIDE)
    pane.offset_top=93
    pane.offset_left=-387
    pane.offset_right=-24
    pane.offset_bottom=-81
    var st=StyleBoxFlat.new()
    st.set_content_margin_all(16)
    st.set_corner_radius_all(9)
    st.bg_color=Color("122029f3")
    pane.add_theme_stylebox_override("panel",st)
    var v=VBoxContainer.new()
    pane.add_child(v)
    v.add_theme_constant_override("separation",10)
    for row in [summary,Label.new(),order_text]:
        v.add_child(row)
        row.add_theme_font_size_override("font_size",20 if row==summary else 16)
        row.modulate=ACCENT if row==summary else PALE
        row.text="我方守住黄线 18 秒。敌突击组从左翼\n绕墙突破，敌丁掩护。陈是唯一预备队。"
    for pair in [["原位警戒","增援左翼"],["暂停","重新部署"]]:
        var h=HBoxContainer.new()
        v.add_child(h)
        for s in pair:
            key_button(h,s,[deploy.bind(false),deploy.bind(true),pause_game,reset][items.size()])
    v.add_child(HSeparator.new())
    v.add_child(logbook)
    logbook.size_flags_vertical=Control.SIZE_EXPAND_FILL
    logbook.bbcode_enabled=true
    logbook.scroll_following=true
    logbook.add_theme_font_size_override("normal_font_size",15)
    hide()

func reset():
    fight=Defense.new(view.defense_cells())
    playing=false
    lag=0.
    traces.clear()
    written=0
    logbook.clear()
    logbook.append_text("[color=#99acb7]裁判视角    /    步枪交火记录    /    可滚动[/color]\n\n")
    sync()

func deploy(order:bool):
    if fight.result!="" or fight.team[2].hp<=0:return
    if fight.events.is_empty():view.on_deploy()
    fight.command(order)
    playing=true
    sync()

func pause_game():
    if fight.result!="" or fight.events.is_empty():return
    playing=not playing
    sync()

func _process(dt):
    if not playing or (not visible and not run_when_hidden):return
    lag+=dt
    while lag>=.1 and playing:
        lag-=.1
        advance()

func advance():
    fight.step()
    traces=traces.filter(func(t):return fight.tick-t[0]<4)
    for shot in fight.shots:
        traces.append([fight.tick,fight.team[shot[0]].p,fight.team[shot[1]].p,fight.team[shot[0]].blue])
    if fight.result!="":playing=false
    sync()

func sync():
    var done:bool=fight.result!=""
    var dead=fight.evidence().deaths
    var state=fight.result if done else ("守墙演练" if fight.events.is_empty() else ("交火中" if playing else "已暂停"))
    summary.text="%04.1f s    %s" % [fight.tick*.1,state]
    var status="选择部署方式开战" if fight.events.is_empty() else ("增援左翼" if fight.order else "原位警戒")
    if fight.team[2].hp==0:status="预备队已阵亡"
    order_text.text="中线%s    ·    %s\n阵亡    我方 %d 人      敌方 %d 人"%["可通视" if fight.gap else "被遮挡",status,dead[0],dead[1]]
    items[0].disabled=done or fight.team[2].hp==0
    items[1].disabled=items[0].disabled
    items[2].disabled=done or fight.events.is_empty()
    items[2].text="暂停" if playing else "继续"
    while written<fight.events.size():
        var e=fight.events[written]
        var line="[color=#9baeba]%04.1f[/color]   "%(e.t*.1)
        if e.has("order"):
            line+=e.order
        else:
            var color="77d5eb" if e.blue else "ff9175"
            line+="%s → [color=#%s]%s[/color]  %d → %d\n            %s，%s"%["、".join(e.by),color,e.to,e.before,e.hp,"负伤" if e.hp else "阵亡",e.effect]
        logbook.append_text(line+"\n\n")
        written+=1
    queue_redraw()

func project(p:Vector2,y:=1.52)->Vector2:
    return get_global_transform_with_canvas().affine_inverse()*view.cam.unproject_position(Vector3(p.x,y,p.y))

func _draw():
    if not visible or fight==null:return
    var start=project(Vector2(-5.6,Defense.LINE),0.)
    var finish=project(Vector2(3.2,Defense.LINE),0.)
    draw_dashed_line(start,finish,ACCENT,3.,13.)
    draw_string(font,start+Vector2(0,23),"防线",HORIZONTAL_ALIGNMENT_LEFT,-1,16,ACCENT)
    for t in traces:
        draw_line(project(t[1]),project(t[2]),BLUE if t[3] else RED,3.,true)
    for u in fight.team:
        var pos=project(u.p)
        var color=BLUE if u.blue else RED
        draw_line(project(u.p,0.),pos,Color(color,.57),2.)
        draw_circle(project(u.p,0.),4.,color)
        draw_circle(pos,22.,DARK)
        draw_arc(pos,20.,-PI/2,TAU*.25*maxi(u.hp,0)-PI/2,32,color,3.5,true)
        draw_string(font,pos+Vector2(-22,6),u.id,HORIZONTAL_ALIGNMENT_CENTER,44,16,color)
        if u.hp==0:draw_line(pos-Vector2(14,-14),pos+Vector2(14,-14),PALE,2.,true)
