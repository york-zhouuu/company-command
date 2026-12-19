extends RefCounted

# Interval between rendered frames, including presentation. No inference or asset loading.
static func run(view):
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    Engine.max_fps=0
    var report={"window":str(view.get_viewport().size),"device":RenderingServer.get_video_adapter_name(),
        "vsync":DisplayServer.window_get_vsync_mode(),"unit":"ms","samples":[]}
    for style in [2,3,3,2]:
        view.select(4+style)
        for warm in 50: await RenderingServer.frame_post_draw
        var intervals=[]
        var t=Time.get_ticks_usec()
        for i in 240:
            view.yaw=.29+.37*sin(i*TAU/240.)
            view.orbit()
            await RenderingServer.frame_post_draw
            var now=Time.get_ticks_usec()
            intervals.append((now-t)*.001)
            t=now
        intervals.sort()
        var row={"style":style,"median":intervals[119],"p95":intervals[227],"count":intervals.size()}
        report.samples.append(row)
        print(row)
    report["viewport"]=str(view.get_viewport().get_texture().get_image().get_size())
    var file=FileAccess.open("res://../views/timing.json",FileAccess.WRITE)
    file.store_string(JSON.stringify(report,"  ")+"\n")
    file.close()
    view.get_tree().quit()
