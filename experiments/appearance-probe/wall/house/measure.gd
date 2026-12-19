extends RefCounted
# Same intact street and engagement. Rendering uses the cached surface in both runs.
const ROOT="res://../views/house/play/"
var view
var folder
func measure(trial):
    var fight=view.exercise
    fight.reset()
    for i in 15:await view.get_tree().sampled
    print("Begin ",trial)
    var start=Time.get_ticks_usec()
    var frames=[]
    if trial:FileAccess.open(folder+"go",FileAccess.WRITE).close()
    fight.deploy(false)
    while fight.playing:
        await view.get_tree().sampled
        assert(view.get_viewport().get_texture().get_size()==Vector2(1280,820))
        var elapsed=Time.get_ticks_usec()-start
        frames.append([elapsed,int(DisplayServer.window_is_focused())])
        if elapsed>60000000:break
    var im=view.get_viewport().get_texture().get_image()
    im.save_png(ROOT+("offscreen_trial.png" if trial else "offscreen_cache.png"))
    var result=fight.fight.evidence()
    var f=FileAccess.open(ROOT+("concurrent" if trial else "cache")+".csv",FileAccess.WRITE)
    f.store_line("elapsed_us,focused")
    for row in frames:f.store_line("%d,%d"%row)
    f.close()
    print("Frames: ",frames.size()," end ",frames[-1][0]," us ",result.result)
    return result

func run(owner):
    view=owner
    view.battle()
    var root=ProjectSettings.globalize_path("res://../").simplify_path()+"/"
    folder=root+".work/house/trial-"+str(OS.get_process_id())+"-"+str(Time.get_ticks_usec())+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    view.exercise.deploy(false)
    for i in 35:await view.get_tree().sampled
    var control=await measure(false)
    var pid=OS.create_process(root+".klein/bin/python",["-B",root+"house_generate.py","--trial",folder])
    var t=Time.get_ticks_msec()
    while not FileAccess.file_exists(folder+"ready"):
        if pid<0 or not OS.is_process_running(pid) or Time.get_ticks_msec()-t>90000:
            push_error("Local model did not start")
            view.get_tree().quit(2)
            return
        await view.get_tree().sampled
    print("Ready")
    var concurrent=await measure(true)
    var done=Time.get_ticks_msec()
    while OS.is_process_running(pid):
        if Time.get_ticks_msec()-done>90000:
            view.get_tree().quit(2)
            return
        await view.get_tree().sampled
    var report={"cached":control,"concurrent":concurrent,"cap":Engine.max_fps,"jobs":[],"viewport":[1280,820],"timing":"one signal per _process after force_draw(false), no presentation"}
    for k in ["home_front_strict","home_back_strict"]:
        if not FileAccess.file_exists(folder+k+".json"):
            view.get_tree().quit(2)
            return
        var info=JSON.parse_string(FileAccess.get_file_as_string(folder+k+".json"))
        report.jobs.append(info)
    var file=FileAccess.open(ROOT+"trial.json",FileAccess.WRITE)
    file.store_string(JSON.stringify(report,"  ")+"\n")
    file.close()
    print("Generation ms: ",report.jobs[0].ms," / ",report.jobs[1].ms)
    view.get_tree().quit(0 if control==concurrent and not control.result.is_empty() else 2)
