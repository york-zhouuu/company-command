extends "res://main.gd"

# Same camera, daylight, white material and rifle exercise as the original wall.
const FX=preload("res://impact_fx.gd")
const Chips=preload("res://fragments.gd")
const WIDTH=1536
const HEIGHT=768
const PATCH=384
var root_dir=ProjectSettings.globalize_path("res://../")
var folder:String
var pid:=-1
var sent:=0
var event_no:=1
var epoch:=0
var sequence:=0
var online:=false
var problem:=""
var test:=false
var rendering:=true
var early:=true
var loaded:=false
var degraded:=false
var startup:={}
var seed_gen=RandomNumberGenerator.new()
var res:=384
var travel:=.4
var revision:=0
var air:=[]
var shots:={}
var jobs:={}
var deadlines:={}
var patches:={}
var starts:={}
var cells:=PackedByteArray()
var ground_chips:=[]
var atlas:Image
var detail:ImageTexture
var decay:ImageTexture
var hud=preload("res://salvo_hud.gd").new()
var press_pos:=Vector2.ZERO
var moved:=false
var last_layer:=2
var notice:=""
var note_end:=0
var fx_node:=Node3D.new()
var trace:=StandardMaterial3D.new()
var last_patch:=""
var last_frame:=0
var current_job:=0
var frame_events:=[]
signal presented(event)

func _ready():
    test="--salvo-trial" in OS.get_cmdline_user_args()
    seed_gen.randomize()
    setup_stage()
    add_child(fx_node)
    trace.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    trace.albedo_color=Color(2.,1.36,.6)
    daylight=preload("res://daylight.gd").new()
    daylight.mats[0].set_shader_parameter("accumulated",true)
    layer=2
    exercise=preload("res://defense_view.gd").new()
    ui.add_child(exercise)
    exercise.setup(self)
    exercise.run_when_hidden=true
    ui.add_child(hud)
    hud.setup(self)
    get_viewport().size_changed.connect(orbit)
    orbit()
    RenderingServer.frame_post_draw.connect(post_draw)
    last_frame=Time.get_ticks_usec()
    folder=root_dir+".work/salvo/"+str(OS.get_process_id())+"-"+str(Time.get_ticks_usec())+"/"
    var py=root_dir+".venv/bin/python"
    if not FileAccess.file_exists(py) or DirAccess.make_dir_recursive_absolute(folder)!=OK:
        fail("无法启动本地实验，请检查 .venv 和目录权限")
        return
    var args=PackedStringArray(["-B",root_dir+"salvo_worker.py",folder,str(OS.get_process_id())])
    if test:args.append("--trial")
    pid=OS.create_process(py,args)
    if pid<=0:
        fail("本地计算进程启动失败")
        return
    prime_effects()
    if test:
        trial=preload("res://salvo_trial.gd").new()
        trial.run(self)
    else:send({"op":"activate"})

func prime_effects():
    # Build smoke and debris pipelines under the floor during initialization.
    var dust=FX.new()
    add_child(dust)
    dust.spawn(Vector3(0,-.88,.4),0,Time.get_ticks_usec())
    dust.set_process(false)
    dust.flash.light_energy=0.
    var stone=debris([180,90],12)
    stone.material_override=daylight.mats[2]
    stone.position.y=-.55
    add_child(stone)
    for n in 3:await RenderingServer.frame_post_draw
    dust.queue_free()
    stone.queue_free()

func _exit_tree():
    for shot in air:
        if shot.has("stone"):shot.stone.free()
    if pid>0 and OS.is_process_running(pid):send({"op":"stop"})

func fail(msg):
    if problem!="":return
    problem=msg
    online=false
    push_error(msg+" "+folder)
    if test:get_tree().quit(2)

func send(data):
    sent+=1
    data.epoch=epoch
    var tmp=folder+"q.tmp"
    var f=FileAccess.open(tmp,FileAccess.WRITE)
    if f==null:
        fail("无法写入本地请求")
        return
    f.store_string(JSON.stringify(data))
    f.close()
    if DirAccess.rename_absolute(tmp,folder+"q%d.json"%sent)!=OK:fail("请求提交失败")

func post_draw():
    last_frame=Time.get_ticks_usec()
    while not frame_events.is_empty():
        var e=frame_events.pop_front()
        e.draw_us=last_frame
        presented.emit(e)

func _process(_dt):
    if problem!="" or pid<1:return
    var now=Time.get_ticks_usec()
    if test and now-last_frame>4000000:
        fail("窗口停止绘制，复测取消")
        return
    if not OS.is_process_running(pid) or FileAccess.file_exists(folder+"error.txt"):
        fail("墙体进程已停止。请检查是否重复打开，详见实验日志")
        return
    for k in 8:
        var path=folder+"e%d.json"%event_no
        if not FileAccess.file_exists(path):break
        var msg=JSON.parse_string(FileAccess.get_file_as_string(path))
        DirAccess.remove_absolute(path)
        event_no+=1
        if msg==null:
            fail("无法读取返回数据")
            return
        if int(msg.epoch)==epoch:receive(msg)
        elif msg.has("file"):DirAccess.remove_absolute(folder+msg.file)
    if not online:return
    now=Time.get_ticks_usec()
    for shot in air:
        var remaining=(shot.due-now)*.000001
        shot.tracer.visible=remaining>0 and remaining<.25
        shot.tracer.position=shot.pos+Vector3(.04,.74,22.)*maxf(remaining,0.)
    while not air.is_empty() and now>=air[0].due and air[0].has("prediction"):
        contact(air.pop_front())

func load_geometry(file):
    var f=FileAccess.open(folder+file,FileAccess.READ)
    var data=[]
    for j in 8:data.append(f.get_buffer(f.get_32()))
    f.close()
    DirAccess.remove_absolute(folder+file)
    var mesh=ArrayMesh.new()
    if data[4].size()>0:
        var a=[]
        a.resize(Mesh.ARRAY_MAX)
        a[Mesh.ARRAY_VERTEX]=data[1].to_vector3_array()
        a[Mesh.ARRAY_NORMAL]=data[2].to_vector3_array()
        a[Mesh.ARRAY_TEX_UV]=data[3].to_vector2_array()
        a[Mesh.ARRAY_INDEX]=data[4].to_int32_array()
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
        a[Mesh.ARRAY_VERTEX]=data[5].to_vector3_array()
        a[Mesh.ARRAY_NORMAL]=data[6].to_vector3_array()
        a[Mesh.ARRAY_TEX_UV]=null
        a[Mesh.ARRAY_INDEX]=null
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
    var im=Image.create_from_data(WIDTH,HEIGHT,false,Image.FORMAT_RGBA8,data[7])
    im.generate_mipmaps()
    return {"solid":data[0],"mesh":mesh,"tex":ImageTexture.create_from_image(im)}

func read_image(file,w,h):
    var bytes=FileAccess.get_file_as_bytes(folder+file)
    DirAccess.remove_absolute(folder+file)
    return Image.create_from_data(w,h,false,Image.FORMAT_RGBA8,bytes)

func debris(cell,seed_value):
    var bits=Chips.new()
    var obj=MeshInstance3D.new()
    obj.mesh=bits.scatter(2,(float(cell[0])+.5)*Geo.PITCH-3.2,int(seed_value),270)
    return obj

func installed(state):
    cells=state.solid
    wall.mesh=state.mesh
    decay=state.tex
    if exercise.fight!=null and exercise.fight.result=="":
        exercise.fight.wall_changed(cells)
        exercise.sync()
    refresh()

func apply_atlas():
    if atlas.has_mipmaps():atlas.clear_mipmaps()
    atlas.generate_mipmaps()
    if detail==null:detail=ImageTexture.create_from_image(atlas)
    else:detail.update(atlas)
    daylight.mats[0].set_shader_parameter("detail_patch",detail)

func receive(msg):
    var now=Time.get_ticks_usec()
    match msg.kind:
        "online":
            for old in ground_chips:old.queue_free()
            ground_chips.clear()
            revision=msg.shots.size()
            for item in msg.shots:
                var stone=debris(item.cell,item.seed)
                add_child(stone)
                ground_chips.append(stone)
                if item.render and not item.has("sha"):jobs[int(item.v)]=now
            atlas=read_image(msg.file+".rgba",WIDTH,HEIGHT)
            apply_atlas()
            installed(load_geometry(msg.file+".bin"))
            online=true
            if revision>0:announce("已恢复 %d 个破口和 %d 块缓存"%[revision,int(msg.count)])
        "forecast","miss":
            var shot=shots[int(msg.seq)]
            shot.prediction=msg
            if msg.kind=="forecast":
                shot.state=load_geometry(msg.file)
                shot.stone=debris(shot.cell,shot.seed)
        "loaded":
            startup=msg.metrics
            loaded=true
        "start":
            current_job=int(msg.v)
            starts[int(msg.v)]={"at":now,"wait":msg.queue_ms}
        "degraded":
            degraded=true
            rendering=false
        "texture":
            var v=int(msg.v)
            current_job=0
            msg.received=now
            msg.image=read_image(msg.file,PATCH,PATCH)
            patches[v]=msg
            if v<=revision:accept_patch(v)

func contact(shot):
    var msg=shot.prediction
    shots.erase(shot.seq)
    shot.tracer.queue_free()
    var tick=Time.get_ticks_usec()
    var index=int(shot.cell[1])*Geo.NX+int(shot.cell[0])
    var hit=cells[index]!=0
    if int(msg.previous)!=revision or hit!=(msg.kind=="forecast"):
        fail("预报和墙体版本冲突，已拒绝变更。重开可恢复上次确认的墙面")
        return
    if not hit:
        announce("弹丸穿过了空洞，未产生新破损")
        frame_events.append({"kind":"miss","seq":shot.seq,"fire":shot.fire})
        return
    revision=int(msg.v)
    add_child(shot.stone)
    ground_chips.append(shot.stone)
    installed(shot.state)
    send({"op":"commit","v":revision})
    if msg.render:
        jobs[revision]=shot.fire
        deadlines[revision]=shot.due
    var fx=FX.new()
    fx_node.add_child(fx)
    fx.spawn(shot.pos,shot.seed,tick)
    frame_events.append({"kind":"hit","seq":shot.seq,"v":revision,"cell":shot.cell,"due":shot.due,
        "fire":shot.fire,"impact":tick,"box":msg.box,"removed":msg.removed,"overlap":msg.overlap,
        "cpu_ms":msg.cpu_ms,"flight":shot.flight,"render":msg.render})
    if patches.has(revision):accept_patch(revision)

func accept_patch(v):
    if not jobs.has(v):return
    var msg=patches[v]
    var mark=starts.get(v,{"at":msg.received,"wait":0})
    var loc=Vector2i(int(msg.box[0]),int(msg.box[1]))
    if atlas.has_mipmaps():atlas.clear_mipmaps()
    atlas.blit_rect_mask(msg.image,msg.image,Rect2i(0,0,PATCH,PATCH),loc)
    apply_atlas()
    var ahead=roundi((deadlines.get(v,msg.received)-msg.received)/1000.)
    var timing="提前 %d ms 就绪"%ahead if ahead>0 else "落地后 %d ms 就绪"%(-ahead)
    last_patch="第 %d 炮   ·   推理 %.0f ms   ·   %s"%[v,msg.info.inference_ms,timing] if deadlines.has(v) else "旧贴图已补齐"
    deadlines.erase(v)
    frame_events.append({"kind":"patch","v":v,"box":msg.box,"pixels":msg.pixels,"info":msg.info,
        "start":mark.at,"queue_ms":mark.wait,"received":msg.received,"sha":msg.sha})
    patches.erase(v)
    jobs.erase(v)
    starts.erase(v)

func fire(cell:Vector2i):
    if not online or cell.x<0:return
    sequence+=1
    var fire_time=Time.get_ticks_usec()
    var tracer=MeshInstance3D.new()
    var bolt=BoxMesh.new()
    bolt.size=Vector3(.032,.032,.49)
    bolt.material=trace
    tracer.mesh=bolt
    tracer.visible=false
    fx_node.add_child(tracer)
    var pos=Vector3((cell.x+.5)*Geo.PITCH-3.2,3.2-(cell.y+.5)*Geo.PITCH,.18)
    var shot={"seq":sequence,"cell":[cell.x,cell.y],"seed":seed_gen.randi_range(1,2147483646),
         "pos":pos,"tracer":tracer,"fire":fire_time,"flight":travel,"due":fire_time+roundi(travel*1e6)}
    air.append(shot)
    shots[sequence]=shot
    send({"op":"fire","seq":sequence,"cell":shot.cell,"seed":shot.seed,"resolution":res,
        "render":rendering,"early":early})

func clear_wall():
    if not online or in_battle:return
    epoch+=1
    online=false
    for shot in air:
        if shot.has("stone"):shot.stone.free()
    for fx in fx_node.get_children():fx.queue_free()
    air.clear()
    shots.clear()
    jobs.clear()
    deadlines.clear()
    patches.clear()
    starts.clear()
    frame_events.clear()
    current_job=0
    exercise.playing=false
    exercise.fight=null
    last_patch=""
    notice=""
    note_end=0
    send({"op":"reset"})

func defense_cells():return cells
func on_deploy():pass

func refresh():
    var real=layer!=0
    set_lighting(real)
    for i in wall.mesh.get_surface_count():
        wall.set_surface_override_material(i,daylight.mats[i] if real else white)
    for stone in ground_chips:stone.material_override=daylight.mats[2] if real else white
    daylight.mats[0].set_shader_parameter("decay",decay)
    daylight.mats[0].set_shader_parameter("patch_strength",.88 if layer==2 else 0.)
    daylight.yard.set_shader_parameter("damage",0.)
    floor_node.material_override=daylight.yard if real else null

func mode(value:int):
    layer=value
    if value>0:last_layer=value
    if online:refresh()

func switch_size():res=384 if res==256 else 256
func switch_time():
    if air.is_empty():
        travel=2.4 if travel==1.1 else (.4 if travel==2.4 else 1.1)

func battle():
    if not online:return
    in_battle=not in_battle
    exercise.visible=in_battle
    if in_battle and exercise.fight==null:exercise.reset()
    dragging=false
    panning=false
    orbit()

func announce(label):
    notice=label
    note_end=Time.get_ticks_msec()+1850

func pending_count():return jobs.size()

func battle_status():
    if exercise.fight!=null and not exercise.fight.events.is_empty():
        if exercise.fight.result!="":return exercise.fight.result
        return ("交火中" if exercise.playing else "暂停")+"  %.1f s"%(exercise.fight.tick*.1)
    return ("SDXS 未启用" if not rendering else ("SDXS 就绪" if loaded else "SDXS 加载中"))

func message():
    if problem!="":return problem
    if not online:return "正在恢复墙面"
    if degraded:return "SDXS 暂不可用，墙体和基础损伤继续更新。重启后重试"
    if Time.get_ticks_msec()<note_end:return notice
    if not air.is_empty():
        var left=maxf(0.,(air[0].due-Time.get_ticks_usec())*.000001)
        return "弹丸飞行中   ·   距命中 %.2f 秒    /    %s"%[left,"贴图已就绪，等待命中" if patches.size()>0 else "正在预计算"]
    if not jobs.is_empty():
        var v=jobs.keys()[0]
        return "破口已生效   ·   第 %d 炮%s   ·   已等 %.1f 秒"%[v,"生成中" if v==current_job else "排队中",(Time.get_ticks_usec()-jobs[v])*.000001]
    if last_patch!="":return last_patch+"    /    可以继续射击"
    return "点击砖面选择落点    /    旧破口与贴图将保留"

func pick(pos):
    var origin=cam.project_ray_origin(pos)
    var dir=cam.project_ray_normal(pos)
    if absf(dir.z)<.001:return Vector2i(-1,-1)
    var dist=((.18 if dir.z<0 else -.18)-origin.z)/dir.z
    var pt=origin+dist*dir
    if dist<=0 or absf(pt.x)>=3.2 or pt.y<=0. or pt.y>=3.2:return Vector2i(-1,-1)
    return Vector2i(floori((pt.x+3.2)/Geo.PITCH),floori((3.2-pt.y)/Geo.PITCH))

func _unhandled_input(e):
    if e is InputEventKey and e.pressed and not e.echo:
        match e.keycode:
            KEY_1,KEY_2,KEY_3:mode(e.keycode-KEY_1)
            KEY_SPACE:mode(last_layer if layer==0 else 0)
            KEY_F:mode(1 if layer==2 else 2)
            KEY_C:switch_size()
            KEY_B:battle()
            KEY_R,KEY_V:super._unhandled_input(e)
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_LEFT:
            if e.pressed:
                press_pos=e.position
                moved=false
            elif dragging and not moved and e.position.distance_to(press_pos)<5.:
                fire(pick(e.position))
            dragging=e.pressed
        elif not in_battle:super._unhandled_input(e)
    if e is InputEventMouseMotion and not in_battle:
        if dragging and e.position.distance_to(press_pos)>=5.:moved=true
        if moved or panning:super._unhandled_input(e)
