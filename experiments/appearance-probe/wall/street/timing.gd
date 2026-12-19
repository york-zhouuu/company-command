extends RefCounted
const PATH="res://../views/street/"
var view
var folder
var pid=-1
var started=0
var active=false
var measure=false
var report={}
var stats=[]
var serial=0
var jobs={}
var frames=[]
var seen=0
var arrived={}
var failed=false
var announced={}
var unlimited=false
func now():return Time.get_ticks_usec()

func write_json(path,data):
    var f=FileAccess.open(path+".tmp",FileAccess.WRITE)
    f.store_string(JSON.stringify(data,"  ")+"\n")
    f.close()
    assert(DirAccess.rename_absolute(path+".tmp",path)==OK)

func read_json(path):
    return JSON.parse_string(FileAccess.get_file_as_string(path))

func stop():
    if pid>0 and OS.is_process_running(pid):FileAccess.open(folder+"stop",FileAccess.WRITE).close()

func abort_early(reason):
    if failed:return
    failed=true
    push_error(reason)
    stop()
    view.get_tree().quit(2)

func fire_request(k):
    if not active or view.mode<2:return
    serial+=1
    var pending={"id":serial,"mode":view.mode,"stage":k,"evidence":true}
    jobs[k]={"start":now(),"id":serial}
    if serial>1 and seen!=serial-1:
        abort_early("Previous request missed the next event")
        return
    write_json(folder+"request.json",pending)

func update_stage(k):
    if not active or k==0:return
    announced[k]=now()
    if k>1:fire_request(k)

func poll():
    if not active or view.mode<2 or seen==serial or failed:return
    if not OS.is_process_running(pid) or FileAccess.file_exists(folder+"error.txt"):
        abort_early("SDXS quit before returning a result")
        return
    if not FileAccess.file_exists(folder+"done.json"):return
    var result=read_json(folder+"done.json")
    if int(result.id)!=serial:return
    var k=int(result.stage)
    assert(jobs[k].id==serial and int(result.mode)==view.mode)
    var f=folder+str(serial)+".rgba"
    view.upload(view.mode,k,f)
    jobs[k].info=result
    jobs[k].ready=now()
    view.refresh()
    seen=serial

func draw():
    if not measure:return
    if view.get_viewport().get_texture().get_size()!=Vector2(1280,820):
        abort_early("Viewport changed during timing")
        return
    var t=now()
    frames.append([t-started,view.stage,int(DisplayServer.window_is_focused())])
    if view.stage>0:
        if not arrived.has(view.stage):arrived[view.stage]=t
        for k in jobs:
            if k<=view.stage and jobs[k].has("ready") and not jobs[k].has("draw"):jobs[k].draw=t

func round_of_fire(pass_id,m,flank=false):
    view.cache.clear()
    view.mode=m
    var sim=view.exercise
    sim.reset()
    view.project()
    frames=[]
    jobs={}
    arrived={}
    announced={}
    for i in 9:await RenderingServer.frame_post_draw
    started=now()
    active=true
    measure=true
    sim.deploy(flank)
    while sim.fight.result=="":
        await view.get_tree().process_frame
        if now()-started>35000000:
            abort_early("Combat timeout")
            return
    await RenderingServer.frame_post_draw
    measure=false
    active=false
    var outcome=sim.fight.evidence()
    if outcome.deaths.min()==0 or arrived.size()!=3 or (m>=2 and (jobs.size()!=3 or not jobs[3].has("draw"))):
        abort_early("Incomplete sample")
        return
    var name=("reserve" if flank else "r%d_m%d"%[pass_id,m])
    if unlimited:name="free_"+name
    var f=FileAccess.open(PATH+name+".csv",FileAccess.WRITE)
    f.store_line("elapsed_us,stage,focused")
    for row in frames:f.store_line("%d,%d,%d"%row)
    f.close()
    for k in jobs:
        var j=jobs[k]
        j.request_ms=(j.ready-j.start)/1000.
        j.wait_ms=(j.draw-arrived[k])/1000.
        j.to_draw_ms=(j.draw-j.start)/1000.
        j.when_us=j.start-started
        j.arrival_us=arrived[k]-started
        var key="%d_%d"%[k,m]
        var target=ProjectSettings.globalize_path(PATH+"samples/"+key)
        var raw=folder+"raw%s.png"%key
        assert(FileAccess.file_exists(raw))
        if pass_id==0 and not unlimited:
            assert(DirAccess.copy_absolute(folder+str(j.id)+".rgba",target+".rgba")==OK)
            assert(DirAccess.copy_absolute(raw,target+".png")==OK)
    stats.append({"file":name,"mode":m,"round":pass_id,"fight":outcome,"jobs":jobs,"start":started,"changes":announced,"first_frame":arrived,"frames":frames.size()})
    print(name," ",frames.size()," frames  ",outcome.result," ",outcome.deaths)
    write_json(PATH+("uncapped.json" if unlimited else "timings.json"),report)
    if not unlimited and pass_id==0 and (m==3 or flank):
        await view.grab(PATH+name+".png")

func run(owner):
    view=owner
    unlimited="--uncapped" in view.args
    if unlimited:Engine.max_fps=0
    var base=ProjectSettings.globalize_path("res://../")
    folder=base+".work/street/session-"+str(OS.get_process_id())+"-"+str(now())+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PATH+"samples"))
    view.tree_exiting.connect(stop)
    view.exercise.show()
    view.project()
    RenderingServer.frame_post_draw.connect(draw)
    view.exercise.reset()
    view.exercise.deploy(false)
    for s in [0,1,2,3]:
        view.change(s)
        for i in 10:await RenderingServer.frame_post_draw
    view.exercise.reset()
    report={"runs":stats,"engine":Engine.get_version_info().string,"hardware":OS.get_processor_name(),
       "resolution":str(view.get_viewport().get_texture().get_image().get_size()),"cap":Engine.max_fps,
       "renderer":RenderingServer.get_current_rendering_method(),"vsync":DisplayServer.window_get_vsync_mode()}
    if unlimited:
        await round_of_fire(0,1)
        if failed:return
    var t=now()
    pid=OS.create_process(base+".venv/bin/python",["-B",base+"street_model.py",folder,str(OS.get_process_id())])
    while not FileAccess.file_exists(folder+"ready.json"):
        await view.get_tree().process_frame
        if now()-t>60000000 or not OS.is_process_running(pid):
            abort_early("Model did not load. See "+folder)
            return
    report.cold_ms=(now()-t)/1000.
    report.model=read_json(folder+"ready.json")
    print("Model ready ",report.cold_ms," ms")
    var orders=[[0,1,2,3],[3,2,1,0],[2,0,3,1]]
    if unlimited:orders=[[0,2,3]]
    for i in orders.size():
        for m in orders[i]:
            await round_of_fire(i,m)
            if failed:return
    if not unlimited:await round_of_fire(0,1,true)
    stop()
    RenderingServer.frame_post_draw.disconnect(draw)
    print("RUE DONE ",stats.size())
    view.get_tree().quit()
