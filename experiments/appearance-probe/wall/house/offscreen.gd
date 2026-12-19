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
    var view=load("res://house/home.tscn").instantiate()
    vp.add_child(view)
    started=true
    if "--photos" in OS.get_cmdline_user_args():return
    view.benchmark=preload("res://house/measure.gd").new()
    view.benchmark.run(view)
func _process(_dt):
    if started:
        RenderingServer.force_draw(false)
        sampled.emit()
    return false
