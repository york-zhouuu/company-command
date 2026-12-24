extends RefCounted
const Worker=preload("res://free/worker.gd")
const DIR="res://../views/free/"
var view
var row=[]
var worker=Worker.new()
var samples=[]
func now():return Time.get_ticks_usec()
func start_frames():
    row=[]
    row.append([now(),int(DisplayServer.window_is_focused())])
func stamp():
    row.append([now(),int(DisplayServer.window_is_focused())])
    assert(view.get_viewport().get_texture().get_size()==Vector2(1280,820))
func finish(mode,i):
    var out=FileAccess.open(DIR+mode+str(i)+".csv",FileAccess.WRITE)
    out.store_line("us,focused")
    for entry in row:out.store_line("%d,%d"%[entry[0]-row[0][0],entry[1]])
    out.close()
    var info={"mode":mode,"profile":i,"duration":(row[-1][0]-row[0][0])*.001,"frames":row.size()-1}
    samples.append(info)
    print(info)
    return info
func fail():
    push_error("Local planner failed or timed out")
    view.get_tree().quit(2)
func run(owner):
    view=owner
    if "--underfire" in view.args:
        during_battle()
        return
    view.set_view(0)
    view.hud.hide()
    for i in 3:
        for k in 4:
            var v=(k+i)%4
            view.choose(i,v)
            for j in 14:await view.get_tree().sampled
            start_frames()
            while now()-row[0][0]<2200000:
                await view.get_tree().sampled
                stamp()
            finish(view.MODES_FREE[v],i)
    worker.start(view,-1,"measure")
    while not worker.has("ready"):
        worker.pump()
        if worker.failed():return fail()
        await view.get_tree().sampled
    var startup=now()-worker.began
    for i in 3:
        view.choose(i,2)
        for j in 14:await view.get_tree().sampled
        start_frames()
        worker.release(i)
        while not worker.prepared(i):
            worker.pump()
            if not worker.has("plans") and worker.failed():return fail()
            await view.get_tree().sampled
            stamp()
        var returned=worker.result(i)
        var applied=returned.state
        if not applied.refused.is_empty():return fail()
        # Include a fresh mesh upload and the first draw. Do not reuse the preview geometry.
        view.fixtures.mesh=worker.final_mesh
        var mesh_us=worker.final_us
        await view.get_tree().sampled
        stamp()
        var entry=finish("live",i)
        entry.request=returned
        entry.match_cache=applied.actions==view.sets[i][2].actions
        entry.mesh_us=mesh_us
    while not worker.has("plans"):
        worker.pump()
        if worker.failed():return fail()
        await view.get_tree().sampled
    var live=worker.read("plans")
    var doc={"background":worker.background,"samples":samples,"startup_ms":startup*.001,"cap":Engine.max_fps,"model":live.model,"device":live.device,"image":live.image,"load_ms":live.load_ms,"prep":view.prep}
    FileAccess.open(DIR+"timing.json",FileAccess.WRITE).store_string(JSON.stringify(doc,"  ")+"\n")
    view.get_tree().quit()

func during_battle():
    view.choose(0,2)
    view.toggle_fight()
    view.panel.hit(1)
    for j in 55:await view.get_tree().sampled
    for k in 2:
        view.panel.reset()
        if k==1:
            worker.start(view,-1,"measure")
            while not worker.has("ready"):
                worker.pump()
                if worker.failed():return fail()
                await view.get_tree().sampled
        for j in 20:await view.get_tree().sampled
        start_frames()
        if k==1:
            for i in 3:worker.release(i)
        view.panel.hit(1)
        while view.panel.running:
            if k==1:worker.pump()
            await view.get_tree().sampled
            stamp()
        var entry=finish("combat",k)
        entry.evidence=view.panel.game.proof()
        var image=view.get_viewport().get_texture().get_image()
        image.save_png(DIR+"combat%d.png"%k)
    while not worker.has("plans"):
        worker.pump()
        if worker.failed():return fail()
        await view.get_tree().sampled
    var raw=worker.read("plans")
    var report={"background":worker.background,"samples":samples,"proposals":raw,"cap":Engine.max_fps}
    FileAccess.open(DIR+"combat.json",FileAccess.WRITE).store_string(JSON.stringify(report,"  ")+"\n")
    view.get_tree().quit()
