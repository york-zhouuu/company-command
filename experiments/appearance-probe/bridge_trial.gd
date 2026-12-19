extends SceneTree
# Run the normal game scene in its own Godot project. Only the texture worker is external.
# The wall does not replace any art, state, or control in the main game.
var ui
var base:String
var folder:String
var worker=-1
var recording=false
var stamps=PackedInt64Array()
var focus=PackedByteArray()
var epoch:int
var sequence:=0
var pending:={}
var deliveries:=[]
var records:=[]
var last_draw_us:=0
var output:String
var problem:=""

func _initialize():
    Engine.max_fps=60
    base=OS.get_environment("WALL_PROBE_DIR")
    assert(base!="" and FileAccess.file_exists(base+"/klein_worker.py"))
    folder=base+"/.work/klein-live/bridge-"+str(OS.get_process_id())+"-"+str(Time.get_ticks_usec())
    output=base+"/views/klein/"
    DirAccess.make_dir_recursive_absolute(folder)
    last_draw_us=Time.get_ticks_usec()
    RenderingServer.frame_post_draw.connect(record)
    call_deferred("run")

func _process(_dt):
    if Time.get_ticks_usec()-last_draw_us>3000000:
        printerr("No frames in three seconds. Keep the game window visible and repeat the trial.")
        quit(2)
    return false

func record():
    last_draw_us=Time.get_ticks_usec()
    if recording:
        stamps.append(Time.get_ticks_usec()-epoch)
        focus.append(int(DisplayServer.window_is_focused()))

func submit(key:String):
    sequence+=1
    pending={"key":key,"id":sequence,"small":false,"seed":7100+sequence}
    var f=FileAccess.open(folder+"/request.tmp",FileAccess.WRITE)
    f.store_string(JSON.stringify(pending))
    f.close()
    var err=DirAccess.rename_absolute(folder+"/request.tmp",folder+"/request.json")
    assert(err==OK)
    pending.at=Time.get_ticks_usec()-epoch

func poll():
    if pending.is_empty():return
    if FileAccess.file_exists(folder+"/failed.json") or not OS.is_process_running(worker):
        problem="Model stopped. See "+folder
        return
    if not FileAccess.file_exists(folder+"/done.json"):return
    var info=JSON.parse_string(FileAccess.get_file_as_string(folder+"/done.json"))
    if int(info.id)!=sequence:return
    info.request_at_us=pending.at
    info.returned_at_us=Time.get_ticks_usec()-epoch
    deliveries.append(info)
    print(info.key," ",info.inference_ms,"ms")
    pending.clear()

func run():
    ui=load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
    root.add_child(ui)
    for i in 20:await RenderingServer.frame_post_draw
    if "--smoke" in OS.get_cmdline_user_args():
        ui.controls.primary.pressed.emit()
        for i in 20:await RenderingServer.frame_post_draw
        print("Bridge harness OK  ",ui.game.session.phase," ",ui.game.session.clock.now)
        quit()
        return
    await match_run("bridge_base",false,false)
    if "--base-only" in OS.get_cmdline_user_args():
        quit()
        return
    deliveries=[]
    worker=OS.create_process(base+"/.klein/bin/python",["-B",base+"/klein_worker.py","--serve",folder,"--parent",str(OS.get_process_id())])
    epoch=Time.get_ticks_usec()
    submit("tank")
    while not pending.is_empty() and problem=="":
        await process_frame
        poll()
        if Time.get_ticks_usec()-epoch>120000000:problem="Warmup timeout"
    if problem=="":
        assert(records[0].requests.is_empty() and deliveries.size()==1)
        var warmup=FileAccess.open(output+"bridge_warmup.json",FileAccess.WRITE)
        warmup.store_string(JSON.stringify(deliveries[0],"  ")+"\n")
        warmup.close()
        await match_run("bridge_active",true,false)
        await match_run("bridge_order",true,true)
    var stop=FileAccess.open(folder+"/stop",FileAccess.WRITE)
    if stop:stop.close()
    if problem!="":
        printerr(problem)
        quit(1)
        return
    assert(records[0].events==records[1].events)
    assert(records[0].result.down!=records[2].result.down and records[2].result.held)
    var file=FileAccess.open(output+"bridge_runs.json",FileAccess.WRITE)
    file.store_string(JSON.stringify(records,"  ")+"\n")
    file.close()
    print("PASS real-time game and local texture workload, matching combat trace and alternative order")
    quit()

func match_run(label:String,active:bool,north:bool):
    if problem!="":return
    if ui.game.session.phase=="finished":
        ui.controls.primary.pressed.emit()
    for i in 15:await RenderingServer.frame_post_draw
    var checkpoint=5000000
    var sent=false
    var next_request=1000000
    stamps.clear()
    focus.clear()
    deliveries=[]
    epoch=Time.get_ticks_usec()
    recording=true
    ui.controls.primary.pressed.emit()
    print("START ",label)
    while ui.game.session.phase!="finished":
        await process_frame
        var now=ui.game.session.clock.now
        if now>=checkpoint:
            print(label," elapsed ",now," µs, frames ",stamps.size())
            checkpoint+=5000000
        if north and not sent and now>=5000000:
            ui.controls.north.pressed.emit()
            sent=true
        if active:
            poll()
            if problem!="":return
            if pending.is_empty() and now>=next_request and now<25500000:
                submit(["tank","rifle","bomb"][deliveries.size()%3])
                next_request=now+4000000
        if Time.get_ticks_usec()-epoch>60000000:
            problem="Bridge game clock timeout"
            return
    recording=false
    var end=Time.get_ticks_usec()-epoch
    while not pending.is_empty() and problem=="":
        await process_frame
        poll()
        if Time.get_ticks_usec()-epoch>90000000:problem="Generation timeout"
    if problem!="":return
    print("Finished clock, total frames ",stamps.size())
    for i in 4:await process_frame
    RenderingServer.force_draw(false)
    var r=ui.board.view.result
    assert(r.down.min()>0 and r.held==north and (not active or deliveries.size()>=1))
    var image=root.get_texture().get_image()
    var err=image.save_jpg(output+label+".jpg",.92)
    assert(err==OK)
    records.append({"name":label,"result":r,"events":ui.game.events.duplicate(true),"orders":ui.game.orders.duplicate(true),
        "requests":deliveries.duplicate(true),"match_end_us":end,"viewport":str(image.get_size()),"fps_cap":Engine.max_fps,
        "vsync":DisplayServer.window_get_vsync_mode()})
    var file=FileAccess.open(output+label+".csv",FileAccess.WRITE)
    file.store_line("post_draw_us,focused")
    for i in stamps.size():file.store_line("%d,%d"%[stamps[i],focus[i]])
    file.close()
    print(label," ",r," ",stamps.size()," frames ",deliveries.size()," generations")
