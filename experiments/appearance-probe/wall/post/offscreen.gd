extends SceneTree
signal sampled
var vp=SubViewport.new()
var started=false
func _initialize():
    call_deferred("start")
func start():
    vp.size=Vector2i(1280,820)
    vp.msaa_3d=Viewport.MSAA_4X
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    vp.own_world_3d=true
    root.add_child(vp)
    var args=OS.get_cmdline_user_args()
    var view=load("res://post/guide.gd").new() if "--map" in args else load("res://post/post.tscn").instantiate()
    vp.add_child(view)
    started=true
func _process(_dt):
    if started:
        RenderingServer.force_draw(false)
        sampled.emit()
    return false
