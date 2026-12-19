extends SceneTree

# Bake a flat, view-independent reference patch from the actual daylight material.
# Keep lighting, shadows, objects and camera projection out of the ML input.
func _initialize():
    call_deferred("bake")

func bake():
    Engine.max_fps=60
    var base="res://data/klein/"
    var regions=JSON.parse_string(FileAccess.get_file_as_string(base+"regions.json"))
    var surface=preload("res://daylight.gd").new()
    var vp=SubViewport.new()
    vp.own_world_3d=true
    root.add_child(vp)
    var cam=Camera3D.new()
    cam.projection=Camera3D.PROJECTION_ORTHOGONAL
    cam.size=2.
    cam.position.z=2.
    cam.environment=Environment.new()
    cam.environment.ambient_light_source=Environment.AMBIENT_SOURCE_DISABLED
    vp.add_child(cam)
    var card=MeshInstance3D.new()
    var mat=surface.mats[0]
    mat.set_shader_parameter("bake_reference",true)
    card.material_override=mat
    vp.add_child(card)
    if "--clean-wall" in OS.get_cmdline_user_args():
        await bake_set("_uv",base,{"clean":{"uv":[0,0,1,1],"size":[1536,768]}},vp,card,mat,surface)
        quit()
        return
    for variant in ["_ref","_small"]:
        await bake_set(variant,base,regions,vp,card,mat,surface)
    quit()

func bake_set(variant,base,regions,vp,card,mat,surface):
    for key in regions:
        var size=regions[key].size.duplicate()
        if variant=="_small":size=[size[0]/2.,size[1]/2.]
        var zone=regions[key].uv
        vp.size=Vector2i(int(size[0]),int(size[1]))
        card.mesh=QuadMesh.new()
        card.mesh.size=Vector2(2.*size[0]/size[1],2.)
        var shape=Image.load_from_file("res://data/"+key+"_shape.png")
        mat.set_shader_parameter("patch_box",Vector4(zone[0],zone[1],zone[2],zone[3]))
        mat.set_shader_parameter("shape",ImageTexture.create_from_image(shape))
        mat.set_shader_parameter("decay",surface.load_map(key+".png"))
        vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
        for i in 4: await process_frame
        await RenderingServer.frame_post_draw
        var im=vp.get_texture().get_image()
        var err=im.save_png(base+key+variant+".png")
        assert(err==OK)
        print("baked ",key," ",im.get_size())
        await process_frame
