extends Node

# Local worker. No network transport and no blocking wait on the game thread.
signal finished(info)
signal failed(message)
var host
var regions=JSON.parse_string(FileAccess.get_file_as_string("res://data/klein/regions.json"))
var base=ProjectSettings.globalize_path("res://../")
var folder:=""
var worker:=-1
var serial:=0
var pending:={}
var loaded:={}
var current:={}
var live:=false
var small:=false
var status:=""
var launched_at:=0
var requested_at:=0
var poll_left:=0.
var last_label:=""
var cached:={}
var cache_path=ProjectSettings.globalize_path("res://../.cache/wall-klein-v1/")
var problem:=""
var benchmark:=false
var seed_seq:=RandomNumberGenerator.new()

func setup(root):
    host=root
    seed_seq.randomize()
    DirAccess.make_dir_recursive_absolute(cache_path)

func _exit_tree():
    shutdown()

func shutdown():
    if worker>0:
        var stop=FileAccess.open(folder+"/stop",FileAccess.WRITE)
        if stop:stop.close()
    pending.clear()
    loaded.clear()
    worker=-1
    live=false

func fail(reason:String):
    problem=reason
    status="4B 未完成，请查看 "+folder+"/worker.log"
    push_error(reason)
    shutdown()
    failed.emit(reason)

func boot():
    if worker>0:return
    problem=""
    launched_at=Time.get_ticks_usec()
    folder=base+".work/klein-live/"+str(OS.get_process_id())+"-"+str(launched_at)
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:
        fail("Unable to create "+folder)
        return
    var python=base+".klein/bin/python"
    if not FileAccess.file_exists(python):
        fail("Missing local Python runtime. See README.md.")
        return
    worker=OS.create_process(python,["-B",base+"klein_worker.py","--serve",folder,"--parent",str(OS.get_process_id())])
    if worker<=0:fail("Cannot start local generation process")

func request(key:String,seed:int=-1,low:bool=false):
    if key not in regions:return
    boot()
    if worker<=0:return
    serial+=1
    requested_at=Time.get_ticks_usec()
    if seed<0:seed=seed_seq.randi_range(1,2147483646)
    pending={"id":serial,"key":key,"seed":seed,"small":low}
    var file=FileAccess.open(folder+"/request.tmp",FileAccess.WRITE)
    if not file:
        fail("Cannot write patch request")
        return
    file.store_string(JSON.stringify(pending))
    file.close()
    if DirAccess.rename_absolute(folder+"/request.tmp",folder+"/request.json")!=OK:
        fail("Cannot publish patch request")
    status=""

func read(name:String):
    var path=folder+"/"+name+".json"
    if not FileAccess.file_exists(path):return {}
    var msg=JSON.parse_string(FileAccess.get_file_as_string(path))
    return msg if msg is Dictionary else {}

func observe():
    var error=read("failed")
    if not error.is_empty():
        fail(error.error)
        return
    if not OS.is_process_running(worker):
        fail("Model process stopped. See "+folder)
        return
    if loaded.is_empty():
        loaded=read("ready")
        if loaded.is_empty():return
        loaded.startup_ms=(Time.get_ticks_usec()-launched_at)/1000.
    if pending.is_empty():return
    var result=read("done")
    if int(result.get("id",-1))!=serial:return
    if result.key!=pending.key or int(result.seed)!=pending.seed:
        fail("Stale model response")
        return
    var start=Time.get_ticks_usec()
    var image=Image.load_from_file(folder+"/"+result.key+".png")
    if image==null or image.get_width()!=int(result.width) or image.get_height()!=int(result.height):
        fail("Invalid generated texture")
        return
    image.generate_mipmaps()
    current[result.key]=ImageTexture.create_from_image(image)
    if not benchmark:
        # Retain one result per preset. Only the latest request is accepted.
        var dst=cache_path+result.key
        if DirAccess.copy_absolute(folder+"/"+result.key+".png",dst+".tmp")==OK:
            DirAccess.rename_absolute(dst+".tmp",dst+".png")
            DirAccess.copy_absolute(folder+"/"+result.key+".json",dst+".json")
    pending.clear()
    bind_patch()
    result.ingest_ms=(Time.get_ticks_usec()-start)/1000.
    result.request_ms=(Time.get_ticks_usec()-requested_at)/1000.
    result.startup_ms=loaded.startup_ms
    result.tick=host.exercise.fight.tick if host.in_battle else -1
    status="已更新 %s   ·   %d × %d   ·   %.2f 秒"%[host.NAMES[host.KEYS.find(result.key)],result.width,result.height,result.request_ms/1000.]
    finished.emit(result)

func bind_patch():
    if host.daylight==null:return
    var mat=host.daylight.mats[0]
    mat.set_shader_parameter("patch_strength",0.)
    if host.layer!=4 or not host.scene:return
    var key=host.KEYS[host.scene]
    if benchmark and not current.has(key):return
    if not current.has(key) and not cached.has(key):
        var path="res://data/klein/"+key+"_4b.png"
        var saved=cache_path+key
        if FileAccess.file_exists(saved+".png") and FileAccess.file_exists(saved+".json"):
            var record=JSON.parse_string(FileAccess.get_file_as_string(saved+".json"))
            if record is Dictionary and record.get("key")==key and record.get("output_sha256")==FileAccess.get_sha256(saved+".png"):
                var ref="res://data/klein/"+key+("_small.png" if record.get("small",false) else "_ref.png")
                if FileAccess.get_sha256(ref)==record.get("input_sha256"):path=saved+".png"
        if FileAccess.file_exists(path):
            var im=Image.load_from_file(path)
            if im!=null and not im.is_empty():
                im.generate_mipmaps()
                cached[key]=ImageTexture.create_from_image(im)
    var tex=current.get(key,cached.get(key))
    if tex==null:return
    var rect=regions[key].uv
    mat.set_shader_parameter("patch_box",Vector4(rect[0],rect[1],rect[2],rect[3]))
    mat.set_shader_parameter("detail_patch",tex)
    mat.set_shader_parameter("patch_strength",.84)

func on_deploy():
    if live and not benchmark and host.layer==4 and host.scene and pending.is_empty():
        request(host.KEYS[host.scene],-1,small)

func action():
    if not host.scene or benchmark:return
    live=true
    host.select(8)
    request(host.KEYS[host.scene],-1,small)

func _process(dt):
    poll_left-=dt
    if poll_left>0.:return
    poll_left=.016 if not pending.is_empty() else .10
    if worker>0:observe()
    if host.note==null:return
    if host.layer!=4 and pending.is_empty():
        if not last_label.is_empty():
            host.note.text=host.HINT if not host.in_battle else host.BATTLE_HINT
            last_label=""
        return
    var line=status
    if not pending.is_empty():
        var stage="加载模型" if loaded.is_empty() else "后台生成"
        line="%s %s   ·   %.1f 秒"%[stage,host.NAMES[host.KEYS.find(pending.key)],(Time.get_ticks_usec()-requested_at)/1000000.]
    elif not host.scene:
        line="完好墙体无需生成"
    elif line.is_empty():
        line="已生成" if current.has(host.KEYS[host.scene]) else ("已加载贴图" if cached.has(host.KEYS[host.scene]) else "等待生成")
    var caption="4B   ·   %s    |    %d FPS    |    G 生成    C %s    F 对照    X 卸载"%[line,Engine.get_frames_per_second(),"小图" if small else "标准"]
    if caption!=last_label:
        host.note.text=caption
        last_label=caption
