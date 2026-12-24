extends Control
var view
var font
var game
var running=false
var lag=0.
var summary=Label.new()
var notes=RichTextLabel.new()
var buttons=[]
const Battle=preload("res://post/encounter.gd")

func setup(v):
    view=v
    font=v.exercise.font
    theme=Theme.new()
    theme.default_font=font
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    mouse_filter=MOUSE_FILTER_IGNORE
    var panel=PanelContainer.new()
    add_child(panel)
    panel.set_anchors_and_offsets_preset(PRESET_RIGHT_WIDE)
    panel.offset_top=92
    panel.offset_left=-368
    panel.offset_bottom=-109
    panel.offset_right=-21
    var skin=StyleBoxFlat.new()
    skin.bg_color=Color("101b22ef")
    skin.set_corner_radius_all(9)
    skin.set_content_margin_all(15)
    panel.add_theme_stylebox_override("panel",skin)
    var col=VBoxContainer.new()
    panel.add_child(col)
    col.add_theme_constant_override("separation",8)
    col.add_child(summary)
    summary.add_theme_font_size_override("font_size",17)
    summary.modulate=Color("f8ddae")
    for row in [["援左","援中","援右"],["暂停","重新部署"]]:
        var line=HBoxContainer.new()
        col.add_child(line)
        for label in row:
            var b=Button.new()
            b.text=label
            b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
            b.focus_mode=Control.FOCUS_NONE
            b.custom_minimum_size.y=36
            line.add_child(b)
            b.pressed.connect(hit.bind(buttons.size()))
            buttons.append(b)
    col.add_child(notes)
    notes.size_flags_vertical=Control.SIZE_EXPAND_FILL
    notes.scroll_following=true
    notes.add_theme_font_size_override("normal_font_size",15)
    hide()
func reset():
    running=false
    game=Battle.new(view.layout())
    lag=0.
    notes.clear()
    notes.add_text("裁判视角   ·   步枪交火记录\n\n")
    sync()
func hit(k):
    if k<3:
        if game.choice>=0:return
        game.dispatch(k)
        running=true
        notes.add_text(game.events[0].command+"\n")
    elif k==3:running=not running
    else:reset()
    sync()
func _process(dt):
    if not visible or not running:return
    lag+=dt
    while lag>=.1 and running:
        lag-=.1
        advance()
func advance():
    var n=game.events.size()
    game.step()
    for i in range(n,game.events.size()):
        var e=game.events[i]
        notes.add_text("%.1f　%s → %s   %d → %d\n        %s%s\n"%[e.t*.1,"、".join(e.by),e.to,e.before,e.after,("防护抵消 %d　"%e.blocked) if e.blocked>0 else "",e.effect])
    if game.end!="":running=false
    sync()
func sync():
    var status=game.end if game.end!="" else ("选择预备队去向" if game.choice<0 else ("交火中" if running else "暂停"))
    var values=game.posts
    summary.text="%.1f 秒　%s\n守黄线 18 秒，阻止三路越线\n余防护  左 %d　中 %d　右 %d\n阵亡   我方 %d　敌方 %d"%[game.tick*.1,status,values[0][0],values[1][0],values[2][0],game.deaths[0],game.deaths[1]]
    for i in 3:buttons[i].disabled=game.choice>=0
    buttons[3].disabled=game.choice<0 or game.end!=""
    buttons[3].text="暂停" if running else "继续"
    queue_redraw()
func point(p):
    return get_global_transform_with_canvas().affine_inverse()*view.cam.unproject_position(p)
func _draw():
    if game==null:return
    var line=Battle.LINE
    draw_dashed_line(point(Vector3(-4.,.1,line)),point(Vector3(9.,.1,line)),Color("ffe294"),3.,12.)
    for shot in game.trails:
        draw_line(point(shot[1]),point(shot[2]),Color("a7edfa" if shot[3] else "ffa689"),2.)
    for u in game.units:
        var p=point(u.pos)
        var col=Color("9deaf8" if u.blue else "ff9373")
        if u.hp==0:
            draw_line(p-Vector2(6,6),p+Vector2(6,6),col,3.)
            draw_line(p-Vector2(6,-6),p+Vector2(6,-6),col,3.)
        else:
            draw_circle(p,16.,Color("0f1b24"))
            draw_arc(p,16.,-PI*.5,PI*(u.hp*.5-.5),32,col,2.5,true)
            draw_string(font,p+Vector2(-17,5),u.id,HORIZONTAL_ALIGNMENT_CENTER,34,13,col)
