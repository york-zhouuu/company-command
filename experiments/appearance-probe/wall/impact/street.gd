extends Node3D
const Maker=preload("res://impact/objects.gd")
const Paint=preload("res://street/surface.gdshader")
const ROOT="res://../views/street/maps/"
var truck:MeshInstance3D
var face:MeshInstance3D
var house:MeshInstance3D
var wreck=[]
var mats=[]
var pieces
var rich=false
var version=-1
var shop=0
var cam=Camera3D.new()

static func prepare():
    var m=Maker.new()
    var stock={"street":m.street(),"frames":[],"facades":[],"cars":[],"base":[],"map":{}}
    for n in 3:
        stock.frames.append(m.building(n))
        stock.facades.append(m.display_front(n))
        var im=Image.load_from_file(ROOT+"base%d.png"%mini(n,1))
        im.generate_mipmaps()
        stock.base.append(ImageTexture.create_from_image(im))
    for c in [false,true]:stock.cars.append(m.truck(c))
    for pair in [["grain","gravel_concrete_03_Diffuse"],["grain_n","gravel_concrete_03_nor_gl"],["dust","gravel_ground_01_Diffuse"],["brick","brick_wall_006_Diffuse"]]:
        var im=Image.load_from_file("res://data/daylight/"+pair[1]+".jpg")
        im.generate_mipmaps()
        stock.map[pair[0]]=ImageTexture.create_from_image(im)
    return stock

func item(mesh,mat):
    var obj=MeshInstance3D.new()
    obj.mesh=mesh
    obj.material_override=mat
    add_child(obj)
    return obj

func create(stock,mode):
    pieces=stock
    rich=mode==2
    var env=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("889398")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("cdd8ef")
    env.ambient_light_energy=.53
    env.tonemap_mode=Environment.TONE_MAPPER_ACES
    env.ssao_enabled=true
    env.ssao_radius=.91
    env.ssao_intensity=3.4
    env.ssao_power=1.6
    env.ssao_light_affect=.76
    cam.environment=env
    add_child(cam)
    cam.projection=Camera3D.PROJECTION_ORTHOGONAL
    cam.keep_aspect=Camera3D.KEEP_WIDTH
    cam.far=180
    camera(.43)
    for sun in [true,false]:
        var light=DirectionalLight3D.new()
        light.rotation_degrees=Vector3(-44,-46,0) if sun else Vector3(-20,117,0)
        light.light_color=Color("ffeacf" if sun else "c4daee")
        light.light_energy=1.20 if sun else .27
        light.shadow_enabled=sun
        light.directional_shadow_max_distance=96
        light.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
        light.shadow_normal_bias=.58
        light.shadow_blur=1.5
        add_child(light)
    for hero in [false,true]:
        var mat=ShaderMaterial.new()
        mat.shader=Paint
        for k in stock.map:mat.set_shader_parameter(k,stock.map[k])
        mat.set_shader_parameter("hero",hero)
        mat.set_shader_parameter("white",mode==0)
        mat.set_shader_parameter("substrate",stock.base[0])
        mats.append(mat)
    item(stock.street,mats[0])
    house=item(stock.frames[0][0],mats[1])
    face=item(stock.facades[0],mats[0])
    truck=item(stock.cars[int(rich)],mats[0])
    for i in 2:wreck.append(item(null,mats[0]))

func camera(yaw):
    var center=Vector3(1.12,2.43,.05)
    cam.size=34.
    cam.position=center+Vector3(sin(yaw)*cos(.55),sin(.55),cos(yaw)*cos(.55))*65.
    cam.look_at(center)

func reset(market,x):
    version=-1
    shop=market
    var m=Maker.new()
    for i in 2:wreck[i].mesh=m.wreck(rich,shop,i+1,x)

func advance(n,x,arrival,fall):
    if n!=version:
        version=n
        house.mesh=pieces.frames[n][0]
        face.mesh=pieces.facades[n]
        mats[1].set_shader_parameter("substrate",pieces.base[n])
        wreck[0].visible=n>=1
        wreck[1].visible=n>=2
    var yaw=-.68
    var z=1.42+arrival
    truck.position=Vector3(x+tan(yaw)*z,.036-.065*fall,z)
    truck.rotation=Vector3(-.027*fall,yaw,.061*fall)
    wreck[0].position.y=0
    wreck[1].position.y=(1.-fall)*2.86
    wreck[1].rotation.z=(1.-fall)*.14
