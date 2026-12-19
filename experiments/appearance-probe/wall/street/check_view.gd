extends SceneTree
var view
func _initialize():call_deferred("check")
func key(code):
    var e=InputEventKey.new()
    e.keycode=code
    e.pressed=true
    root.push_input(e)
    e.pressed=false
    root.push_input(e)
func check():
    view=load("res://street/home.tscn").instantiate()
    root.add_child(view)
    await process_frame
    assert(view.cache.size()==6)
    for k in 4:
        var brick=view.house.mesh
        var cells=view.defense_cells()
        for m in 4:
            key(KEY_1+m)
            assert(view.mode==m and view.house.mesh==brick and view.defense_cells()==cells)
        key(KEY_RIGHT)
    for k in 3:
        key(KEY_V)
    assert(view.cam.size==34.)
    key(KEY_B)
    assert(view.exercise.visible and view.stage==0 and not view.exercise.fight.gap)
    view.exercise.items[0].emit_signal("pressed")
    while view.exercise.playing:view.exercise.advance()
    var state=view.exercise.fight.evidence()
    assert(view.stage==3 and state.deaths.min()>0)
    view.exercise.items[3].emit_signal("pressed")
    view.exercise.items[1].emit_signal("pressed")
    while view.exercise.playing:view.exercise.advance()
    assert(view.exercise.fight.result!=state.result)
    key(KEY_B)
    assert(not view.exercise.visible)
    print("PASS cached 3D viewer, 4 modes x 4 stages, cameras, both deployment buttons, redeploy, combat outcome and exit")
    quit()
