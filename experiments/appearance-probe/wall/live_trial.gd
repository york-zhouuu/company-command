extends RefCounted
# Test the playable simulation at normal speed. Readbacks happen only AFTER measurement.
var view
var out_dir="res://../views/klein/"
var result:={}
var stamped:=0
var failed_reason:=""
var expected:Dictionary
var records:=[]
var frame_times:=PackedInt64Array()
var tracing:=false
var epoch:=0
var gpu:=PackedFloat32Array()
var focus:=PackedByteArray()
var rid:RID

func stamp():
    if tracing:
        frame_times.append(Time.get_ticks_usec()-epoch)
        gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
        focus.append(int(DisplayServer.window_is_focused()))

func save_file(name:String,data):
    var f=FileAccess.open(out_dir+name+".json",FileAccess.WRITE)
    f.store_string(JSON.stringify(data,"  ")+"\n")
    f.close()

func returned(info):
    result=info.duplicate(true)
    stamped=Time.get_ticks_usec()-epoch

func problem(msg):
    failed_reason=msg

func run(root):
    view=root
    var worker=view.klein
    rid=view.get_viewport().get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(rid,true)
    if "--uncapped" in OS.get_cmdline_user_args():Engine.max_fps=0
    worker.benchmark=true
    worker.finished.connect(returned)
    worker.failed.connect(problem)
    RenderingServer.frame_post_draw.connect(stamp)
    expected=JSON.parse_string(FileAccess.get_file_as_string("res://../views/defense.json"))
    var args=OS.get_cmdline_user_args()
    for idx in [1,3,2]:
        view.select(idx)
        for i in 6: await RenderingServer.frame_post_draw
    view.battle()
    if "--smoke" in args:
        await play("baseline",2,false,-1)
    else:
        await play("baseline",2,false,-1)
        await play("cold",2,false,902)
        await play("resident",2,false,-1)
        await play("warm1",2,false,912)
        await play("warm2",2,false,913)
        await play("warm3",2,false,914)
        await play("small1",2,false,912,true)
        await play("small2",2,false,913,true)
        await play("small3",2,false,914,true)
        await play("rifle",1,false,912)
        await play("bomb",3,false,912)
        await play("reinforce",2,true,912)
    tracing=false
    RenderingServer.frame_post_draw.disconnect(stamp)
    worker.shutdown()
    save_file("live_runs",records)
    print("FINISHED ",records.size()," runs")
    view.get_tree().quit(0)

func play(label:String,idx:int,reinforce:bool,seed:int,small:bool=false):
    if failed_reason!="":return
    var key=view.KEYS[idx]
    var exercise=view.exercise
    var worker=view.klein
    var order="reinforce" if reinforce else "watch"
    view.select(idx)
    worker.current.erase(key)
    # Static and active trials start with exactly the same wall.
    view.select(7)
    exercise.items[3].pressed.emit()
    for f in 25:await RenderingServer.frame_post_draw
    result={}
    stamped=0
    var request_at=0
    var end_at=0
    var start_tick=-1
    var start_pos=0
    var stop_pos=0
    frame_times.clear()
    gpu.clear()
    focus.clear()
    epoch=Time.get_ticks_usec()
    tracing=true
    exercise.items[int(reinforce)].pressed.emit()
    var initial_mesh=view.wall.mesh
    print("START ",label," ",key," seed ",seed)
    while true:
        await view.get_tree().process_frame
        var now=Time.get_ticks_usec()-epoch
        if failed_reason!="" or now>120000000:
            printerr("Trial failed ",label," ",failed_reason)
            view.get_tree().quit(2)
            return
        if exercise.fight.tick>=5 and request_at==0:
            request_at=now
            start_tick=exercise.fight.tick
            start_pos=frame_times.size()
            if seed>=0:
                view.select(8)
                worker.request(key,seed,small)
        if exercise.fight.result!="" and end_at==0:
            end_at=now
            stop_pos=frame_times.size()
        if end_at>0 and (seed<0 or not result.is_empty()) and now>maxi(end_at,stamped)+250000:break
    tracing=false
    var actual=exercise.fight.evidence()
    assert(initial_mesh==view.wall.mesh)
    var same=JSON.parse_string(JSON.stringify(actual))==expected[key][order]
    assert(same and actual.deaths.min()>0)
    var row={"name":label,"case":key,"order":order,"wall_match":same,"deaths":actual.deaths,
        "result":actual.result,"request_at_us":request_at,"returned_at_us":stamped,
        "match_end_us":end_at,"tick_request":start_tick,"frames_at_request":start_pos,
        "frames_at_match_end":stop_pos,"generation":result,"resident":not worker.loaded.is_empty(),
        "viewport":str(view.get_viewport().get_texture().get_image().get_size())}
    row.vsync=DisplayServer.window_get_vsync_mode()
    row.fps_cap=Engine.max_fps
    var folder=ProjectSettings.globalize_path(out_dir)
    var stamps=FileAccess.open(out_dir+label+".csv",FileAccess.WRITE)
    stamps.store_line("post_draw_us,gpu_ms,focused")
    for i in frame_times.size():stamps.store_line("%d,%.4f,%d"%[frame_times[i],gpu[i],focus[i]])
    stamps.close()
    if seed>=0:
        var err=DirAccess.copy_absolute(worker.folder+"/"+key+".png",folder+label+"_raw.png")
        assert(err==OK)
    records.append(row)
    save_file("live_progress",records)
    print(label," ",row.result," ",actual.deaths," ",result.get("request_ms",0.),"ms ",frame_times.size()," frames, identical=",same)
    if label in ["warm1","warm2","small1","rifle","bomb"]:
        view.battle()
        view.ui.hide()
        await view.shoot("klein/"+label)
        if label in ["warm1","warm2","small1"]:
            view.zoom=1.81
            view.focus=Vector3(.30,1.52,0)
            view.yaw=.56
            view.tilt=.27
            view.orbit()
            await view.shoot("klein/"+label+"_close")
            view.zoom=1.
            view.focus=Vector3(0,1.42,0)
            view.yaw=.29
            view.tilt=.24
            view.orbit()
        view.ui.show()
        if label=="warm1": await view.shoot("klein/controls")
        view.battle()
