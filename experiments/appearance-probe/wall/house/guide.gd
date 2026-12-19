extends SceneTree
const Form=preload("res://house/form.gd")
const DIR="res://../views/house/input/"
const NAMES=["white","color","depth","parts"]
func _initialize():
    call_deferred("export_inputs")
func export_inputs():
    Engine.max_fps=60
    var t=Time.get_ticks_usec()
    var form=Form.new()
    var mesh=MeshInstance3D.new()
    mesh.mesh=form.build()
    var mat=ShaderMaterial.new()
    mat.shader=preload("res://house/guides.gdshader")
    mat.set_shader_parameter("base",Form.CENTER)
    var palette=PackedVector3Array()
    for code in Form.CLASSES:
        var c=Color(code)
        palette.append(Vector3(c.r,c.g,c.b))
    mat.set_shader_parameter("ids",palette)
    mesh.material_override=mat
    var vp=SubViewport.new()
    vp.own_world_3d=true
    vp.msaa_3d=Viewport.MSAA_4X
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(vp)
    vp.add_child(mesh)
    var cam=Camera3D.new()
    cam.projection=Camera3D.PROJECTION_ORTHOGONAL
    cam.keep_aspect=Camera3D.KEEP_WIDTH
    cam.size=Form.SPAN
    var env=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_energy=.66
    env.ambient_light_color=Color("eef0fb")
    cam.environment=env
    vp.add_child(cam)
    var sun=DirectionalLight3D.new()
    sun.rotation_degrees=Vector3(-46,-36,0)
    sun.light_energy=.67
    sun.shadow_enabled=true
    sun.directional_shadow_max_distance=74
    vp.add_child(sun)
    var evidence={"classes":Form.CLASSES,"paint":Form.PAINT,"vertices":form.nodes,"apertures":form.apertures,"views":{}}
    for side in ["front","back"]:
        var axis=form.view_dir(side=="back")
        cam.position=Form.CENTER+axis*36.
        cam.look_at(Form.CENTER)
        mat.set_shader_parameter("axis",axis)
        sun.rotation_degrees.y=-36 if side=="front" else 144
        for pass_idx in 4:
            mat.set_shader_parameter("mode",pass_idx)
            env.background_color=Color("e3e4e2" if pass_idx<2 else "000000")
            for fac in ([2,1] if pass_idx==1 else [1]):
                vp.size=Vector2i(384,320)*fac
                var file=DIR+side+"_"+NAMES[pass_idx]+("_s" if pass_idx==1 and fac==1 else "")+".png"
                await store_view(vp,file)
                if pass_idx==1 and fac==2:
                    var pts=[]
                    for item in form.apertures:
                        if item.sign!=(1 if side=="front" else -1):continue
                        var coords=[]
                        for p in item.corners:
                            var xy=cam.unproject_position(Vector3(p[0],p[1],p[2]))
                            coords.append([xy.x,xy.y])
                        pts.append({"door":item.door,"face":item.face,"corners":coords})
                    evidence.views[side]=pts
    for idx in [0,1]:
        mat.set_shader_parameter("mode",idx)
        env.background_color=Color("e3e4e2")
        sun.rotation_degrees.y=-36
        cam.position=Form.CENTER+form.view_dir()*36.
        cam.look_at(Form.CENTER)
        vp.size=Vector2i(512,512)
        await store_view(vp,DIR+"square_"+NAMES[idx]+".png")
        vp.size=Vector2i(768,640)
        if idx==0:await store_view(vp,DIR+"white_large.png")
    evidence.export_ms=(Time.get_ticks_usec()-t)/1000.
    FileAccess.open(DIR+"geometry.json",FileAccess.WRITE).store_string(JSON.stringify(evidence,"  ")+"\n")
    quit()
func store_view(vp,path):
    for k in 4:await RenderingServer.frame_post_draw
    var im=vp.get_texture().get_image()
    var err=im.save_png(path)
    if err!=OK:
        push_error("Cannot export "+path)
        quit(2)
