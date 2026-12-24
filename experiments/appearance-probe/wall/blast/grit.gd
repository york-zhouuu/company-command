extends MultiMeshInstance3D
# One draw per impact. Fine streaks decelerate in air and fall under gravity.
var grains=[]
var ground_y
func init_grit(idx,height):
    ground_y=height
    var rng=RandomNumberGenerator.new()
    rng.seed=3216+idx
    var stones=MultiMesh.new()
    stones.transform_format=MultiMesh.TRANSFORM_3D
    stones.use_colors=true
    var streak=BoxMesh.new()
    var mat=StandardMaterial3D.new()
    mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.vertex_color_use_as_albedo=true
    streak.material=mat
    stones.mesh=streak
    stones.instance_count=144
    for j in stones.instance_count:
        var a=rng.randf_range(0.,TAU)
        var spd=rng.randf_range(3.1,13.5)
        var vel=Vector3(cos(a)*spd,sin(a)*spd+.83,rng.randf_range(.8,8.))
        grains.append([vel,rng.randf_range(.24,.77),rng.randf_range(.005,.019),rng.randf_range(3.2,6.2)])
    multimesh=stones
    cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
func sample_grit(t):
    for n in grains.size():
        var g=grains[n]
        var k=exp(-g[3]*t)
        var speed=g[0]*k-Vector3.UP*9.81*t
        var p=g[0]*((1.-k)/g[3])-Vector3.UP*4.905*t*t
        var r=g[2]*(1.-smoothstep(g[1]*.7,g[1],t))
        if r<=0. or p.y+ground_y<=.01:
            multimesh.set_instance_transform(n,Transform3D(Basis().scaled(Vector3.ZERO),Vector3.ZERO))
            continue
        var basis=Basis.looking_at(speed.normalized()).scaled_local(Vector3(r,r,r+speed.length()*.009))
        multimesh.set_instance_transform(n,Transform3D(basis,p))
        var heat=(1.-smoothstep(.03,.22+.07*g[1],t)) if n%3==1 else 0.
        multimesh.set_instance_color(n,Color(.28,.194,.131).lerp(Color(2.7,.94,.25),heat))
