extends Node3D
const POWDER=preload("res://powder.gdshader")
const DURATION=1.5
var birth:int
var puffs=[]
var chips=[]
var dust=ShaderMaterial.new()
var chalk=StandardMaterial3D.new()
var flash=OmniLight3D.new()

func spawn(center:Vector3,seed_value:int,now:int):
    position=center
    birth=now
    var rng=RandomNumberGenerator.new()
    rng.seed=seed_value
    dust.shader=POWDER
    var quad=QuadMesh.new()
    quad.material=dust
    for i in 17:
        var cloud=MeshInstance3D.new()
        cloud.mesh=quad
        cloud.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(cloud)
        cloud.set_instance_shader_parameter("phase",float(i)*12.3)
        var dir=Vector3(cos(2.4*i),sin(2.4*i)*.82,rng.randf_range(.28,1.3))
        puffs.append([cloud,dir*rng.randf_range(.11,.80)])
    var pieces=preload("res://fragments.gd").new()
    pieces.rng.seed=seed_value
    chalk.vertex_color_use_as_albedo=true
    chalk.roughness=1.
    chalk.cull_mode=BaseMaterial3D.CULL_DISABLED
    var variants=[]
    for i in 4:
        pieces.st=SurfaceTool.new()
        pieces.st.begin(Mesh.PRIMITIVE_TRIANGLES)
        pieces.st.set_smooth_group(-1)
        pieces.shard(Vector3.ZERO,.046,.037)
        pieces.st.generate_normals()
        variants.append(pieces.st.commit())
    for i in 24:
        var rock=MeshInstance3D.new()
        rock.mesh=variants[i%4]
        rock.material_override=chalk
        add_child(rock)
        var r=rng.randf_range(.38,1.43)
        rock.scale=Vector3(r,r,r)
        var theta=rng.randf_range(0.,TAU)
        var dir=Vector3(cos(theta),sin(theta),0.)
        chips.append([rock,dir*.32,dir*rng.randf_range(.6,2.6)+Vector3(0,1.,rng.randf_range(.58,2.9))])
    add_child(flash)
    flash.position.z=.59
    flash.light_color=Color("ffd497")
    flash.omni_range=2.7
    move(0.)

func move(seconds:float):
    var t=seconds/DURATION
    flash.light_energy=4.*maxf(0.,1.-seconds*10.)
    for puff in puffs:
        puff[0].position=puff[1]*(.18+sqrt(t)*1.57)+Vector3(.38*t,.52*t,.22)
        puff[0].set_instance_shader_parameter("age",t)
    for chip in chips:
        var p=chip[1]+chip[2]*seconds-Vector3(0,4.905*seconds*seconds,0)
        chip[0].position=p
        chip[0].rotation=Vector3(1.,1.9,.63)*seconds*(11.+chip[1].y)
        chip[0].visible=p.y+position.y>0

func _process(_dt):
    var seconds=(Time.get_ticks_usec()-birth)*.000001
    if seconds>=DURATION:
        queue_free()
        return
    move(seconds)
