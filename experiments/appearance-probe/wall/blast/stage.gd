extends "res://salvo.gd"
const SPOTS=[[218,100],[78,73],[311,116],[254,78]]
const TAGS=["白模 · 结构","纯引擎 · 体积烟尘","模型辅助 · 体积烟尘","原版 · 粒子"]
const OUT="res://../views/blast/"
const STEP=.32
const HIT=.64
var args=OS.get_cmdline_user_args()
var plume=preload("res://blast/volume.gd").new()
var clock=0.
var fired=0
var run=false
var auto_salvo=true
var preset=0
var profile=2
var speed=1.
var left_order=false
var restart_after_load=false
var log_events=[]
var command_label=Label.new()
var help_label=Label.new()
var drag_begin=Vector2.ZERO

func _ready():
    test="--bench" in args or "--film" in args or "--audit" in args
    get_window().title="07 号墙  ·  爆炸与动态烟尘"
    hud.free()
    setup_stage()
    add_child(fx_node)
    trace.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    trace.albedo_color=Color(3.,2.,.7)
    daylight=preload("res://daylight.gd").new()
    daylight.mats[0].set_shader_parameter("accumulated",true)
    plume.prepare()
    layer=1
    rendering=false
    exercise=preload("res://defense_view.gd").new()
    ui.add_child(exercise)
    exercise.setup(self)
    exercise.items[3].pressed.disconnect(exercise.reset)
    exercise.items[3].pressed.connect(redeploy)
    exercise.set_process(false)
    for line in [command_label,help_label]:
        ui.add_child(line)
        line.mouse_filter=Control.MOUSE_FILTER_IGNORE
        var bg=StyleBoxFlat.new()
        bg.bg_color=Color("101c23ed")
        bg.set_content_margin_all(12)
        bg.set_corner_radius_all(5)
        line.add_theme_stylebox_override("normal",bg)
        line.add_theme_font_override("font",exercise.font)
        line.add_theme_font_size_override("font_size",17 if line==command_label else 15)
    command_label.position=Vector2(20,18)
    help_label.position=Vector2(20,745)
    get_viewport().size_changed.connect(orbit)
    camera(0)
    folder=root_dir+".work/salvo/blast-"+str(OS.get_process_id())+"-"+str(Time.get_ticks_usec())+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    pid=OS.create_process(root_dir+".venv/bin/python",PackedStringArray(["-B",root_dir+"salvo_worker.py",folder,str(OS.get_process_id()),"--trial"]))
    if pid<=0:
        fail("未能启动本地墙体计算")
        return
    restart_after_load=not test
    if test:
        trial=load("res://blast/trial.gd").new()
        trial.begin(self)

func orbit():
    if in_battle:
        super.orbit()
        return
    cam.projection=Camera3D.PROJECTION_ORTHOGONAL
    cam.keep_aspect=Camera3D.KEEP_WIDTH
    cam.size=[34.,12.,8.][preset]/zoom
    var center=Vector3(0.,1.45,0.)
    cam.look_at_from_position(center+Vector3(sin(yaw)*cos(tilt),sin(tilt),cos(yaw)*cos(tilt))*17.,center,Vector3.UP)
    cam.far=54.
func camera(n):
    preset=n
    yaw=[.43,.32,.29][n]
    tilt=[.55,.34,.24][n]
    zoom=1.
    orbit()
func choose(n):
    profile=n
    mode(0 if n==0 else 1)
    plume.move(clock,profile)
    info()
func info():
    command_label.text="%s   /   %s    ·    %.2f 秒    ·    %d 次命中    %s"%[TAGS[profile],"交火" if in_battle else "%.1f 米视宽"%cam.size,clock,revision,"" if run else "暂停"]
    help_label.text="1 白模    2 引擎    3 模型    4 原版    空格 暂停    R 重放    S 慢放    V 镜头    拖动旋转    滚轮缩放    M 自选落点    B 交火    Esc 退出"
    if in_battle:help_label.text="右侧选择部署开战    ·    1–4 切换画面    R 重开本局    B 返回    Esc 退出"
    if speed<1.:command_label.text+="    ·    0.25 倍速"
    if not online:command_label.text=problem if problem!="" else "正在准备 07 号墙"
    elif not auto_salvo:command_label.text+="    ·    点墙开火"
    elif not test and not run and clock>4.9:command_label.text+="    ·    R 重新播放"
func start_round(choice,show_battle=false,reinforce=false,manual=false):
    left_order=reinforce
    clock=0.
    fired=0
    run=false
    log_events.clear()
    plume.volumes.clear()
    frame_events.clear()
    auto_salvo=not manual
    in_battle=false
    exercise.hide()
    if online:clear_wall()
    in_battle=show_battle
    cam.keep_aspect=Camera3D.KEEP_HEIGHT
    orbit()
    seed_gen.seed=8812
    profile=choice
    restart_after_load=true

func redeploy():
    if online:start_round(profile,true)

func activate_round():
    restart_after_load=false
    seed_gen.seed=8812
    choose(profile)
    exercise.reset()
    exercise.visible=in_battle
    if test or not in_battle:
        exercise.deploy(left_order)
        run=true
    info()

func read_mail():
    if problem!="":return
    if not OS.is_process_running(pid) or FileAccess.file_exists(folder+"error.txt"):
        fail("墙体计算异常 "+folder)
        return
    for k in 8:
        var path=folder+"e%d.json"%event_no
        if not FileAccess.file_exists(path):break
        var msg=JSON.parse_string(FileAccess.get_file_as_string(path))
        DirAccess.remove_absolute(path)
        event_no+=1
        if int(msg.epoch)==epoch:receive(msg)
    if online and restart_after_load:activate_round()

func on_deploy():
    run=true

func launch(cell,t):
    if cell.x<0 or cell.x>=384 or cell.y<0 or cell.y>=192:return
    fire(cell)
    air[-1].landing=t+travel
    fired+=1

func tick_to(target,precise=false):
    while auto_salvo and fired<SPOTS.size() and target+.000001>=HIT-travel+STEP*fired:
        var point=SPOTS[fired]
        launch(Vector2i(point[0],point[1]),HIT-travel+STEP*fired)
    for shot in air:
        if shot.landing<=target+.000001 and not shot.has("prediction") and precise:return false
    clock=target
    for shot in air:
        var remain=shot.landing-clock
        shot.tracer.visible=remain>0 and remain<.25
        shot.tracer.position=shot.pos+Vector3(.04,.74,22.)*maxf(remain,0.)
    # Resolve in simulation-time order, even when a frame contains several ticks.
    while true:
        var next_tick=(exercise.fight.tick+1)*.1 if exercise.playing else INF
        var due=air[0].landing if not air.is_empty() and air[0].has("prediction") else INF
        if minf(next_tick,due)>clock+.000001:break
        if due<=next_tick+.000001:
            var shot=air.pop_front()
            var previous=revision
            contact(shot)
            var event=frame_events.pop_back()
            event.at=clock
            event.expected=due
            event.tick=exercise.fight.tick
            event.seed=shot.seed
            if previous!=revision:
                var fx=fx_node.get_child(-1)
                plume.attach(fx,due,revision-1)
                var hash_state=HashingContext.new()
                hash_state.start(HashingContext.HASH_SHA256)
                hash_state.update(cells)
                event.solid=hash_state.finish().hex_encode()
            log_events.append(event)
        else:exercise.advance()
    plume.move(clock,profile)
    if in_battle:run=exercise.playing
    if not test and auto_salvo and not in_battle and clock>=5.15:run=false
    return true

func _process(dt):
    read_mail()
    if test:
        if in_battle:info()
        return
    if online:
        if in_battle:run=exercise.playing
        if run:tick_to(clock+minf(dt,.08)*speed)
    info()

func _unhandled_input(e):
    if test and not "--checkplay" in args:return
    if e is InputEventKey and e.pressed and not e.echo:
        if e.keycode==KEY_ESCAPE:get_tree().quit()
        if not online:return
        if e.keycode>=KEY_1 and e.keycode<=KEY_4:choose(e.keycode-KEY_1)
        match e.keycode:
            KEY_R:start_round(profile,in_battle)
            KEY_M:start_round(profile,false,false,auto_salvo)
            KEY_S:speed=.25 if speed==1. else 1.
            KEY_SPACE:
                if in_battle:exercise.pause_game()
                elif auto_salvo and clock>=5.15:start_round(profile)
                else:run=not run
            KEY_V:
                if not in_battle:camera((preset+1)%3)
            KEY_B:start_round(profile,not in_battle)
    if not online or in_battle:return
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_LEFT:
            if e.pressed:
                drag_begin=e.position
                moved=false
            elif dragging and not moved and not auto_salvo:
                launch(pick(e.position),clock)
                run=true
            dragging=e.pressed
        if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            zoom=clampf(zoom*(1.10 if e.button_index==MOUSE_BUTTON_WHEEL_UP else .90909),.5,3.)
            orbit()
    if e is InputEventMouseMotion and dragging:
        if e.position.distance_to(drag_begin)>4:moved=true
        if moved:
            yaw-=e.relative.x*.008
            tilt=clampf(tilt+e.relative.y*.007,.09,1.28)
            orbit()
