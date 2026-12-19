extends RefCounted
var view
var out="res://../views/salvo/"
var rows=[]
var live:=false
var start:=0
var stamps:=PackedInt64Array()
var focus:=PackedByteArray()
var records=[]
var boot:=0
const SPOTS=[[218,100],[78,73],[311,116],[254,78]]

func click(cell):
    var pos=Vector3((cell[0]+.5)/60.-3.2,3.2-(cell[1]+.5)/60.,.18)
    var xy=view.cam.unproject_position(pos)
    print("click ",cell," ",xy," ",view.pick(xy))
    for pressed in [true,false]:
        var event=InputEventMouseButton.new()
        event.position=xy
        event.global_position=xy
        event.pressed=pressed
        event.button_index=MOUSE_BUTTON_LEFT
        event.button_mask=MOUSE_BUTTON_MASK_LEFT if pressed else 0
        view.get_viewport().push_input(event,true)

func record(e):
    rows.append(e)
    if e.kind=="hit":
        print("hit ",e.v," at ",view.exercise.fight.tick if view.exercise.fight else -1," wait ",(e.draw_us-e.due)/1000.,"ms")
    if e.kind=="patch":
        print("detail ",e.v," inference ",e.info.inference_ms,"ms")

func stamp():
    if live:
        stamps.append(Time.get_ticks_usec())
        focus.append(int(DisplayServer.window_is_focused()))

func save(name,data):
    var f=FileAccess.open(out+name+".json",FileAccess.WRITE)
    f.store_string(JSON.stringify(data,"  ")+"\n")
    f.close()

func keep_samples(tag):
    var dir=ProjectSettings.globalize_path(out+tag)
    DirAccess.make_dir_recursive_absolute(dir)
    for name in DirAccess.get_files_at(view.folder+"samples"):
        var err=DirAccess.copy_absolute(view.folder+"samples/"+name,dir+"/"+name)
        assert(err==OK)
    var f=FileAccess.open(dir+"/atlas.rgba",FileAccess.WRITE)
    f.store_buffer(view.atlas.get_data().slice(0,1536*768*4))
    f.close()

func run(root):
    view=root
    view.presented.connect(record)
    RenderingServer.frame_post_draw.connect(stamp)
    print("Trial folder ",view.folder)
    while not view.online:await view.get_tree().process_frame
    var args=OS.get_cmdline_user_args()
    if "--gallery" in args:
        await gallery()
    else:
        await play("base")
        if not "--check" in args:
            await play("cold")
            for name in ["reactive","early","small","fast","flank","reserve"]:await play(name)
            save("runs",records)
        else:save("check",records)
    RenderingServer.frame_post_draw.disconnect(stamp)
    view.presented.disconnect(record)
    print("SALVO COMPLETE ",records.size())
    view.get_tree().quit()

func reset_all():
    if view.in_battle:view.battle()
    view.clear_wall()
    while not view.online:await view.get_tree().process_frame
    view.seed_gen.seed=8812
    view.mode(2)
    rows.clear()
    for n in 15:await RenderingServer.frame_post_draw

func play(label):
    await reset_all()
    view.rendering=label!="base"
    view.early=label!="reactive"
    view.res=256 if label=="small" else 384
    view.travel=.4
    var interval=80000 if label=="fast" else 320000
    var spots=SPOTS.duplicate(true)
    if label=="flank":spots[0]=[146,44]
    view.battle()
    view.battle()
    for n in 10:await RenderingServer.frame_post_draw
    print("START ",label)
    stamps.clear()
    focus.clear()
    if label=="cold":
        boot=Time.get_ticks_usec()
        view.send({"op":"activate"})
    start=Time.get_ticks_usec()
    live=true
    view.exercise.items[1 if label=="reserve" else 0].pressed.emit()
    var fired=0
    var first=view.sequence
    var ended=0
    var seen_load=0
    var initial=view.wall.mesh
    var opening_ticks=[]
    var version=0
    while true:
        await view.get_tree().process_frame
        var now=Time.get_ticks_usec()
        if view.loaded and seen_load==0:seen_load=now
        if fired<spots.size() and now-start>=240000+interval*fired:
            click(spots[fired])
            fired+=1
        if now-start<620000 and (view.revision!=0 or initial!=view.wall.mesh or view.exercise.fight.gap):
            view.fail("Wall changed before arrival")
            return
        if view.revision!=version:
            opening_ticks.append([view.revision,view.exercise.fight.tick,view.exercise.fight.gap])
            version=view.revision
        if ended==0 and view.exercise.fight.result!="":
            ended=now
            live=false
        if ended and view.revision==4 and view.jobs.is_empty() and rows.size()==(4 if label=="base" else 8):break
        if now-start>35000000 or view.degraded:
            view.fail("Incomplete salvo "+label)
            return
    var actual=view.exercise.fight.evidence()
    if actual.deaths.min()<=0 or view.sequence!=first+4 or stamps.size()<50:
        view.fail("Invalid firing or battle record")
        return
    var f=FileAccess.open(out+label+".csv",FileAccess.WRITE)
    f.store_line("post_draw_us,focused")
    for i in stamps.size():f.store_line("%d,%d"%[stamps[i],focus[i]])
    f.close()
    var run={"name":label,"events":rows.duplicate(true),"fight":actual,"start_us":start,"end_us":ended,
       "wall_transitions":opening_ticks,"resolution":view.res,"early":view.early,"step_us":interval,
       "viewport":str(view.get_viewport().get_texture().get_image().get_size()),"cap":Engine.max_fps,
       "vsync":DisplayServer.window_get_vsync_mode(),"model":view.startup}
    if label=="cold":run.ready_ms=(seen_load-boot)/1000.
    records.append(run)
    save("progress",records)
    if label in ["early","small","reactive","fast"]:keep_samples(label)
    print("RESULT ",label," ",actual.result," ",actual.deaths," ",stamps.size()," frames ",opening_ticks)
    if label in ["early","flank","reserve"]:
        view.battle()
        await view.shoot("salvo/"+label+"_battle")
        view.battle()

func triptych(name):
    var mesh=view.wall.mesh
    var solid=view.defense_cells()
    for i in [0,1,2]:
        view.mode(i)
        await view.shoot("salvo/"+name+"_"+str(i))
        assert(view.wall.mesh==mesh and view.defense_cells()==solid)

func gallery():
    view.send({"op":"activate"})
    await reset_all()
    while not view.loaded:await view.get_tree().process_frame
    view.hud.hide()
    await triptych("opening")
    for i in SPOTS.size():
        var version=view.revision
        var before=view.wall.mesh
        var old=view.atlas.get_data()
        click(SPOTS[i])
        if i==0:
            await view.get_tree().create_timer(.19).timeout
            assert(version==view.revision and before==view.wall.mesh and old==view.atlas.get_data())
            await view.shoot("salvo/flight")
        var deadline=Time.get_ticks_msec()+12000
        while view.revision==version or view.jobs.size()>0:
            if Time.get_ticks_msec()>deadline:
                view.fail("Missing shot")
                return
            await view.get_tree().process_frame
        if i==0:
            await view.get_tree().create_timer(.14).timeout
            await view.shoot("salvo/smoke")
        await view.get_tree().create_timer(1.55).timeout
        assert(view.revision==i+1)
        await triptych("step"+str(i+1))
        var file=FileAccess.open(out+"step"+str(i+1)+".rgba",FileAccess.WRITE)
        file.store_buffer(view.atlas.get_data().slice(0,1536*768*4))
        file.close()
    keep_samples("gallery")
    view.hud.show()
    await view.shoot("salvo/controls")
    view.hud.hide()
    view.focus=Vector3(.70,1.69,0)
    view.zoom=1.88
    view.yaw=.46
    view.orbit()
    await triptych("close")
    # Empty cells are a real miss. Reuse the same click path and verify no new texture or mesh.
    view.focus=Vector3(0,1.42,0)
    view.yaw=.29
    view.zoom=1.
    view.orbit()
    var prior=view.atlas.get_data()
    var same=view.wall.mesh
    click(SPOTS[0])
    await view.get_tree().create_timer(.72).timeout
    assert(rows[-1].kind=="miss" and view.wall.mesh==same and prior==view.atlas.get_data())
    save("gallery",rows)
    # Test a cancelled shot with an early result still in flight.
    view.travel=2.4
    click([56,153])
    await view.get_tree().create_timer(.48).timeout
    assert(not view.patches.is_empty() and view.revision==4)
    await reset_all()
    await view.get_tree().create_timer(2.5).timeout
    assert(view.revision==0 and view.jobs.is_empty() and view.patches.is_empty())
    print("PASS same mesh across all three layers, pre-impact isolation, through-shot and reset")
