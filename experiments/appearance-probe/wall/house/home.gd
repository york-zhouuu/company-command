extends Node3D
const Form=preload("res://house/form.gd")
const Block=preload("res://street/block.gd")
const PATH="res://../views/house/"
const MODES=["白模","七种基础色","有人居住 · 指定外观","空置二十年 · 指定外观","有人居住 · 只给背景","空置二十年 · 只给背景"]
const STYLES=["white","base","home","empty","short_home","short_empty"]
const SOURCES=[["home","strict"],["empty","slate"],["home","brief"],["empty","brief"]]
const VIEWS=["street","near","rear","cross"]
var form=Form.new()
var cells=form.cells()
var cam=Camera3D.new()
var key=DirectionalLight3D.new()
var fill=DirectionalLight3D.new()
var house=MeshInstance3D.new()
var street=MeshInstance3D.new()
var mat=ShaderMaterial.new()
var surroundings=ShaderMaterial.new()
var lut={}
var hud=CanvasLayer.new()
var exercise=preload("res://house/watch.gd").new()
var top=Label.new()
var help=Label.new()
var span=34.
var orbit=.43
var angle=.55
var mode=2
var viewpoint=0
var benchmark
var args=OS.get_cmdline_user_args()

# Street lighting and road match the previous experiment.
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
    street.mesh=Block.new().street()
    surroundings.shader=preload("res://street/surface.gdshader")
    for pair in [["grain","gravel_concrete_03_Diffuse"],["grain_n","gravel_concrete_03_nor_gl"],["dust","gravel_ground_01_Diffuse"],["brick","brick_wall_006_Diffuse"]]:
        surroundings.set_shader_parameter(pair[0],load_map("res://data/daylight/"+pair[1]+".jpg"))
    street.material_override=surroundings
    add_child(street)
    house.mesh=form.build()
    house.material_override=mat
    mat.shader=preload("res://house/paint.gdshader")
    mat.set_shader_parameter("base",Form.CENTER)
    for back in [false,true]:
        var basis=Basis.looking_at(-form.view_dir(back),Vector3.UP)
        if not back:mat.set_shader_parameter("across",basis.x/Form.SPAN)
        mat.set_shader_parameter("up_rear" if back else "up_front",basis.y/(Form.SPAN*640./768.))
    add_child(house)
    for p in SOURCES:
        for side in ["front","back"]:load_map(raw_path(p,side))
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
func raw_path(style,side):
    return PATH+"raw/%s_%s_%s.png"%[style[0],side,style[1]]

func defense_cells():return cells
func on_deploy():pass

func switch_to(i):
    mode=i
    mat.set_shader_parameter("mode",mode)
    if i>=2:
        var source=SOURCES[i-2]
        mat.set_shader_parameter("recto",load_map(raw_path(source,"front")))
        mat.set_shader_parameter("verso",load_map(raw_path(source,"back")))
    labels()

func labels():
    top.text="临街民房    /    %d    %s     ·     视野宽 %.1f 米"%[mode+1,MODES[mode],span]
    help.text="1 白模    2 基础色    3 / 4 指定外观    5 / 6 只给背景      V 换机位    拖动旋转    滚轮缩放    G 街景    B %s    Esc 退出"%("收起演练" if exercise.visible else "守楼演练")

func camera_at(v):
    viewpoint=v
    orbit=[.43,.55,PI+.55,-.68][v]
    angle=[.55,.385,.43,.495][v]
    span=[34.,21.,22.,23.][v]
    project()

func project():
    var center=Vector3(2.2,2.64,-1.85) if viewpoint==0 else Form.CENTER
    if exercise.visible:center=Vector3(1.7,1.65,-.59)
    cam.size=span
    cam.position=center+Vector3(sin(orbit)*cos(angle),sin(angle),cos(orbit)*cos(angle))*65.
    cam.look_at(center)
    exercise.queue_redraw()
    labels()

func battle():
    if exercise.visible:
        exercise.hide()
    else:
        if exercise.fight==null:exercise.reset()
        exercise.show()
        street.show()
    camera_at(0)

func _unhandled_input(event):
    if "--photos" in args or "--trial" in args:return
    if event is InputEventKey and event.pressed and not event.echo:
        if event.keycode>=KEY_1 and event.keycode<=KEY_6:switch_to(event.keycode-KEY_1)
        match event.keycode:
            KEY_ESCAPE:get_tree().quit()
            KEY_V:camera_at((viewpoint+1)%VIEWS.size())
            KEY_G:street.visible=not street.visible
            KEY_B:battle()
    elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
        orbit-=event.relative.x*.008
        angle=clampf(angle+event.relative.y*.005,.16,1.24)
        project()
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index==MOUSE_BUTTON_WHEEL_UP:span=maxf(14.,span/1.10)
        if event.button_index==MOUSE_BUTTON_WHEEL_DOWN:span=minf(64.,span*1.10)
        project()

func _ready():
    get_window().title="连队指挥 · 整栋民房外观试验"
    if "--photos" in args or "--trial" in args:
        get_window().content_scale_size=Vector2i(1280,820)
        get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_VIEWPORT
    world()
    switch_to(2)
    camera_at(0)
    if "--photos" in args:photograph()

func grab(file):
    for i in 5:await RenderingServer.frame_post_draw
    var image=get_viewport().get_texture().get_image()
    var err=image.save_png(PATH+"play/"+file+".png")
    assert(err==OK and image.get_size()==Vector2i(1280,820))

func photograph():
    hud.hide()
    for v in VIEWS.size():
        camera_at(v)
        for i in STYLES.size():
            switch_to(i)
            await grab(VIEWS[v]+"_"+STYLES[i])
        for material in [mat,surroundings]:material.set_shader_parameter("matte",true)
        for light in [key,fill]:light.visible=false
        cam.environment.ambient_light_energy=0.
        await grab(VIEWS[v]+"_mask")
        for light in [key,fill]:light.visible=true
        cam.environment.ambient_light_energy=.49
        for material in [mat,surroundings]:material.set_shader_parameter("matte",false)
    hud.show()
    camera_at(0)
    switch_to(2)
    await grab("controls")
    battle()
    var records={}
    for i in STYLES.size():
        switch_to(i)
        var pair=[]
        for reserve in [false,true]:
            exercise.items[3].pressed.emit()
            exercise.items[int(reserve)].pressed.emit()
            while exercise.playing:exercise.advance()
            var evidence=exercise.fight.evidence()
            assert(not evidence.central_sight)
            pair.append(evidence)
            if i==2:await grab("reinforce" if reserve else "hold")
        if i>0:assert(pair==records.white)
        records[STYLES[i]]=pair
    FileAccess.open(PATH+"play/fight.json",FileAccess.WRITE).store_string(JSON.stringify(records,"  ")+"\n")
    print("Six surfaces, two deployments: ",records.white[0].result,records.white[0].deaths," / ",records.white[1].result,records.white[1].deaths)
    get_tree().quit()
