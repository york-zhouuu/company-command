extends SceneTree
var view
func _initialize():call_deferred("check")
func tap(code):
    var e=InputEventKey.new()
    e.keycode=code
    e.pressed=true
    root.push_input(e)
    e.pressed=false
    root.push_input(e)
func check():
    view=load("res://house/home.tscn").instantiate()
    root.add_child(view)
    await process_frame
    var original=view.house.mesh
    var occupancy=view.defense_cells()
    for v in 4:
        assert(view.viewpoint==v)
        for i in 6:
            tap(KEY_1+i)
            assert(view.mode==i and view.house.mesh==original and view.defense_cells()==occupancy)
            if i>=2:
                var p=view.SOURCES[i-2]
                assert(view.mat.get_shader_parameter("recto")==view.lut[view.raw_path(p,"front")])
                assert(view.mat.get_shader_parameter("verso")==view.lut[view.raw_path(p,"back")])
        tap(KEY_V)
    tap(KEY_G)
    assert(not view.street.visible)
    tap(KEY_B)
    var sim=view.exercise
    assert(sim.visible and view.street.visible and not sim.fight.gap)
    for reserve in [false,true]:
        sim.items[3].pressed.emit()
        sim.items[int(reserve)].pressed.emit()
        while sim.playing:
            tap(KEY_1+sim.fight.tick%6)
            sim.advance()
        var expected=JSON.parse_string(FileAccess.get_file_as_string(view.PATH+"play/fight.json"))
        assert(JSON.parse_string(JSON.stringify(sim.fight.evidence()))==expected.white[int(reserve)])
    tap(KEY_B)
    assert(not sim.visible)
    print("PASS 6 coatings, 4 camera positions, combat controls, including live material changes")
    quit()
