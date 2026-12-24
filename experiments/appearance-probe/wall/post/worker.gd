extends RefCounted
var folder
var pid=-1
var began
var index=-1
var obsolete=false
func start(leader=-1):
    began=Time.get_ticks_usec()
    index=leader
    var root=ProjectSettings.globalize_path("res://../").simplify_path()+"/"
    folder=root+".work/post/vlm-"+str(OS.get_process_id())+"-"+str(began)+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    var opts=PackedStringArray(["-B",root+"post_plan.py",folder])
    if leader<0:opts.append("--wait")
    else:opts.append_array(PackedStringArray(["--only",str(leader)]))
    pid=OS.create_process(root+".mlx/bin/python",opts)
func has(file):
    return FileAccess.file_exists(folder+file+".json")
func failed():
    return pid<0 or not OS.is_process_running(pid) or Time.get_ticks_usec()-began>120000000
func release(i):
    FileAccess.open(folder+"go"+str(i)+".json",FileAccess.WRITE).store_string("{}")
func read(file):
    return JSON.parse_string(FileAccess.get_file_as_string(folder+file+".json"))
func result(i):
    return read("proposed"+str(i))

