extends RefCounted
# Plain volumes in metres. No surface library, siding, painted details or high-poly trim.
const CENTER=Vector3(2.2,3.64,-3.5)
const SPAN=15.8
const YAW=.55
const TILT=.385
const FACE=.18
const OFFSETS=[-4.04,-1.35,1.35,4.04]
const PLASTER=0
const ROOF=1
const GLASS=2
const FRAME=3
const DOOR=4
const CHIMNEY=5
const PLINTH=6
const PAINT=["d9c6a4","925d45","384650","7e806b","574431","947562","998c7a"]
const CLASSES=["f0bf39","d43841","3376de","29be85","9d43cf","fa8031","48c9d9"]
var st=SurfaceTool.new()
var apertures=[]
var nodes=0

func tint(k,plane_id=0.):
    var c=Color(PAINT[k])
    c.a=float(k)/255.
    st.set_color(c)
    st.set_uv2(Vector2(k,plane_id))
func tri(a,b,c):
    st.set_normal((c-a).cross(b-a).normalized())
    for p in [a,b,c]:
        st.add_vertex(p)
        nodes+=1

func panel(p,u,v):
    tri(p-u-v,p-u+v,p+u+v)
    tri(p-u-v,p+u+v,p+u-v)
func box(p,s,k,rot=0.):
    tint(k,signf(rot))
    var axes=Basis(Vector3.RIGHT,rot)
    var x=axes.x*s.x*.5
    var y=axes.y*s.y*.5
    var z=axes.z*s.z*.5
    panel(p+x,y,z)
    panel(p-x,z,y)
    panel(p+y,z,x)
    panel(p-y,x,z)
    panel(p+z,x,y)
    panel(p-z,y,x)

func hole(p,side,signum,door):
    var away=(Vector3.RIGHT if side else Vector3.BACK)*signum
    var width=1.28 if door else 1.22
    var height=2.43 if door else 1.57
    var size=Vector3(.07,height,width) if side else Vector3(width,height,.07)
    box(p+away*.011,size+Vector3(.098,.16,.098),FRAME)
    box(p+away*.084,size,DOOR if door else GLASS)
    var right=Vector3.FORWARD if side else Vector3.RIGHT
    if not door:
        box(p+away*.134,Vector3(.052,height,.052),FRAME)
        box(p+away*.134+Vector3.UP*.267,Vector3(.06,.055,width) if side else Vector3(width,.055,.06),FRAME)
    var data=[]
    for pair in [[-1,1],[1,1],[1,-1],[-1,-1]]:
        var pt=p+away*.12+right*pair[0]*width*.5+Vector3.UP*pair[1]*height*.5
        data.append([pt.x,pt.y,pt.z])
    apertures.append({"face":("side" if side else "long"),"sign":signum,"door":door,"corners":data})

func build():
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var p=Vector3(2.2,0,-3.5)
    box(p+Vector3.UP*3.2,Vector3(10.8,6.4,7.36),PLASTER)
    box(p+Vector3.UP*.165,Vector3(10.90,.33,7.46),PLINTH)
    for s in [-1,1]:
        var g=p+Vector3(5.4*s,6.4,0)
        tint(PLASTER)
        tri(g-Vector3(0,0,3.68*s),g+Vector3(0,0,3.68*s),g+Vector3(0,2.01,0))
        box(p+Vector3(0,7.35,1.97*s),Vector3(11.28,.195,4.506),ROOF,s*atan(2.01/3.68))
        for floor in 2:
            for i in 4:
                var door=s==1 and floor==0 and i==2
                hole(p+Vector3(OFFSETS[i],1.24 if door else 1.66+3.12*floor,s*3.68),false,s,door)
            for z in [-1.87,1.87]:
                hole(p+Vector3(5.4*s,1.66+3.12*floor,z),true,s,false)
    box(p+Vector3(-3.35,8.44,0.),Vector3(.68,1.77,.76),CHIMNEY)
    return st.commit()

func view_dir(back=false):
    var yaw=YAW+(PI if back else 0.)
    return Vector3(sin(yaw)*cos(TILT),sin(TILT),cos(yaw)*cos(TILT))

func cells():
    # Windows and the closed entry stop the sight ray in this intact-building study.
    var occupancy=PackedByteArray()
    occupancy.resize(384*192)
    occupancy.fill(1)
    return occupancy
