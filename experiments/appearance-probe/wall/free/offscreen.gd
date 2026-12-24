extends SceneTree
signal sampled
var vp=SubViewport.new()
var working=false
var session
var args=OS.get_cmdline_user_args()
func _initialize():call_deferred("begin")
func begin():
    vp.size=Vector2i(1280,820)
    vp.msaa_3d=Viewport.MSAA_4X
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    vp.own_world_3d=true
    root.add_child(vp)
    if "--plan" in args:
        Engine.max_fps=60
        session=preload("res://free/worker.gd").new()
        session.start(vp,-1,"save")
    else:
        var view=load("res://free/free.tscn").instantiate()
        vp.add_child(view)
    working=true
func _process(_dt):
    if working:
        RenderingServer.force_draw(false)
        sampled.emit()
        if session!=null:
            session.pump()
            if session.has("plans"):
                print("Saved ",session.folder)
                quit()
            elif session.failed():
                push_error("Planner exited without a result.")
                quit(2)
    return false
