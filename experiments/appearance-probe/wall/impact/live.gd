extends Control
# Three sampled viewports. The fourth displays a live copy of B plus one returned camera rectangle.
const Street=preload("res://impact/street.gd")
const Fight=preload("res://street/alley.gd")
const PANEL=Vector2i(960,576)
const PATCH=Rect2i(223,144,384,320)
const ORIGIN=[Vector2(0,72),Vector2(960,72),Vector2(0,720),Vector2(960,720)]
const NAMES=["粮店","木工作坊"]
const HIT=1.20
const STOP=1.59
var args=OS.get_cmdline_user_args()
var batch="--run" in args
var film="--film" in args
var enabled=not "--engine" in args
var fast="--rush" in args
var motion="--motion" in args
var was_moving=false
var moving=false
var windowed=not batch or "--window" in args
var market=int("--wood" in args)
var x=0.0
var rot=.43
var pid=-1
var folder=""
var root_dir=""
var areas=[]
var scenes=[]
var labels=[]
var patch=TextureRect.new()
var banner
var footer
var assets
var loaded=false
var fault=""
var start_us=0
var epoch=0
var revision=0
var phase=-1
var drop=0.
var ready_at=0.
var clock=0.
var speed=0.
var waiting=false
var queued={}
var inflight={}
var show_log={}
var shown={}
var recipe="category" if "--category" in args else "stock"
var history=not "--single" in args and recipe=="stock"
var steps=2 if "--quick" in args else 4
var previous=0
var calls=[]
var timings=[]
var events=[]
var battle
var captures=[]
var cap_threads=[]
var last_film=-1.
var warmed=0
var serial=0
var done=false
var pair_idx=0
var series=["gpu2","nogpu2","nogpu3","gpu3"]
var next_fps=0
var count_fps=0
var launched=Time.get_ticks_usec()
var fight_alt=false

func seconds():return (Time.get_ticks_usec()-start_us)/1e6
func has(name):return FileAccess.file_exists(folder+name)
func read_json(name):return JSON.parse_string(FileAccess.get_file_as_string(folder+name))
func write_json(name,value):
    var f=FileAccess.open(folder+name+".tmp",FileAccess.WRITE)
    f.store_string(JSON.stringify(value))
    f.close()
    var err=DirAccess.rename_absolute(folder+name+".tmp",folder+name)
    if err!=OK:push_error("Cannot publish "+name)
func label_at(p,px,color):
    var l=Label.new()
    l.position=p
    l.add_theme_font_size_override("font_size",px)
    l.add_theme_color_override("font_color",Color(color))
    add_child(l)
    return l
func _ready():
    Engine.max_fps=60
    if windowed:
        get_window().title="临街 12 号    /    卡车撞店 · 本机实时推理"
        get_window().content_scale_size=Vector2i(1920,1344)
        get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_VIEWPORT
        get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP
    if "--left" in args:x=-.54
    if "--right" in args:x=.54
    if "--reinforce" in args:fight_alt=true
    root_dir=ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")+"/"
    folder=root_dir+".work/impact/"+str(OS.get_process_id())+"-"+str(Time.get_unix_time_from_system()).replace(".","")+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    if film:DirAccess.make_dir_recursive_absolute(folder+"film")
    print("IMPACT ",folder)
    if enabled:
        pid=OS.create_process(root_dir+".klein/bin/python",["-B",root_dir+"impact_worker.py",folder,str(OS.get_process_id())])
        if pid<0:fault="模型进程启动失败"
    else:loaded=true
    var bg=ColorRect.new()
    bg.color=Color("101b24")
    bg.size=Vector2(1920,1344)
    add_child(bg)
    assets=Street.prepare()
    for i in 4:
        if i<3:
            var v=SubViewport.new()
            v.own_world_3d=true
            v.size=PANEL
            v.msaa_3d=Viewport.MSAA_4X
            v.render_target_update_mode=SubViewport.UPDATE_ALWAYS
            add_child(v)
            var block=Street.new()
            v.add_child(block)
            block.create(assets,i)
            areas.append(v)
            scenes.append(block)
        var panel=TextureRect.new()
        panel.texture=areas[i if i<3 else 1].get_texture()
        panel.position=ORIGIN[i]
        panel.size=PANEL
        add_child(panel)
        var l=label_at(ORIGIN[i]+Vector2(26,-54),27,["c6d2dd","d6e2e7","98d7ba","ffd295"][i])
        l.text=["A    白模      /      几何与接触位置","B    基础资产      /      模型实际看到的现场","C    纯引擎      /      加入店内货物、车辆细节与残片","D    本地模型"][i]
        labels.append(l)
    patch.visible=false
    patch.position=ORIGIN[3]+Vector2(PATCH.position)
    patch.size=PATCH.size
    patch.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    patch.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var edge=ShaderMaterial.new()
    edge.shader=preload("res://impact/edge.gdshader")
    patch.material=edge
    add_child(patch)
    banner=label_at(Vector2(516,19),24,"ffd295")
    footer=label_at(Vector2(24,1297),24,"a8c6ce")
    for view in scenes:
        view.reset(market,x)
        view.advance(0,x,6.,0.)
    if not windowed:get_tree().sampled.connect(after_draw)
    else:RenderingServer.frame_post_draw.connect(after_draw)
    ui()

func ui():
    var state="就绪" if loaded else "加载本地模型"
    if start_us:
        state=["车辆接近","撞入店铺","二楼局部坍塌"][phase]
    if fault!="":state="故障  "+fault.left(30)
    var tag="基础画面"
    if not enabled:tag="关闭推理"
    elif patch.visible:tag="已显示   ·   #%d   /   推理 %.2f 秒"%[shown.id,shown.model_ms/1000.]
    elif waiting or not queued.is_empty() or not inflight.is_empty():tag="推理中   /   仍显示 B"
    elif phase>0:tag="现场变化中   /   显示 B"
    var prompt_name="店名" if recipe=="category" else ("品类 + 前图" if history and phase==2 and previous else "品类")
    labels[3].text="D    Klein 4B    /    "+prompt_name+"     ·     "+tag
    banner.text="%s    /    %s    %05.2f s"%[NAMES[market],state,clock]
    if motion:labels[3].text+="  ·  即时取图"
    if batch:
        footer.text="临街 12 号      ·      视宽 34 米       /       %s      ·      现场时钟     %.2f s      ·      右下角等本机推理完成后更新"%["快速坍塌" if fast else "分阶段坍塌",clock]
    else:
        footer.text="空格 发车 / 重开     1 粮店     2 木工坊     ← → 落点 %.1fm     F 快塌 %s     V 换机位     T 提示词     H 前图 %s     Q %d 步     M 即时     Esc 退出     %.0f FPS"%[x,"开" if fast else "关","开" if history else "关",steps,speed]

func begin():
    epoch+=1
    previous=0
    drop=2.30 if fast else 7.20
    if "--long" in args:drop=10.8
    ready_at=drop+.83
    phase=-1
    queued={}
    shown={}
    show_log={}
    patch.visible=false
    battle=Fight.new(assets.frames[0][1])
    battle.command(fight_alt)
    for view in scenes:
        view.reset(market,x)
        view.camera(rot)
    clock=0.
    start_us=Time.get_ticks_usec()
    advance()

func advance():
    var n=0 if clock<HIT else (1 if clock<drop else 2)
    var d=maxf(0.,STOP-clock)
    var arrival=3.6*maxf(0.,HIT-clock)+minf(.702,d*d*4.61538)
    var fall=clampf((clock-drop)/.83,0.,1.)
    fall*=fall
    moving=(n==1 and clock<STOP) or (n==2 and clock<ready_at)
    if motion and n>0 and (moving or was_moving):
        revision+=1
        waiting=enabled
        patch.visible=false
        shown={}
        show_log={}
    was_moving=moving
    if n!=phase:
        revision+=1
        phase=n
        patch.visible=false
        shown={}
        show_log={}
        queued={}
        waiting=n>0 and enabled
        events.append({"epoch":epoch,"phase":n,"revision":revision,"t":clock,"x":x,"yaw":rot})
        battle.wall_changed(assets.frames[n][1])
    for view in scenes:view.advance(phase,x,arrival,fall)
    while battle.tick<floori(clock*10.) and battle.result=="":battle.step()

func poll():
    if not enabled or fault!="":return
    if has("error.json"):
        fault=str(read_json("error.json").message)
    elif pid>0 and not OS.is_process_running(pid):fault="模型进程退出"
    if fault!="":
        push_error(fault)
        if batch:get_tree().quit(2)
        return
    if not loaded and has("ready.json"):
        loaded=true
        print("KLEIN ",read_json("ready.json"))
    if not inflight.is_empty():
        var name=str(inflight.id)+"-done.json"
        if has(name):
            var res=read_json(name)
            res.arrival_us=Time.get_ticks_usec()
            res.received=seconds()
            res.status="expired"
            if res.revision==revision and res.epoch==epoch:
                var im=Image.load_from_file(folder+str(inflight.id)+"-out.png")
                if im and im.get_size()==PATCH.size:
                    patch.texture=ImageTexture.create_from_image(im)
                    patch.visible=true
                    shown=res
                    show_log=res
                    res.status="submitted"
            print("RETURN ",inflight.id,"  ",res.status,"  ",res.model_ms)
            calls.append(res)
            inflight={}
    dispatch()

func dispatch():
    if not queued.is_empty() and inflight.is_empty() and fault=="":
        inflight=queued
        queued={}
        inflight.dispatched_us=Time.get_ticks_usec()
        write_json("job.json",inflight)
        print("SEND ",inflight.id,"  t=",inflight.sample)

func capture():
    waiting=false
    serial+=1
    var t=Time.get_ticks_usec()
    var frame=areas[1].get_texture().get_image().get_region(PATCH)
    var rc=frame.save_png(folder+str(serial)+"-in.png")
    if rc!=OK:
        fault="现场读取失败"
        return
    queued={"moving":moving,"id":serial,"epoch":epoch,"revision":revision,"stage":phase,"shop":market,"seed":8931,
        "recipe":recipe,"previous":previous if history and phase==2 else 0,
        "sample_us":t,"sample":(t-start_us)/1e6,"x":x,"yaw":rot,"steps":steps,"w":PATCH.size.x,"h":PATCH.size.y}
    dispatch()

func _process(_delta):
    if done:return
    if start_us:
        clock=seconds()
        advance()
    poll()
    if not start_us and batch and loaded and warmed>20:begin()
    if not start_us and batch and Time.get_ticks_usec()-launched>60000000:get_tree().quit(3)
    ui()

func save_still(key):
    get_viewport().get_texture().get_image().save_png(folder+key+".png")
func jpg(im,path):im.save_jpg(path,.95)
func after_draw():
    if done:return
    warmed+=1
    if not start_us:return
    var now=Time.get_ticks_usec()
    var at=(now-start_us)/1e6
    if batch:timings.append(at)
    if not show_log.is_empty():
        if show_log.stage==1:previous=int(show_log.id)
        show_log.status="drawn"
        show_log.drawn=at
        show_log.delay_ms=(now-show_log.sample_us)/1000.
        show_log.event_ms=(at-(HIT if phase==1 else drop))*1000.
        print("DRAW ",shown.id," at ",at," / ",shown.delay_ms," ms")
        show_log={}
        if film:save_still("show"+str(phase))
    if waiting:
        if motion:
            if inflight.is_empty():capture()
        elif clock>=(STOP if phase==1 else ready_at):capture()
    if film and (last_film<0 or at-last_film>=1./21.):
        var im=get_viewport().get_texture().get_image()
        var path=folder+"film/%05d.jpg"%captures.size()
        cap_threads.append(WorkerThreadPool.add_task(jpg.bind(im,path)))
        captures.append(at)
        last_film=at
    count_fps+=1
    if now>=next_fps:
        speed=count_fps
        count_fps=0
        next_fps=now+1000000
    if batch and at>=(drop+8.0 if not fast else 13.5):
        done=true
        call_deferred("finish")

func finish():
    for task in cap_threads:WorkerThreadPool.wait_for_task_completion(task)
    while battle.result=="":battle.step()
    var key=series[pair_idx] if "--pairs" in args else "run"
    write_json(key+".json",{"type":market,"fast":fast,"x":x,"yaw":rot,"enabled":enabled,"film":film,
        "events":events,"timings":timings,"captures":captures,"calls":calls,"battle":battle.evidence(),
        "pending":inflight,"queued":queued,"rect":[PATCH.position.x,PATCH.position.y,PATCH.size.x,PATCH.size.y]})
    print("END ",key," ",folder," frames ",timings.size(),"  calls ",calls.size(),"  losses ",battle.evidence().deaths)
    if "--pairs" in args and pair_idx<series.size()-1:
        pair_idx+=1
        enabled=series[pair_idx].begins_with("gpu")
        events=[]
        calls=[]
        timings=[]
        warmed=0
        start_us=0
        launched=Time.get_ticks_usec()
        done=false
        return
    get_tree().quit()

func _unhandled_key_input(e):
    if not e.pressed or e.echo:return
    if e.keycode==KEY_ESCAPE:get_tree().quit();return
    if batch:return
    if not loaded and fault=="":return
    match e.keycode:
        KEY_1:market=0
        KEY_2:market=1
        KEY_LEFT:x=maxf(-.6,x-.3)
        KEY_RIGHT:x=minf(.6,x+.3)
        KEY_F:fast=not fast
        KEY_M:motion=not motion
        KEY_Q:steps=6-steps
        KEY_T:
            recipe="stock" if recipe=="category" else "category"
            history=recipe=="stock"
        KEY_H:
            history=not history
            if history:recipe="stock"
        KEY_V:
            previous=0
            rot=.12 if rot>.2 else .43
            for view in scenes:view.camera(rot)
            if start_us:
                revision+=1
                waiting=phase>0 and enabled
                shown={}
                show_log={}
                queued={}
                patch.visible=false
            return
        KEY_SPACE:pass
        _:return
    begin()
func _exit_tree():
    if not batch and not folder.is_empty():
        write_json("live.json",{"events":events,"calls":calls,"error":fault})
    if pid>0:FileAccess.open(folder+"stop",FileAccess.WRITE).close()
