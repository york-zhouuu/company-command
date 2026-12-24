extends RefCounted
var v
var root
var work
var out
func begin(stage):
    v=stage
    root=v.get_tree()
    out=ProjectSettings.globalize_path(v.OUT).simplify_path()+"/"
    work=ProjectSettings.globalize_path("res://../.work/blast/").simplify_path()+"/"
    Engine.max_fps=0
    v.ui.hide()
    while not v.online:await root.sampled
    if "--checkplay" in v.args:
        await controls()
    elif "--cost" in v.args:
        await batches()
    elif "--audit" in v.args:
        await audit()
    elif "--film" in v.args:
        await film()
    else:await bench()
    root.quit()

func reset(choice,cam=1,fight=false,reinforce=false,manual=false):
    v.camera(cam)
    v.start_round(choice,fight,reinforce,manual)
    while not v.online or v.restart_after_load:await root.sampled
    for j in 5:await root.sampled
func snap(name):
    for j in 2:await root.sampled
    var im=v.get_viewport().get_texture().get_image()
    var err=im.save_png(name+".png")
    assert(err==OK)
func audit():
    await reset(2)
    for n in 251:
        while not v.tick_to(n/50.,true):await root.sampled
        await root.sampled
        if n in [36,47,83,103,141,225]:
            for opt in [2,1]:
                v.choose(opt)
                await snap(work+"audit_%d_%d"%[n,opt])
            if n==83:
                v.camera(0)
                v.choose(2)
                await snap(work+"normal")
                v.camera(1)
            v.choose(2)
        if n%50==0:print("frame ",n," hits ",v.revision)
    assert(v.revision==4)
func film():
    var proofs=[]
    var image_keys=[0,36,47,52,68,83,104,134,174,232]
    for cam in 2:
        for choice in 4:
            await reset(choice,cam)
            var label="cam%d_%d"%[cam,choice]
            DirAccess.make_dir_recursive_absolute(work+label)
            var bounds=[]
            for n in 260:
                while not v.tick_to(n/50.,true):await root.sampled
                await root.sampled
                var im=v.get_viewport().get_texture().get_image()
                if im.get_format()!=Image.FORMAT_RGBA8:im.convert(Image.FORMAT_RGBA8)
                assert(im.get_size()==Vector2i(1280,820))
                var err=im.save_jpg(work+label+"/%03d.jpg"%n,.985)
                assert(err==OK)
                if n==20:
                    for x in [-3.2,3.2]:
                        for y in [0.,3.2]:
                            for z in [-.18,.18]:
                                var xy=v.cam.unproject_position(Vector3(x,y,z))
                                bounds.append([xy.x,xy.y])
                if n in image_keys and choice<3:
                    var code=im.save_png(work+"%s_%d.png"%[label,n])
                    assert(code==OK)
            var record=finish()
            record.key=label
            record.bound=bounds
            proofs.append(record)
            print("recorded ",label,"   ",record.battle.deaths)
    # Run the deployment commands through the existing playable exercise.
    var buttons=[]
    v.ui.show()
    for order in 2:
        await reset(2,0,true,order==1)
        v.exercise.reset()
        v.exercise.items[order].pressed.emit()
        for n in 96:
            while not v.tick_to(n/20.,true):await root.sampled
            await root.sampled
            if n==35 and order==0:await snap(out+"fight")
        buttons.append(finish())
    await reset(2,0,false,false,true)
    v.launch(Vector2i(v.SPOTS[0][0],v.SPOTS[0][1]),0.)
    while not v.tick_to(.40,true):await root.sampled
    assert(v.revision==1 and v.plume.volumes.size()==1)
    var original=v.wall.mesh
    v.launch(Vector2i(v.SPOTS[0][0],v.SPOTS[0][1]),.40)
    while not v.tick_to(.8,true):await root.sampled
    assert(v.wall.mesh==original and v.plume.volumes.size()==1 and v.log_events[1].kind=="miss")
    save_json("scenes",{"frames":260,"rate":50,"shots":v.SPOTS,"takes":proofs,"commands":buttons,"through":v.log_events})
    print("PASS four impacts, deployment, empty hole")


func save_json(name,data):
    FileAccess.open(out+name+".json",FileAccess.WRITE).store_string(JSON.stringify(data,"  ")+"\n")

func finish():
    assert(v.revision==4)
    assert(v.log_events.size()==4)
    v.tick_to(18.2)
    var p=v.exercise.fight.evidence()
    assert(not p.result.is_empty() and p.deaths.min()>0)
    return {"events":v.log_events.duplicate(true),"battle":p}

func bench():
    var vp=v.get_viewport().get_viewport_rid()
    var gpu=RenderingServer.has_method("viewport_get_measured_render_time_gpu")
    if gpu:RenderingServer.viewport_set_measure_render_time(vp,true)
    var results=[]
    var options=[[60,0,3],[0,0,2],[0,1,2]]
    var groups=[[0,1,2,3],[1,2],[2,1]]
    for i in [3,1,2,0]:
        await reset(i,0)
        for frame in 45:
            while not v.tick_to(.05*frame,true):await root.sampled
            await root.sampled
    for ix in options.size():
        var row=options[ix]
        var group=groups[ix]
        Engine.max_fps=row[0]
        for repeat in row[2]:
            for k in group.size():
                var variant=group[(k+repeat)%group.size()]
                var key="v%d_c%d_%d_%d"%[variant,row[1],row[0],repeat]
                await reset(variant,row[1])
                for j in 15:await root.sampled
                var timestamps=[]
                var start=Time.get_ticks_usec()
                var last=start
                var shown=0
                while last-start<4580000:
                    var at=(last-start)*.000001
                    v.tick_to(at)
                    await root.sampled
                    last=Time.get_ticks_usec()
                    var measured=RenderingServer.viewport_get_measured_render_time_gpu(vp) if gpu else 0.
                    timestamps.append([last-start,measured,v.revision])
                    while shown<v.log_events.size():
                        v.log_events[shown].draw_at=(last-start)*.000001
                        shown+=1
                var proof=finish()
                var file=FileAccess.open(out+key+".csv",FileAccess.WRITE)
                file.store_line("elapsed_us,gpu_ms,revision")
                for stamp in timestamps:file.store_line("%d,%.6f,%d"%stamp)
                file.close()
                var fps=timestamps.size()*1000000./(last-start)
                results.append({"key":key,"frames":timestamps.size(),"choice":variant,"span":v.cam.size,"cap":row[0],"rep":repeat,"run":proof})
                print(key,"  fps ",snappedf(fps,.1),"  gpu ",timestamps[100][1] if timestamps.size()>100 else -1,"  ",proof.battle.deaths)
                save_json("timing",{"adapter":RenderingServer.get_video_adapter_name(),"engine":Engine.get_version_info().string,"map_us":v.plume.maps_us,"flow_us":v.plume.field_us,"image_bytes":v.plume.image_bytes,"tests":results})

# Fixed work, no OS frame pacing between these draws. Include one synchronous readback per block.
func batches():
    var rows=[]
    for cam in 2:
        await reset(2,cam)
        for n in 41:
            while not v.tick_to(n*.04,true):await root.sampled
            await root.sampled
        assert(v.revision==4)
        for cycle in 9:
            for j in 4:
                var opt=(cycle+j)%4
                v.choose(opt)
                v.plume.move(1.6,opt)
                for warm in 4:await root.sampled
                var image=v.get_viewport().get_texture().get_image()
                var t=Time.get_ticks_usec()
                for f in 40:
                    v.plume.move(1.60+f*.016,opt)
                    RenderingServer.force_draw(false)
                var last=v.get_viewport().get_texture().get_image()
                var cost=Time.get_ticks_usec()-t
                assert(last.get_size()==Vector2i(1280,820))
                assert(last.get_data()!=image.get_data())
                if cycle>0:
                    rows.append({"span":v.cam.size,"mode":opt,"batch":cycle,"count":40,"us":cost})
            print("burst ",cam," ",cycle)
    save_json("batches",rows)

func press(k):
    var e=InputEventKey.new()
    e.pressed=true
    e.keycode=k
    v._unhandled_input(e)
func controls():
    v.ui.show()
    await reset(2,0)
    press(KEY_SPACE)
    assert(not v.run)
    press(KEY_SPACE)
    assert(v.run)
    for k in 4:
        press(KEY_1+k)
        assert(v.profile==k and v.layer==(0 if k==0 else 1))
    press(KEY_3)
    press(KEY_V)
    assert(is_equal_approx(v.cam.size,12))
    press(KEY_S)
    assert(v.speed==.25)
    press(KEY_S)
    press(KEY_M)
    while not v.online:await root.sampled
    assert(not v.auto_salvo)
    var xy=v.cam.unproject_position(Vector3(.44,1.52,.18))
    for down in [true,false]:
        var click=InputEventMouseButton.new()
        click.position=xy
        click.button_index=MOUSE_BUTTON_LEFT
        click.pressed=down
        v._unhandled_input(click)
    while not v.tick_to(.4,true):await root.sampled
    assert(v.revision==1)
    press(KEY_B)
    while not v.online:await root.sampled
    for i in 2:
        assert(v.in_battle and v.exercise.visible)
        v.exercise.reset()
        v.exercise.items[i].pressed.emit()
        for n in 98:
            while not v.tick_to(n*.02,true):await root.sampled
            await root.sampled
            if n==87 and i==0:await snap(out+"fight")
        var evidence=finish()
        assert(("守住" in evidence.battle.result)==(i==1))
        if not i:
            v.exercise.items[3].pressed.emit()
            while not v.online:await root.sampled
            assert(v.revision==0)
    press(KEY_B)
    while not v.online:await root.sampled
    assert(v.auto_salvo and not v.in_battle)
    print("PASS pause, 4 views, zoom, slow, manual click, battle commands, redeploy, replay")
