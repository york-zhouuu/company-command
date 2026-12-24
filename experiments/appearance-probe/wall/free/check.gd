extends SceneTree
var view
func _initialize():call_deferred("check")
func tap(k):
    var e=InputEventKey.new()
    e.pressed=true
    e.keycode=k
    root.push_input(e)
    e.pressed=false
    root.push_input(e)
func check():
    view=load("res://free/free.tscn").instantiate()
    root.add_child(view)
    await process_frame
    var data=JSON.parse_string(FileAccess.get_file_as_string(view.STORE+"run.json"))
    var original=view.house.mesh
    for leader in 3:
        assert(leader==view.leader)
        for v in 10:
            tap(KEY_0 if v==9 else KEY_1+v)
            assert(view.variant==v and original==view.house.mesh)
            assert(view.decor.get_shader_parameter("white")==bool(v==0))
            if v!=0:
                var saved_mesh=view.fixtures.mesh
                tap(KEY_W)
                assert(view.decor.get_shader_parameter("white") and view.fixtures.mesh==saved_mesh)
                tap(KEY_W)
                assert(not view.decor.get_shader_parameter("white") and view.fixtures.mesh==saved_mesh)
            if v==5:assert(view.fixtures.mesh==null)
            else:
                var side=view.IDX[v]
                assert(JSON.parse_string(JSON.stringify(view.layout().actions))==data.sets[leader][side].actions)
                if view.layout().actions.size()==0:continue
                assert(view.fixtures.mesh!=null)
                var before=view.fixtures.mesh
                tap(KEY_SPACE)
                assert(view.playing and view.layout().minutes==0)
                tap(KEY_UP)
                assert(not view.playing and view.layout().minutes==5)
                for n in 9:tap(KEY_UP)
                assert(view.fixtures.mesh==before)
                tap(KEY_B)
                assert(view.panel.visible)
                for z in 3:
                    view.panel.buttons[4].pressed.emit()
                    view.panel.buttons[z].pressed.emit()
                    view.panel.buttons[3].pressed.emit()
                    assert(not view.panel.running)
                    view.panel.buttons[3].pressed.emit()
                    while view.panel.running:view.panel.advance()
                    assert(JSON.parse_string(JSON.stringify(view.panel.game.proof()))==data.battles[leader][side][z])
                tap(KEY_B)
                assert(not view.panel.visible)
        tap(KEY_RIGHT)
    for i in 4:tap(KEY_V)
    assert(view.cam.near>50.)
    tap(KEY_V)
    assert(view.cam.near<1. and view.street.mesh==view.original_street)
    assert(view.cam.size==34. and view.leader==0)
    print("PASS three profiles, controls, work time, non-empty replays including white geometry")
    if "--live-check" in OS.get_cmdline_user_args():
        tap(KEY_R)
        assert(view.request!=null)
        while view.request!=null:await process_frame
        print(view.notice)
        assert("本机重新规划" in view.notice)
    quit()
