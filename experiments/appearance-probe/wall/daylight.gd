extends RefCounted

const Fragments = preload("res://fragments.gd")
const PLAINS = ["brick_wall_006","gravel_concrete_03","gravel_ground_01"]
const SURFACE = preload("res://daylight.gdshader")
const YARD = preload("res://yard.gdshader")
var mats := []
var yard := ShaderMaterial.new()
var scatter := {}
var maps := {}

func load_map(file:String):
    if not maps.has(file):
        var im=Image.load_from_file("res://data/daylight/"+file)
        assert(not im.is_empty())
        im.generate_mipmaps()
        maps[file]=ImageTexture.create_from_image(im)
    return maps[file]

func bind_set(mat, name:String, index:int):
    const SUFFIXES={"":"Diffuse", "_n":"nor_gl", "_arm":"arm"}
    for part in SUFFIXES:
        var suffix=SUFFIXES[part]
        mat.set_shader_parameter(name+part,load_map(PLAINS[index]+"_"+suffix+".jpg"))

func _init():
    yard.shader=YARD
    bind_set(yard,"grit",2)
    yard.set_shader_parameter("chips",load_map(PLAINS[1]+"_Diffuse.jpg"))
    for i in 3:
        var mat=ShaderMaterial.new()
        mat.shader=SURFACE
        bind_set(mat,"brick",0)
        bind_set(mat,"stone",1)
        mat.set_shader_parameter("paint",load_map("weather.png"))
        mat.set_shader_parameter("part",i)
        mats.append(mat)

func show_state(view,key:String,index:int):
    if not scatter.has(key):
        var debris=Fragments.new()
        var mesh=debris.scatter(index)
        debris.contact.generate_mipmaps()
        scatter[key]=[mesh,ImageTexture.create_from_image(debris.contact)]
    mats[0].set_shader_parameter("decay",load_map(key+".png"))
    view.wall.set_surface_override_material(0,mats[0])
    view.wall.set_surface_override_material(1,mats[1])
    view.rubble.mesh=scatter[key][0]
    view.rubble.material_override=mats[2]
    yard.set_shader_parameter("contact",scatter[key][1])
    yard.set_shader_parameter("damage",[0.,.06,.65,1.][index])
    view.floor_node.material_override=yard
