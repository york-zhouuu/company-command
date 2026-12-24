extends SceneTree
signal sampled
var vp=SubViewport.new()
var started=false
func _initialize():call_deferred("begin")
func begin():
    vp.size=Vector2i(1920,1344)
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(vp)
    vp.add_child(load("res://impact/impact.tscn").instantiate())
    started=true
func _process(_dt):
    if started:
        RenderingServer.force_draw(false)
        sampled.emit()
    return false
