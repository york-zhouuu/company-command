extends Node3D

const BATTLE_HINT="裁判视角    /    蓝方守线    红方突击    圆环表示体力    斜线表示阵亡    1–4 切换墙体并重新部署"
const HINT="左拖旋转    右拖平移    滚轮缩放    1–4 场景    空格 白模 / 写实    Tab 原版 / 写实    V 透视    R 复位"
const Geo = preload("res://geometry.gd")
const KEYS = ["clean","rifle","tank","bomb"]
const NAMES = ["完好墙体","步兵射击","坦克炮击","航弹爆炸"]
const LAYERS = ["白模","基础贴图","原版 SDXS","写实日光","4B 贴图"]
var klein
var sunlight := DirectionalLight3D.new()
var bounce := DirectionalLight3D.new()
var floor_node := MeshInstance3D.new()
var daylight
var trial
var cam := Camera3D.new()
var wall := MeshInstance3D.new()
var rubble := MeshInstance3D.new()
var white := StandardMaterial3D.new()
var broken := StandardMaterial3D.new()
var face := StandardMaterial3D.new()
var models := {}
var textures := {}
var scene := 2
var layer := 3
var clay_return := 7
var yaw := .29
var tilt := .24
var perspective:=false
var zoom := 1.0
var focus := Vector3(0,1.42,0)
var buttons := []
var exercise
var toggle:Button
var note:Label
var in_battle:=false
var ui := CanvasLayer.new()
var ground := ShaderMaterial.new()
var dragging := false
var panning := false
var export_mode := false

func _ready():
    export_mode = "--timing" in OS.get_cmdline_user_args() or "--capture" in OS.get_cmdline_user_args() or "--sun" in OS.get_cmdline_user_args()
    setup_stage()
    klein=preload("res://klein.gd").new()
    add_child(klein)
    klein.setup(self)
    if not export_mode: make_ui()
    refresh()
    if "--trial" in OS.get_cmdline_user_args():
        trial=preload("res://live_trial.gd").new()
        trial.run(self)
    elif "--klein" in OS.get_cmdline_user_args(): klein.action()
    elif "--timing" in OS.get_cmdline_user_args(): preload("res://measure.gd").run(self)
    elif "--verify" in OS.get_cmdline_user_args(): verify()
    elif "--sun" in OS.get_cmdline_user_args(): capture_daylight()
    elif export_mode: capture()

func setup_stage():
    Engine.max_fps=60
    add_child(cam)
    add_child(wall)
    add_child(rubble)
    white.albedo_color=Color("c4c7c6")
    broken.vertex_color_use_as_albedo=true
    broken.vertex_color_is_srgb=true
    for m in [white,broken,face]:
        m.cull_mode=BaseMaterial3D.CULL_DISABLED
        m.roughness=.94
        m.metallic_specular=.12
    face.normal_enabled=true
    face.normal_texture=texture("normal")
    face.normal_scale=.64
    face.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    var env=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("222c32")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("c2cfdc")
    env.ambient_light_energy=.36
    env.tonemap_mode=Environment.TONE_MAPPER_ACES
    env.ssao_enabled=true
    env.ssao_radius=.65
    env.ssao_intensity=3.4
    env.ssao_power=1.5
    env.ssao_light_affect=.86
    cam.environment=env
    cam.far=36.0
    var key=sunlight
    key.rotation_degrees=Vector3(-44,-52,0)
    key.light_color=Color("fff2d9")
    key.light_energy=1.12
    key.shadow_enabled=true
    key.directional_shadow_max_distance=32
    key.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
    key.shadow_blur=2
    key.shadow_normal_bias=1.2
    add_child(key)
    var fill=bounce
    fill.rotation_degrees=Vector3(-26,146,0)
    fill.light_energy=.44
    fill.light_color=Color("cddfff")
    add_child(fill)
    var floor_mesh=PlaneMesh.new()
    floor_mesh.size=Vector2(130,130)
    ground.shader=load("res://floor.gdshader")
    floor_mesh.material=ground
    floor_node.mesh=floor_mesh
    floor_node.position.y=-.012
    add_child(floor_node)
    add_child(ui)

func defense_cells():
    return models[KEYS[scene]][3]

func on_deploy():
    klein.on_deploy()

func texture(key):
    if not textures.has(key):
        var im=Image.load_from_file("res://data/"+key+".png")
        assert(not im.is_empty())
        im.generate_mipmaps()
        textures[key]=ImageTexture.create_from_image(im)
    return textures[key]

func refresh():
    var key=KEYS[scene]
    if not models.has(key):
        var g=Geo.new()
        models[key]=[g.build(key),g.gravel(key) if scene else null,g.contact_texture(),g.solid]
    ground.set_shader_parameter("mask",models[key][2])
    wall.mesh=models[key][0]
    rubble.mesh=models[key][1]
    if layer>0 and layer<3:
        face.albedo_texture=texture("brick" if not scene else key+("_model" if layer==2 else "_plain"))
    wall.set_surface_override_material(0,white if layer==0 else face)
    wall.set_surface_override_material(1,white if layer==0 else broken)
    rubble.material_override=white if layer==0 else broken
    var real=layer>=3
    floor_node.material_override=null
    if real:
        if daylight==null: daylight=preload("res://daylight.gd").new()
        daylight.show_state(self,key,scene)
    klein.bind_patch()
    set_lighting(real)
    for i in buttons.size():
        buttons[i].set_pressed_no_signal(i==scene or i==4+layer)
    orbit()

func set_lighting(real:bool):
    sunlight.rotation_degrees=Vector3(-41,-61,0) if real else Vector3(-44,-52,0)
    sunlight.light_color=Color("ffeed9") if real else Color("fff2d9")
    sunlight.light_energy=1.73 if real else 1.12
    sunlight.shadow_blur=2.6 if real else 2.
    sunlight.shadow_normal_bias=.68 if real else 1.2
    bounce.light_energy=.23 if real else .44
    cam.environment.background_color=Color("292f35" if real else "222c32")
    cam.environment.ambient_light_energy=.54 if real else .36
    cam.environment.ambient_light_color=Color("c7dcf7" if real else "c2cfdc")
    cam.environment.ssao_radius=.36 if real else .65
    cam.environment.ssao_intensity=2.6 if real else 3.4
    cam.environment.ssao_light_affect=.61 if real else .86

func orbit():
    cam.projection=Camera3D.PROJECTION_ORTHOGONAL
    if in_battle:
        cam.size=maxf(9.65,15.3*get_viewport().size.y/get_viewport().size.x)
        var center=Vector3(1.05,.35,-.54)
        cam.look_at_from_position(center+Vector3(0,9,6),center,Vector3.UP)
        exercise.queue_redraw()
        return
    cam.size=maxf(4.85,7.95*get_viewport().size.y/get_viewport().size.x)/zoom
    var offset=Vector3(sin(yaw)*cos(tilt),sin(tilt),cos(yaw)*cos(tilt))
    if perspective:
        cam.projection=Camera3D.PROJECTION_PERSPECTIVE
        cam.fov=39.
        cam.look_at_from_position(focus+offset*5.45/zoom,focus,Vector3.UP)
    else:
        cam.look_at_from_position(focus+offset*11,focus,Vector3.UP)

func make_ui():
    exercise=preload("res://defense_view.gd").new()
    toggle=Button.new()
    note=Label.new()
    var top=HBoxContainer.new()
    ui.add_child(top)
    top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP,Control.PRESET_MODE_KEEP_SIZE)
    top.grow_horizontal=Control.GROW_DIRECTION_BOTH
    top.offset_top=22
    top.add_theme_constant_override("separation",6)
    for i in 9:
        if i==4:
            var gap=Control.new()
            gap.custom_minimum_size.x=32
            top.add_child(gap)
        var b=Button.new()
        b.text="  "+(NAMES[i] if i<4 else LAYERS[i-4])+"  "
        b.toggle_mode=true
        b.focus_mode=Control.FOCUS_NONE
        b.custom_minimum_size.y=40
        b.add_theme_font_size_override("font_size",17)
        for name in ["normal","hover","pressed","hover_pressed"]:
            var style=StyleBoxFlat.new()
            style.bg_color=Color("1d272e") if name=="normal" else (Color("384852") if name=="hover" else Color("e6ae60"))
            style.set_corner_radius_all(5)
            b.add_theme_stylebox_override(name,style)
        for state in ["font_pressed_color","font_hover_pressed_color"]:
            b.add_theme_color_override(state,Color("131e22"))
        b.pressed.connect(select.bind(i))
        top.add_child(b)
        buttons.append(b)
    var generate=Button.new()
    generate.text="  生成  G  "
    generate.tooltip_text="在本机加载 4B 模型，按当前损伤重新生成贴图"
    generate.focus_mode=Control.FOCUS_NONE
    generate.pressed.connect(klein.action)
    top.add_child(generate)
    ui.add_child(exercise)
    exercise.setup(self)
    ui.add_child(toggle)
    toggle.text="守墙演练   B"
    toggle.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
    toggle.offset_left=-182
    toggle.offset_top=-63
    toggle.offset_right=-24
    toggle.offset_bottom=-19
    toggle.add_theme_font_size_override("font_size",17)
    toggle.focus_mode=Control.FOCUS_NONE
    toggle.pressed.connect(battle)
    get_viewport().size_changed.connect(orbit)
    ui.add_child(note)
    note.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
    note.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    note.offset_top=-61
    note.offset_right=-165
    note.offset_bottom=-20
    note.text=HINT
    note.add_theme_font_size_override("font_size",16)
    note.modulate=Color("eff4fa")
    note.add_theme_constant_override("outline_size",5)
    note.add_theme_color_override("font_outline_color",Color("22272ac9"))
    note.mouse_filter=Control.MOUSE_FILTER_IGNORE

func battle():
    in_battle=not in_battle
    dragging=false
    panning=false
    toggle.text="返回看墙   B" if in_battle else "守墙演练   B"
    note.text=BATTLE_HINT if in_battle else HINT
    exercise.visible=in_battle
    if in_battle and exercise.fight==null: exercise.reset()
    orbit()

func select(i):
    var old=scene
    if i<4: scene=i
    else:
        if i==4 and layer!=0:clay_return=8 if layer==4 else 7
        layer=i-4
    refresh()
    if old!=scene and not klein.benchmark:
        klein.status=""
        if klein.live and scene and layer==4:klein.request(KEYS[scene],-1,klein.small)
    if old!=scene and exercise!=null and exercise.fight!=null:exercise.reset()

func _unhandled_input(e):
    if export_mode:return
    if e is InputEventKey and e.pressed and not e.echo:
        if e.keycode==KEY_G:klein.action()
        if e.keycode==KEY_F:select(7 if layer==4 else 8)
        if e.keycode==KEY_C:klein.small=not klein.small
        if e.keycode==KEY_X:
            klein.shutdown()
            klein.status="已请求卸载，当前贴图保留"
        if e.keycode==KEY_V and not in_battle:
            perspective=not perspective
            orbit()
        if e.keycode>=KEY_1 and e.keycode<=KEY_4: select(e.keycode-KEY_1)
        if e.keycode==KEY_SPACE: select(clay_return if layer==0 else 4)
        if e.keycode==KEY_TAB: select(6 if layer==3 else 7)
        if e.keycode==KEY_B: battle()
        if e.keycode==KEY_R:
            focus=Vector3(0,1.42,0)
            yaw=.29
            tilt=.24
            perspective=false
            zoom=1.0
            orbit()
    if in_battle:return
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_LEFT: dragging=e.pressed
        if e.button_index==MOUSE_BUTTON_RIGHT: panning=e.pressed
        if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            zoom=clampf(zoom*(1.15 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.15),.64,4.8)
            orbit()
    if e is InputEventMouseMotion:
        if dragging and e.button_mask&MOUSE_BUTTON_MASK_LEFT:
            yaw-=e.relative.x*.008
            tilt=clampf(tilt+e.relative.y*.006,.015,1.4)
        if panning and e.button_mask&MOUSE_BUTTON_MASK_RIGHT:
            focus+=cam.global_basis*Vector3(-e.relative.x,e.relative.y,0)*(cam.size/get_viewport().size.y)
        orbit()

func capture():
    var dir=ProjectSettings.globalize_path("res://../views/")
    DirAccess.make_dir_recursive_absolute(dir)
    for i in 4:
        for j in 3:
            scene=i
            layer=j
            refresh()
            for f in 5: await get_tree().process_frame
            await RenderingServer.frame_post_draw
            var snap=get_viewport().get_texture().get_image()
            var filename=KEYS[i]+"_"+str(j)+".jpg"
            print(filename," ",snap.get_size()," faces ",wall.mesh.surface_get_array_index_len(0)/3)
            var err=snap.save_jpg(dir+filename,.96)
            assert(err==OK)
    make_ui()
    select(2)
    select(4)
    yaw=.56
    tilt=.35
    orbit()
    for f in 6: await get_tree().process_frame
    await RenderingServer.frame_post_draw
    get_viewport().get_texture().get_image().save_jpg(dir+"controls.jpg",.94)
    get_tree().quit()

func shoot(file:String):
    for f in 7: await get_tree().process_frame
    await RenderingServer.frame_post_draw
    var img=get_viewport().get_texture().get_image()
    var path=ProjectSettings.globalize_path("res://../views/"+file+".jpg")
    print(file," ",img.get_size())
    var err=img.save_jpg(path,.97)
    assert(err==OK)

func capture_daylight():
    for i in [2,1,3,0]:
        select(i)
        await shoot(KEYS[i]+"_3")
    select(2)
    focus=Vector3(.30,1.52,0)
    zoom=1.81
    yaw=.56
    tilt=.27
    orbit()
    await shoot("breach_close")
    perspective=true
    focus=Vector3(.15,1.3,0.)
    yaw=.62
    tilt=.31
    zoom=.94
    orbit()
    await shoot("perspective")
    get_tree().quit()

func verify():
    var press=InputEventKey.new()
    press.pressed=true
    press.keycode=KEY_SPACE
    select(8)
    _unhandled_input(press)
    assert(layer==0)
    _unhandled_input(press)
    assert(layer==4)
    select(7)
    var results={}
    await shoot("daylight_controls")
    toggle.pressed.emit()
    for i in 4:
        buttons[i].pressed.emit()
        var baseline=wall.mesh
        var expected={}
        for style in [3,0,1,2,4]:
            buttons[4+style].pressed.emit()
            assert(wall.mesh==baseline)
            for order in [0,1]:
                exercise.items[3].pressed.emit()
                exercise.items[order].pressed.emit()
                assert(exercise.playing)
                while exercise.playing:
                    exercise.advance()
                    if i==2 and style==3 and order==0:
                        if exercise.fight.tick==15:
                            exercise.items[2].pressed.emit()
                            await shoot("exchange")
                            exercise.items[2].pressed.emit()
                        if exercise.fight.tick==26:
                            select(4)
                            select(7)
                            assert(exercise.fight.tick==26)
                var run=exercise.fight.evidence()
                assert(run.central_sight==(i>=2))
                assert(run.deaths.min()>0 and run.events.size()>2)
                var key=["watch","reinforce"][order]
                if style==3:
                    expected[key]=run
                    if i==2: await shoot("result_"+key)
                else:assert(expected[key]==run)
        assert(expected.watch.deaths!=expected.reinforce.deaths)
        results[KEYS[i]]=expected
        print(KEYS[i]," ",expected.watch.deaths," ",expected.watch.result," / ",expected.reinforce.deaths," ",expected.reinforce.result)
    var out=FileAccess.open("res://../views/defense.json",FileAccess.WRITE)
    out.store_string(JSON.stringify(results,"  ")+"\n")
    out.close()
    toggle.pressed.emit()
    ui.hide()
    for i in 4:
        select(i)
        select(4)
        for f in 5: await get_tree().process_frame
        await RenderingServer.frame_post_draw
        var snapshot=get_viewport().get_texture().get_image()
        var ref=Image.load_from_file("res://../views/"+KEYS[i]+"_0.jpg")
        if snapshot.get_size()==ref.get_size():
            var captured=Image.new()
            var err=captured.load_jpg_from_buffer(snapshot.save_jpg_to_buffer(.96))
            assert(err==OK)
            var error=ref.compute_image_metrics(captured,false).mean
            assert(error<.002)
            print(KEYS[i]," clay render mean absolute deviation ",error)
    print("PASS 4 meshes, 5 styles, 2 orders and an in-battle material switch")
    get_tree().quit()
