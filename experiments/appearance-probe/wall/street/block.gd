extends RefCounted
# Geometry is batched once on load. The alpha byte is the surface class.
const ROOT="res://../views/street/maps/"
const X0=-3.2
const Y0=6.4
const NX=216
const NY=128
const PLASTER=1
const RIM=2
const TILE=3
const WOOD=4
const PANE=5
const PAPER=6
const ROAD=7
const PAVING=8
const PATCH=9
const LEAF=10
const DIRT=11
const STONE=12
const WATER=13
const BRICK=14
var st:SurfaceTool
var rand:=RandomNumberGenerator.new()
var setup=JSON.parse_string(FileAccess.get_file_as_string(ROOT+"house.json"))
var cells:PackedByteArray
var stage:int
var material_tones={}
func start(seed_value):
    st=SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    rand.seed=seed_value

func basecol(code,kind,strength):
    var col:Color
    if code is Color:col=code
    else:
        if not material_tones.has(code):material_tones[code]=Color(code)
        col=material_tones[code]
    col*=strength
    col.a=kind/255.
    st.set_color(col)

func tri(a,b,c):
    st.set_normal((c-a).cross(b-a).normalized())
    st.add_vertex(a)
    st.add_vertex(b)
    st.add_vertex(c)

func four(a,b,c,d):
    tri(a,b,c)
    tri(a,c,d)

func face(p,u,v):
    four(p-u-v,p-u+v,p+u+v,p+u-v)

func box(p,s,col,kind=STONE,angle=Vector3.ZERO,strength=1.):
    basecol(col,kind,strength)
    var r=Basis.from_euler(angle)
    var x=r.x*s.x*.5
    var y=r.y*s.y*.5
    var z=r.z*s.z*.5
    face(p+x,y,z)
    face(p-x,z,y)
    face(p+y,z,x)
    face(p-y,x,z)
    face(p+z,x,y)
    face(p-z,y,x)

func beam(a,b,rad,col,kind=WOOD):
    var dif=b-a
    var rot=Basis.looking_at(dif.normalized(),Vector3.RIGHT if absf(dif.normalized().y)>.98 else Vector3.UP)
    box((a+b)*.5,Vector3(rad,rad,dif.length()),col,kind,rot.get_euler())

func wall_cell(i,j):
    return i>=0 and j>=0 and i<NX and j<NY and cells[j*NX+i]!=0

func shell():
    cells=FileAccess.get_file_as_bytes(ROOT+"shell%d.bin"%mini(stage,1))
    assert(cells.size()==NX*NY)
    var corners=[]
    for j in NY+1:
        for i in NX+1:
            var p=Vector3(X0+i*.05,Y0-j*.05,.18)
            var dist=Vector2(p.x-.05,(p.y-2.72)*1.025).length()
            if stage>0 and absf(dist-2.32)<.69:
                var k=clampf(1.3-absf(dist-2.32)*1.85,0.,1.)
                p+=Vector3(rand.randf_range(-.016,.016),rand.randf_range(-.016,.016),-rand.randf_range(.025,.098))*k
            corners.append(p)
    for j in NY:
        for i in NX:
            if not wall_cell(i,j):continue
            var idx=j*(NX+1)+i
            var a=corners[idx]
            var b=corners[idx+1]
            var c=corners[idx+NX+2]
            var d=corners[idx+NX+1]
            var rear=Vector3(0,0,-.36)
            basecol("ffffff",PLASTER,1.)
            four(a,b,c,d)
            basecol("afa281",PAPER,1.)
            four(d+rear,c+rear,b+rear,a+rear)
            if not wall_cell(i,j-1):edge(a,b,rear)
            if not wall_cell(i+1,j):edge(b,c,rear)
            if not wall_cell(i,j+1):edge(c,d,rear)
            if not wall_cell(i-1,j):edge(d,a,rear)
    # The rifle exercise consumes exactly the relevant 6.4 x 3.2 m strip, at its native sampling rate.
    var strip=PackedByteArray()
    strip.resize(384*192)
    for j in 192:
        for i in 384:strip[j*384+i]=cells[(64+floori(j/3.))*NX+floori(i/3.)]
    return strip

func edge(a,b,r):
    var rough=stage>0 and a.z<.178
    basecol("b87552" if rough else "c8b18c",RIM,rand.randf_range(.75,1.16) if rough else 1.)
    var mid=(a+b+r)*.5
    if rough:mid+=Vector3(rand.randf_range(-.043,.043),rand.randf_range(-.06,.06),rand.randf_range(-.12,.12))
    for pair in [[b,a],[a,a+r],[a+r,b+r],[b+r,b]]:tri(pair[0],pair[1],mid)

func opening(x,y,z,door=false,side=false,shutters=true):
    var p=Vector3(x,y,z)
    var axis=Vector3.FORWARD if side else Vector3.RIGHT
    var out=Vector3.RIGHT if side else Vector3.BACK
    var top=2.45
    var bottom=.07 if door else .85
    var h=top-bottom
    var center=p+Vector3.UP*((top+bottom)*.5)
    var plane=func(offset,w,height,depth,col,kind):
        var dims=Vector3(depth,height,w) if side else Vector3(w,height,depth)
        box(center+axis*offset.x+Vector3.UP*offset.y+out*offset.z,dims,col,kind)
    plane.call(Vector3(0,0,.024),1.21,h,.062,"394d4a" if door else "293539",WOOD if door else PANE)
    for s in [-1,1]:
        plane.call(Vector3(s*.645,0,.067),.105,h+.15,.17,"e0cfab",STONE)
        plane.call(Vector3(s*.563,0,.069),.069,h,.084,"53382a",WOOD)
        if not door and shutters:
            var dx=s*.957
            plane.call(Vector3(dx,0,.046),.50,h,.09,"38544e",WOOD)
            for k in [1,-1]:
                plane.call(Vector3(dx+k*.20,0,.104),.048,h,.04,"526f61",WOOD)
            for k in 12:
                plane.call(Vector3(dx,(k-5.5)*.123,.096),.36,.082,.035,"496559",WOOD)
            for k in [-1,1]:plane.call(Vector3(dx,k*.59,.119),.40,.042,.025,"202d2c",WOOD)
    plane.call(Vector3(0,h*.5+.075,.053),1.53,.148,.22,"ead9b8",STONE)
    plane.call(Vector3(0,-h*.5-.025,.095),1.58,.12,.34,"ddd0b7",STONE)
    if door:
        for s in [-1,1]:
            for k in [-1,1]:plane.call(Vector3(s*.26,k*.50-.12,.07),.415,.84,.044,"586657",WOOD)
        plane.call(Vector3(0,.95,.066),1.03,.30,.046,"273536",PANE)
        plane.call(Vector3(-.44,-.05,.13),.075,.12,.082,"dcb06a",STONE)
        for i in 2:plane.call(Vector3(0,-h*.5-.12,.37+i*.26),1.83,.2-i*.07,.32,"b8ad9b",STONE)
    else:
        plane.call(Vector3(0,0,.071),.052,h,.063,"b49976",WOOD)
        for k in [-1,1]:plane.call(Vector3(0,k*.294,.073),1.13,.049,.058,"ccb590",WOOD)

func roof(x,z,main,w=11.4,tone="a45335"):
    var angle=.438
    for slope in [-1,1]:
        for j in 14:
            var v=j*.305+.15
            var y=6.39+v*sin(angle)
            var p=Vector3(x,y,z+slope*(3.86-v*cos(angle)))
            var r=Vector3(angle*slope,0,0)
            if not main:
                box(p,Vector3(w,.092,.35),tone,BRICK,r,rand.randf_range(.85,1.04))
                continue
            for i in 57:
                var tile=p+Vector3((i-28)*.2,0,0)
                var burnt=stage>=2 and slope==1 and absf(tile.x-.4+sin(j)*.22)<(1.72-v*.34)+rand.randf_range(-.27,.26)
                if burnt:continue
                box(tile,Vector3(.197,.073,.344),tone,TILE if slope==1 else BRICK,r,rand.randf_range(.83,1.1))
        for i in 15:
            var stick=x+(i-7)*w/15.
            var color="352a20" if main and stage>=2 and absf(stick-.35)<2.3 else "674836"
            beam(Vector3(stick,8.18,z),Vector3(stick,6.21,z+slope*3.99),.125,color)
        for s in [-1,1]:
            beam(Vector3(x+s*w*.5,8.23,z),Vector3(x+s*w*.5,6.33,z+slope*3.96),.17,"584434")
    for i in 32:
        box(Vector3(x-w*.5+w*(i+.5)/32.,8.22,z),Vector3(w/32.-.006,.16,.28),tone,STONE,Vector3.ZERO,rand.randf_range(.86,1.12))
    for pos in [x+3.39,x-3.23]:
        var p=Vector3(pos,8.16,z-.74)
        box(p,Vector3(.61,1.84,.7),"965137",BRICK)
        box(p+Vector3.UP*.87,Vector3(.74,.155,.82),"e4d7be")
        box(p+Vector3.UP*.98,Vector3(.45,.11,.49),"282522")
        for k in [-1,1]:box(p+Vector3(k*.16,1.09,0),Vector3(.2,.33,.25),"a95e3d")

func dwelling(n):
    start(7118)
    stage=n
    var strip=shell()
    for signum in [-1,1]:
        var sx=2.2+5.30*signum
        box(Vector3(sx,3.2,-3.57),Vector3(.2,6.4,7.14),"c2a476",STONE)
        basecol("c2a476",STONE,1.)
        var g=Vector3(sx+.101*signum,6.395,-3.55)
        tri(g+Vector3(0,0,signum*3.66),g-Vector3(0,0,signum*3.66),g+Vector3.UP*1.75)
        box(Vector3(sx,3.245,-3.54),Vector3(.29,.115,7.19),"d7c7a2")
        box(Vector3(sx,.26,-3.54),Vector3(.29,.52,7.19),"867e6b",BRICK)
        for z in [-1.82,-5.4]:
            if signum==1:
                for y in [0.,3.2]:opening(7.606,y,z,false,true)
    box(Vector3(2.2,3.18,-7.1),Vector3(10.65,6.37,.22),"d7c9ab",PAPER)
    box(Vector3(2.2,.047,-3.58),Vector3(10.74,.093,6.9),"73533e",WOOD)
    for y in [1.6,4.8]:
        box(Vector3(2.82,y,-3.66),Vector3(.14,3.16,6.83),"b8ad8c",PAPER)
        box(Vector3(-.16,y,-3.73),Vector3(5.77,3.13,.14),"bbb18d",PAPER)
        box(Vector3(-.16,y-1.27,-3.63),Vector3(5.77,.57,.12),"69472d",WOOD)
        for x in [-1.86,.98]:
            box(Vector3(x,y+.19,-3.61),Vector3(.84,.72,.10),"543a2c",WOOD)
            box(Vector3(x,y+.19,-3.54),Vector3(.71,.59,.041),"b99765")
        for k in [-1,1]:
            box(Vector3(-1.75+k*.56,y-1.10,-2.93),Vector3(.09,.82,.64),"54402f",WOOD)
        box(Vector3(-1.75,y-.68,-2.93),Vector3(1.41,.082,.66),"9b714b",WOOD)
    for i in 54:
        var x=-3.1+i*.2
        var broken=stage>0 and absf(x-.12)<2.2
        var d=rand.randf_range(1.4,2.33) if broken else .12
        box(Vector3(x,3.15,-(d+7.08)*.5),Vector3(.199,.194,7.08-d),"958576",STONE)
        if broken and i%2==0:
            beam(Vector3(x,3.13,-d),Vector3(x+rand.randf_range(-.23,.18),3.09-rand.randf_range(.12,1.),-.47-rand.randf()*.9),.092,"312b28" if stage>=2 else "986849")
    for k in 4:
        var x=float(setup.x[k])
        if k<2 and stage>0:continue
        for y in [0.,3.2]:opening(x,y,.18,k==2 and y==0)
    for pair in [[.23,.46],[3.19,.12],[6.17,.18],[6.35,.16]]:
        var clipped=stage>0 and pair[0]<5.
        var left=2.64 if clipped else -3.2
        box(Vector3((7.6+left)*.5,pair[0],.197),Vector3(7.6-left,pair[1],.103),"8d826e" if pair[0]<1 else "dfcba3")
    for x in [-3.15,7.54]:
        for i in 18:
            box(Vector3(x,i*.35+.18,.14),Vector3(.31 if i%2 else .49,.331,.159),"cebda0" if i>1 else "857563")
        box(Vector3(x+.056,3.13,.293),Vector3(.085,6.22,.085),"514637",WOOD)
        for k in 5:box(Vector3(x+.056,.6+k*1.24,.293),Vector3(.13,.04,.116),"655646")
    box(Vector3(2.2,6.34,.323),Vector3(11.42,.13,.17),"514538",WOOD)
    rand.seed=712
    roof(2.2,-3.55,true)
    if stage:
        rand.seed=71221
        for i in 660:
            var x=rand.randfn(0,1.47)
            var z=.28+absf(rand.randfn(0,1.27))
            if x>3.32 or x< -3.4:continue
            var size=.031+.17*pow(rand.randf(),2.)
            var t=maxf(.0,1.-z/2.87)*maxf(.0,1.-absf(x)/3.8)
            var p=Vector3(x,.069+rand.randf()*.55*t+size*.36,z)
            var rc=["b4774e","9c5836","d9ccab","867764","9a6043"][i%5]
            box(p,Vector3(size*1.35,size*.71,size),rc,RIM,Vector3(rand.randf(),rand.randf()*6,rand.randf()*.42))
        for i in 24:
            var x=rand.randf_range(-2.8,2.5)
            beam(Vector3(x,.16,rand.randf_range(.5,2.7)),Vector3(x+rand.randf_range(-1.,1.),rand.randf_range(.14,.8),.1),.09,"584332",WOOD)
    return [st.commit(),strip]

func tree(p,h):
    var brown="534536"
    beam(p,p+Vector3.UP*h*.74,h*.044,brown)
    for i in 12:
        var q=p+h*Vector3(rand.randf_range(-.278,.278),rand.randf_range(.54,1.),rand.randf_range(-.26,.26))
        beam(p+Vector3.UP*h*.36,q,.079,brown)
        var tone=["54603c","6a7241","404c30","737749"][i%4]
        for k in 184:
            var r=Vector3(rand.randfn(0,.083),rand.randfn(0,.073),rand.randfn(0,.075))
            var a=q+r*h
            var f=h*rand.randf_range(.018,.059)
            basecol(tone,LEAF,rand.randf_range(.74,1.27))
            tri(a+Vector3.UP*f,a+Vector3(f,-f*.53,f*.55),a-Vector3(f,.3*f,.55*f))
            tri(a+Vector3.UP*f,a+Vector3(-f*.5,-f*.4,f),a-Vector3(-f*.5,.3*f,f))

func street():
    start(6876)
    box(Vector3(0,-.21,0),Vector3(180,.28,180),"767058",DIRT)
    box(Vector3(0,-.035,7.8),Vector3(160,.07,9.),"635e55",ROAD)
    for side in [-1,1]:
        var z=7.8+side*4.56
        for i in range(-42,44):
            var x=i*.91
            box(Vector3(x,.014,z),Vector3(.9,.153,.213),"a6a093",PAVING,Vector3.ZERO,rand.randf_range(.82,1.15))
            for k in 4:
                box(Vector3(x+.455*(k%2),.006,z+side*(k*.79+.51)),Vector3(.904,.142,.784),"a79d87",PAVING,Vector3.ZERO,rand.randf_range(.86,1.09))
    for i in range(-18,18):
        box(Vector3(3.3*i,.004,7.8),Vector3(1.53,.005,.082),"d7c59d",ROAD)
    for i in [-15,13,22]:
        box(Vector3(i,.009,3.59),Vector3(1.2,.016,.396),"352e26",WOOD)
        for k in 14:box(Vector3(i+k*.08-.53,.024,3.59),Vector3(.033,.031,.39),"746855")
    for coord in [[-13.,-3.6],[17.,-4.4],[-6.,-22.],[10.,-22.],[29.,-3.9],[-26.,-4.1]]:
        var x=coord[0]
        var z=coord[1]
        box(Vector3(x,3.18,z),Vector3(10.8,6.36,7.21),"aa9371" if x<0 else "b8af95")
        box(Vector3(x,3.19,z),Vector3(11.,.174,7.29),"dfcdb2")
        for i in 4:
            for y in [0.,3.2]:opening(x-3.9+2.6*i,y,z+3.61,y==0 and i==1,false,i%2==0)
        roof(x,z,false,11.4,"804531" if x<0 else "625c56")
    for j in [-1,1]:
        var x=2.2+j*5.35
        box(Vector3(x,.59,-11.),Vector3(.28,1.17,7.78),"91684d",BRICK)
        box(Vector3(x,1.22,-11.),Vector3(.38,.143,7.78),"ad9f86")
        for z in [-8.,-11.,-14.]:box(Vector3(x,.698,z),Vector3(.45,1.42,.44),"ae9272")
    for p in [Vector3(-6,0,-6),Vector3(9.3,0,-9),Vector3(6.7,0,-13.3),Vector3(-11.,0,14.7),Vector3(14.,0,14.),Vector3(-4.,0,-16.),Vector3(-15,0,-12),Vector3(18,0,-14)]:
        tree(p,rand.randf_range(5.6,8.2))
    for i in 3300:
        var x=rand.randf_range(-28,28)
        var z=rand.randf_range(-17.,-.26)
        if z> -7.5 and x> -3.5 and x<7.9:continue
        var a=Vector3(x,-.08,z)
        var h=rand.randf_range(.14,.37)
        basecol("71723f",LEAF,rand.randf_range(.6,1.12))
        for k in 5:
            tri(a+Vector3(rand.randf_range(-.19,.19),h,rand.randf_range(-.12,.12)),a+Vector3(.076,0,0),a-Vector3(.061,0,0))
    for x in [-7.3,10.6]:
        box(Vector3(x,4.28,2.66),Vector3(.159,8.54,.16),"544034",WOOD)
        for y in [8.31,7.73]:
            box(Vector3(x,y,2.66),Vector3(.12,.116,1.78),"403933",WOOD)
            for k in [-1,1]:
                box(Vector3(x,y+.12,2.66+k*.72),Vector3(.118,.205,.125),"b9b398")
                if x>0:continue
                for j in range(-1,2):
                    for i in 15:
                        var line=func(t):return Vector3(x+17.9*(j+t),y+.16-1.22*t*(1.-t),2.66+k*.72)
                        beam(line.call(i/15.),line.call((i+1)/15.),.014,"241e1c",WOOD)
    return st.commit()
