extends SceneTree
func _initialize():
    var maker=preload("res://street/block.gd").new()
    var a=maker.dwelling(0)[1]
    var b=maker.dwelling(1)[1]
    for opt in [0,1,2]:
        var f=preload("res://street/alley.gd").new(a)
        assert(not f.gap)
        f.command(opt==1)
        while f.result=="":
            if f.tick==6 and opt!=2:
                f.wall_changed(b)
                assert(f.gap)
            f.step()
        print(opt," ",f.result," ",f.tick," ",f.evidence().deaths)
    quit()
