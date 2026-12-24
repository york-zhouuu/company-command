extends RefCounted
const SHADER=preload("res://blast/plume.gdshader")
const BASE="res://data/blast/"
const LIFETIME=2.76
var field=ImageTexture3D.new()
var bank=[]
var volumes=[]
var maps_us=0
var field_us=0
var image_bytes=0

func prepare():
    var begin=Time.get_ticks_usec()
    var stream=FileAccess.open(BASE+"flow.bin",FileAccess.READ)
    var slices:Array[Image]=[]
    for z in 96:
        slices.append(Image.create_from_data(96,96,false,Image.FORMAT_RGBA8,stream.get_buffer(96*96*4)))
    var err=field.create(Image.FORMAT_RGBA8,96,96,96,false,slices)
    assert(err==OK)
    field_us=Time.get_ticks_usec()-begin
    begin=Time.get_ticks_usec()
    for n in 6:
        var img=Image.load_from_file(BASE+"vol%d.png"%n)
        assert(img!=null and img.get_width()==512)
        img.convert(Image.FORMAT_RGBA8)
        img.generate_mipmaps()
        image_bytes+=img.get_data_size()
        bank.append(ImageTexture.create_from_image(img))
    maps_us=Time.get_ticks_usec()-begin

func attach(fx,at,idx):
    fx.set_process(false)
    var material=ShaderMaterial.new()
    material.shader=SHADER
    var image=[3,0,1,3][idx%4]
    material.set_shader_parameter("flow",field)
    material.set_shader_parameter("dust",bank[image])
    material.set_shader_parameter("cross_dust",bank[[0,3,3,1][idx%4]])
    material.set_shader_parameter("jet",bank[2])
    material.set_shader_parameter("ember",bank[5-idx%2])
    material.set_shader_parameter("dust_scale",.302 if image==0 else .474)
    material.set_shader_parameter("variant",float(idx+1)*2.25)
    var cloud=MeshInstance3D.new()
    var cube=BoxMesh.new()
    cube.size=Vector3(2,2,2)
    cloud.mesh=cube
    cloud.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    cloud.material_override=material
    fx.add_child(cloud)
    var grit=preload("res://blast/grit.gd").new()
    fx.add_child(grit)
    grit.init_grit(idx,fx.position.y)
    volumes.append([fx,cloud,material,at,idx,grit])

func move(clock,choice):
    for i in range(volumes.size()-1,-1,-1):
        var entry=volumes[i]
        var fx=entry[0]
        var cloud=entry[1]
        var mat=entry[2]
        var t=maxf(0.,clock-entry[3])
        if t>=LIFETIME:
            fx.queue_free()
            volumes.remove_at(i)
            continue
        fx.move(t)
        for puff in fx.puffs:puff[0].visible=choice==3 and t<1.5
        for piece in fx.chips:piece[0].visible=piece[0].visible and t<1.5
        cloud.visible=choice in [1,2]
        entry[5].visible=cloud.visible and t<.78
        if entry[5].visible:entry[5].sample_grit(t)
        if choice==0:fx.flash.light_energy=0.
        if not cloud.visible:continue
        fx.flash.light_energy=7.5*(1.-smoothstep(.025,.19,t))
        var push=1.-exp(-8.2*t)
        var size=.30+1.09*push+.57*sqrt(t)
        var scale3=Vector3(size*1.11,size,size*.81)
        cloud.scale=scale3
        cloud.position=Vector3(.44*t*sqrt(t)+.065*sin(entry[4]*2.1)*push,.29*t+.39*t*t/(1.+.53*t),.13+.58*push+.19*t)
        var last=volumes[-1]
        var lamp=last[0].position+Vector3(0,.05,.85)-fx.position-cloud.position
        var illumination=0. if last[4]==entry[4] else 1.-smoothstep(.04,.26,clock-last[3])
        mat.set_shader_parameter("nearby_flash",Vector4(lamp.x,lamp.y,lamp.z,illumination))
        mat.set_shader_parameter("age",t)
        mat.set_shader_parameter("half_size",scale3)
        mat.set_shader_parameter("cut_y",-(fx.position.y+cloud.position.y)/scale3.y)
        mat.set_shader_parameter("learned",choice==2)
