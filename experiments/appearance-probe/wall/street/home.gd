extends Node3D
const Block=preload("res://street/block.gd")
const PATH="res://../views/street/"
const WALL=preload("res://street/surface.gdshader")
const PLUME=preload("res://street/plume.gdshader")
const SIZES=[34.,62.,16.]
const STAGES=["完整","炮击","火灾","降雨"]
const MODES=["白模","基础材质","局部细节","区域重绘"]
var meshes=[]
var surfaces=[]
var house=MeshInstance3D.new()
var street=MeshInstance3D.new()
var mat=ShaderMaterial.new()
var surroundings=ShaderMaterial.new()
var flames=ShaderMaterial.new()
var smoke=ShaderMaterial.new()
var weather=ColorRect.new()
var sparks=Node3D.new()
var illumination=[]
var cam=Camera3D.new()
var key=DirectionalLight3D.new()
var fill=DirectionalLight3D.new()
var stage=0
var mode=1
var size_idx=0
var clock=0.
var freeze=false
var orbit=.43
var angle=.55
var span=34.
var empty
var lut={}
var args=OS.get_cmdline_user_args()
var exercise=preload("res://street/fight.gd").new()
var hud=CanvasLayer.new()
var top=Label.new()
var help=Label.new()
var bench=false
var silent=false
var cache={}
var test

func load_map(file):
    if not lut.has(file):
        var im=Image.load_from_file(file)
        assert(im!=null and not im.is_empty(),file)
        im.generate_mipmaps()
        lut[file]=ImageTexture.create_from_image(im)
    return lut[file]

func world():
    Engine.max_fps=60
    var env=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("889398")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("cdd8ef")
    env.ambient_light_energy=.49
    env.tonemap_mode=Environment.TONE_MAPPER_ACES
    env.ssao_enabled=true
    env.ssao_radius=.91
    env.ssao_intensity=3.4
    env.ssao_power=1.6
    env.ssao_light_affect=.76
    cam.environment=env
    add_child(cam)
    cam.projection=Camera3D.PROJECTION_ORTHOGONAL
    cam.keep_aspect=Camera3D.KEEP_WIDTH
    cam.far=180
    key.rotation_degrees=Vector3(-44,-46,0)
    key.light_color=Color("ffeacf")
    key.light_energy=1.20
    key.shadow_enabled=true
    key.directional_shadow_max_distance=96
    key.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
    key.shadow_normal_bias=.58
    key.shadow_blur=1.5
    add_child(key)
    fill.rotation_degrees=Vector3(-20,117,0)
    fill.light_color=Color("c4daee")
    fill.light_energy=.27
    add_child(fill)
    var maker=Block.new()
    for k in 3:meshes.append(maker.dwelling(k))
    meshes.append(meshes[2])
    for k in 4:surfaces.append(load_map(PATH+"maps/base%d.png"%k))
    street.mesh=maker.street()
    var blank=Image.create(4,4,false,Image.FORMAT_RGBA8)
    blank.fill(Color(0,0,0,0))
    empty=ImageTexture.create_from_image(blank)
    for m in [mat,surroundings]:
        m.shader=WALL
        for pair in [["grain","gravel_concrete_03_Diffuse"],["grain_n","gravel_concrete_03_nor_gl"],["dust","gravel_ground_01_Diffuse"],["brick","brick_wall_006_Diffuse"]]:
            m.set_shader_parameter(pair[0],load_map("res://data/daylight/"+pair[1]+".jpg"))
        for i in range(1,4):m.set_shader_parameter("patch%d"%i,empty)
        m.set_shader_parameter("substrate",surfaces[0])
    mat.set_shader_parameter("hero",true)
    house.material_override=mat
    street.material_override=surroundings
    add_child(house)
    add_child(street)
    var overlay=CanvasLayer.new()
    add_child(overlay)
    weather.material=ShaderMaterial.new()
    weather.material.shader=preload("res://street/drizzle.gdshader")
    weather.mouse_filter=Control.MOUSE_FILTER_IGNORE
    overlay.add_child(weather)
    weather.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(sparks)
    flames.shader=PLUME
    smoke.shader=PLUME
    flames.set_shader_parameter("flame",true)
    var rng=RandomNumberGenerator.new()
    rng.seed=87104
    for i in 34:
        var fire=i<22
        var obj=MeshInstance3D.new()
        var rect=QuadMesh.new()
        rect.size=Vector2(1.73,2.70)*rng.randf_range(.58,1.23) if fire else Vector2.ONE*(2.98+.23*(i-22))
        obj.mesh=rect
        obj.material_override=flames if fire else smoke
        sparks.add_child(obj)
        obj.set_instance_shader_parameter("phase",rng.randf_range(0.,12.))
        var y=7.28 if i<9 else (3.53 if i<16 else .89)
        obj.position=Vector3(rng.randf_range(-1.26,1.72),y+rng.randf_range(-.34,.31),rng.randf_range(-1.77,-.41))
        if not fire:obj.position=Vector3(.15+(i-22)*.17+rng.randf_range(-.51,.48),7.61+(i-22)*.47,-1.+rng.randf_range(-.78,.38))
    for h in [1.7,4.24,7.16]:
        var light=OmniLight3D.new()
        light.light_color=Color("ff791c")
        light.position=Vector3(-.041,h,.28)
        light.omni_range=4.5
        sparks.add_child(light)
        illumination.append(light)
    add_child(hud)
    hud.layer=3
    hud.add_child(exercise)
    exercise.setup(self)
    for l in [top,help]:
        hud.add_child(l)
        var style=StyleBoxFlat.new()
        style.bg_color=Color("0f1c22ed")
        style.set_content_margin_all(12)
        style.set_corner_radius_all(7)
        l.add_theme_stylebox_override("normal",style)
        l.add_theme_font_override("font",exercise.font)
        l.add_theme_font_size_override("font_size",17)
        l.modulate=Color("f3f3dd")
    top.position=Vector2(20,16)
    help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
    help.position=Vector2(20,734)
    camera_at(0)

func camera_at(idx):
    size_idx=idx
    span=SIZES[idx]
    orbit=.43 if idx!=2 else .23
    angle=.55 if idx!=2 else .268
    project()

func project():
    var center=Vector3(2.2,2.64,-1.85) if span>20. else Vector3(1.99,3.58,-.87)
    if exercise.visible:center=Vector3(1.7,1.65,-.59)
    cam.size=span
    cam.position=center+Vector3(sin(orbit)*cos(angle),sin(angle),cos(orbit)*cos(angle))*65.
    cam.look_at(center)
    exercise.queue_redraw()

func defense_cells():return meshes[stage][1]
func on_deploy():pass

func change(s):
    if bench and test!=null:test.update_stage(s)
    stage=s
    house.mesh=meshes[s][0]
    mat.set_shader_parameter("substrate",surfaces[s])
    for m in [mat,surroundings]:m.set_shader_parameter("stage",stage)
    key.light_energy=.48 if s==3 else 1.20
    key.light_color=Color("d6e4f9" if s==3 else "ffeacf")
    cam.environment.ambient_light_energy=.76 if s==3 else .49
    if exercise.fight!=null:exercise.fight.wall_changed(defense_cells())
    refresh()

func refresh():
    weather.visible=stage==3 and not silent
    sparks.visible=stage==2 and not silent
    mat.set_shader_parameter("white",mode==0)
    for k in range(1,4):mat.set_shader_parameter("patch%d"%k,cache.get(mode*10+k,empty) if k<=stage and mode>=2 else empty)
    top.text="街巷  12     /     %s      ·      %s      /      视宽 %.0f 米"%[STAGES[stage],MODES[mode],span]
    help.text="1–4  材质     ← →  阶段     V  镜头     拖动旋转     滚轮缩放     B  守街演练     Tab  隐藏界面"
    if exercise.visible:help.text="裁判视角     1–4  材质     V  镜头     B  返回建筑     /     炮击 → 火灾 → 降雨，按战斗时钟推进"
    if bench:help.text="本机实测中     /     保持窗口可见，测试结束后自动退出"

func draw_fx():
    if stage==2:
        for m in [flames,smoke]:m.set_shader_parameter("clock",clock)
        for light in illumination:light.light_energy=2.35+sin(clock*11.)*.38+sin(clock*6.)*.35
    if stage==3:
        weather.material.set_shader_parameter("clock",clock)
        surroundings.set_shader_parameter("clock",clock)

func upload(mode_id,k,file):
    var buf=FileAccess.get_file_as_bytes(file)
    assert(buf.size()==384*384*4)
    var im=Image.create_from_data(384,384,false,Image.FORMAT_RGBA8,buf)
    im.generate_mipmaps()
    cache[mode_id*10+k]=ImageTexture.create_from_image(im)

func load_saved():
    for k in range(1,4):
        for m in [2,3]:
            var f=PATH+"samples/%d_%d.rgba"%[k,m]
            upload(m,k,f)

func _ready():
    get_window().title="连队指挥 · 临街民房对照"
    bench="--bench" in args
    if bench or "--photos" in args:
        get_window().content_scale_size=Vector2i(1280,820)
        get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_VIEWPORT
    world()
    change(0)
    if bench:
        test=load("res://street/timing.gd").new()
        test.run(self)
    else:
        load_saved()
        mode=3
        change(1)
        if "--photos" in args:photograph()

func _process(dt):
    if not freeze:clock+=dt
    draw_fx()
    if bench and test!=null:test.poll()

func grab(file):
    for i in 5:await RenderingServer.frame_post_draw
    var image=get_viewport().get_texture().get_image()
    var err=image.save_png(file)
    assert(err==OK)
    assert(image.get_size()==Vector2i(1280,820))
    print("saved ",file," ",image.get_size())

func photograph():
    hud.hide()
    freeze=true
    clock=1.176
    var base=PATH+"shots/"
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(base))
    for v in [0,1,2]:
        camera_at(v)
        for k in 4:
            change(k)
            draw_fx()
            for m in [0,1,2,3]:
                mode=m
                refresh()
                await grab(base+"%d_%d_%d.png"%[v,k,m])
            silent=true
            refresh()
            key.light_energy=0.
            fill.light_energy=0.
            cam.environment.ambient_light_energy=0.
            for material in [mat,surroundings]:material.set_shader_parameter("matte",true)
            await grab(base+"%d_%d_mask.png"%[v,k])
            for material in [mat,surroundings]:material.set_shader_parameter("matte",false)
            fill.light_energy=.27
            silent=false
    get_tree().quit()

func _unhandled_input(e):
    if bench or freeze:return
    if e is InputEventKey and e.pressed and not e.echo:
        match e.keycode:
            KEY_1,KEY_2,KEY_3,KEY_4:mode=e.keycode-KEY_1
            KEY_LEFT,KEY_RIGHT:
                if not exercise.visible:change(posmod(stage+(1 if e.keycode==KEY_RIGHT else -1),4))
            KEY_V:camera_at((size_idx+1)%3)
            KEY_TAB:hud.visible=not hud.visible
            KEY_B:
                exercise.visible=not exercise.visible
                hud.show()
                exercise.playing=false
                if exercise.visible:exercise.reset()
                camera_at(0)
        refresh()
    if e is InputEventMouseMotion and e.button_mask&MOUSE_BUTTON_MASK_LEFT:
        orbit=clampf(orbit-e.relative.x*.006,-1.11,1.15)
        angle=clampf(angle+e.relative.y*.004,.12,1.24)
        project()
    if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
        span=clampf(span*(.92 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.09),12.,64.)
        project()
        refresh()
