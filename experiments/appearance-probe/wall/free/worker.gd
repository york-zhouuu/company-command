extends RefCounted
var folder
var pid=-1
var tick=0
var last=0
var face=0
var imagefile
var view
var vp
var began
var index=-1
var obsolete=false
var base
var background=not ("--sync" in OS.get_cmdline_user_args())
var preview_thread=Thread.new()
var final_thread=Thread.new()
var final_mesh
var final_us
var start_us
var batch=[]
var job=""
const Geometry=preload("res://free/geometry.gd")
func start(owner,id=-1,mode="live"):
    index=id
    base=ProjectSettings.globalize_path("res://../").simplify_path()+"/"
    folder=base+".work/free/session-"+str(OS.get_process_id())+"-"+str(Time.get_ticks_usec())+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    vp=SubViewport.new()
    vp.render_target_update_mode=SubViewport.UPDATE_DISABLED
    vp.size=Vector2i(896,574)
    vp.own_world_3d=true
    vp.msaa_3d=Viewport.MSAA_4X
    owner.add_child(vp)
    view=preload("res://free/preview.gd").new()
    vp.add_child(view)
    var opts=PackedStringArray(["-B",base+"free_plan.py",folder,"--look"])
    if mode=="measure":opts.append("--wait")
    if mode=="save":opts.append("--save")
    if "--direct" in OS.get_cmdline_user_args():opts.append("--direct")
    if "--brief" in OS.get_cmdline_user_args():opts.append("--brief")
    if "--quota" in OS.get_cmdline_user_args():opts.append("--quota")
    if "--retry" in OS.get_cmdline_user_args():opts.append("--retry")
    if id>=0:opts.append_array(PackedStringArray(["--only",str(id)]))
    began=Time.get_ticks_usec()
    pid=OS.create_process(base+".mlx/bin/python",opts)
func has(tag):return FileAccess.file_exists(folder+tag+".json")
func read(tag):return JSON.parse_string(FileAccess.get_file_as_string(folder+tag+".json"))
func result(i):return read("proposed"+str(i))
func release(i):FileAccess.open(folder+"go"+str(i)+".json",FileAccess.WRITE).store_string("{}")
func failed():return pid<0 or not OS.is_process_running(pid) or Time.get_ticks_usec()-began>240000000
func dispose():
    if preview_thread.is_started():preview_thread.wait_to_finish()
    if final_thread.is_started():final_thread.wait_to_finish()
    vp.queue_free()
func build(actions):
    return Geometry.new().bake(actions)
func send_image(im,path):
    return im.save_png(path)
func prepared(i):
    if not has("proposed"+str(i)):return false
    if final_thread.is_started():
        if final_thread.is_alive():return false
        final_mesh=final_thread.wait_to_finish()
    else:
        var work=result(i).state.actions
        start_us=Time.get_ticks_usec()
        if background:
            var err=final_thread.start(build.bind(work))
            assert(err==OK)
            return false
        final_mesh=build(work)
    final_us=Time.get_ticks_usec()-start_us
    return true
func show_preview(mesh):
    face=view.install(batch,mesh)
    imagefile=folder+"input"+str(last)+".png"
    tick=3
func publish(err):
    assert(err==OK)
    var name=folder+"done"+str(last)+".json"
    FileAccess.open(name+".tmp",FileAccess.WRITE).store_string(JSON.stringify({"face":face}))
    var ok=DirAccess.rename_absolute(name+".tmp",name)
    assert(ok==OK)
    last+=1
    tick=0
func pump():
    if preview_thread.is_started():
        if preview_thread.is_alive():return
        var result_data=preview_thread.wait_to_finish()
        if job=="write":
            publish(result_data)
            return
        show_preview(result_data)
    if tick==0 and has("draw"+str(last)):
        batch=read("draw"+str(last)).actions
        if background:
            job="mesh"
            var err=preview_thread.start(build.bind(batch))
            assert(err==OK)
            return
        show_preview(build(batch))
    if tick>1:
        vp.render_target_update_mode=SubViewport.UPDATE_ONCE
        tick-=1
    elif tick==1:
        var im=vp.get_texture().get_image()
        if background:
            job="write"
            var err=preview_thread.start(send_image.bind(im,imagefile))
            assert(err==OK)
        else:publish(send_image(im,imagefile))
