extends RefCounted
# One mesh batch per finished order. Variations depend on the anchor and material only.
var st=SurfaceTool.new()
var rng=RandomNumberGenerator.new()
var origin=Vector3.ZERO
var turn=Basis.IDENTITY
var timber=["834f35","70452e","995f3a","73432c","926742","825736"]
var burlap=["948868","8d805d","7d7853","a69571","9c9164"]
var iron="383936"
var leaf=["535934","6a764b","3a4d35","51472b","8a8655"]
func pick(colors):
    return colors[rng.randi_range(0,colors.size()-1)]
func rangef(v):
    return rng.randf_range(-v,v)
func tint(color,k):
    st.set_color(Color(color))
    st.set_uv2(Vector2(k,0))
func vertex(pos,uv,n):
    st.set_normal(turn*n)
    st.set_uv(uv)
    st.add_vertex(origin+turn*pos)
func quad(a,b,c,d,uv=Vector2.ZERO,size=Vector2.ONE):
    var n=(c-a).cross(b-a).normalized()
    vertex(a,uv,n)
    vertex(b,uv+Vector2(0,size.y),n)
    vertex(c,uv+size,n)
    vertex(a,uv,n)
    vertex(c,uv+size,n)
    vertex(d,uv+Vector2(size.x,0),n)
func panel(p,x,y):
    quad(p-x-y,p-x+y,p+x+y,p+x-y)
func box(p,s,code,k=1,rot=Vector3.ZERO):
    tint(code,k)
    var axes=Basis.from_euler(rot)
    var x=axes.x*s.x*.5
    var y=axes.y*s.y*.5
    var z=axes.z*s.z*.5
    panel(p+x,y,z)
    panel(p-x,z,y)
    panel(p+y,z,x)
    panel(p-y,x,z)
    panel(p+z,x,y)
    panel(p-z,y,x)
func plank(p,length,height,angle,code):
    var rot=Vector3(0,0,angle)
    box(p,Vector3(length,height,.077),code,1,rot)
    for signum in [-1,1]:
        var q=p+Basis.from_euler(rot)*Vector3(signum*(length*.5-.155),0,.047)
        box(q,Vector3(.037,.037,.025),iron,0,rot)

func boards(window):
    if window:
        for i in 6:
            plank(Vector3(rangef(.055),-.72+i*.286,.218+i*.009),1.91+rangef(.11),.245,rangef(.038),pick(timber))
        for signum in [-1,1]:
            plank(Vector3(0.,0.,.415+.045*signum),2.48,.151,signum*.72,"9f784c")
    else:
        for x in [-.88,.88]:
            for signum in [-1,1]:
                box(Vector3(x,.648,0),Vector3(.145,1.56,.133),"68482f",1,Vector3(signum*.567,0,0))
            box(Vector3(x,.745,0),Vector3(.17,.187,.181),iron,0)
        for i in 3:
            plank(Vector3(0,.42+.35*i,.206+i*.105),2.28,.275,rangef(.024),pick(timber))
        for j in [-1,1]:
            box(Vector3(.73*j,.765,.505),Vector3(.132,1.21,.06),"463327",1,Vector3(-.29,0,-j*.52))

func signed_pow(t):
    return signf(t)*pow(absf(t),.58)
func bag(p,s):
    var rot=Basis.from_euler(Vector3(rangef(.046),rangef(.13),rangef(.067)))
    var rings=[]
    for j in 7:
        var a=(j/6.-.5)*PI
        var ring=[]
        for i in 12:
            var b=TAU*i/12.
            var r=signed_pow(cos(a))
            var v=Vector3(signed_pow(cos(b))*r,signed_pow(sin(a)),signed_pow(sin(b))*r)
            ring.append(p+rot*(v*s*.5))
        rings.append(ring)
    tint(pick(burlap),2)
    for j in 6:
        for i in 12:
            var h=(i+1)%12
            quad(rings[j][i],rings[j][h],rings[j+1][h],rings[j+1][i])
    box(p+Vector3(0,.011,s.z*.481),Vector3(s.x*.73,.012,.019),"72634d",2)
func bags(window):
    var w=1.88 if window else 2.29
    var p=Vector3(0,-.835,.34) if window else Vector3.ZERO
    var rows=4 if window else 5
    if window:
        box(p+Vector3(0,-.09,0),Vector3(2.,.13,.78),"65543f")
        for x in [-.63,.63]:
            box(p+Vector3(x,-.267,-.015),Vector3(.13,.15,.57),"4c463b",1,Vector3(-.75,0,0))
    for r in rows:
        var n=3+r%2
        for i in n:
            if window and r==rows-1 and i in [1,2]:continue
            var z=.058*absf(i-(n-1)*.5)+rangef(.03)
            bag(p+Vector3((i+.5)*w/n-w*.5,.145+r*.246,z),Vector3(w/n*1.027,.286,.541))
    if not window:
        for side in [-1,1]:
            for i in 3:bag(p+Vector3(.91*side,.137+i*.246,-.451),Vector3(.472,.279,.696))

func crate(p,w,h,d,code):
    box(p,Vector3(w,h,d),code)
    for signum in [-1,1]:
        box(p+Vector3(0,signum*(h/2.-.063),0),Vector3(w+.045,.107,d+.06),"796344")
        for end in [-1,1]:
            box(p+Vector3(signum*(w/2.-.08),0,end*d/2.),Vector3(.093,h,.078),"96805b")
        box(p+Vector3(w*signum*.283,0,0),Vector3(.044,h+.03,d+.08),iron,0)
    for j in [-1,1]:
        box(p+Vector3(0,h*j*.17,d*.5),Vector3(w-.14,.013,.014),"352818")
    box(p+Vector3(0,.02,d*.5+.014),Vector3(.241,.096,.011),"d1c4a1")
func crates():
    crate(Vector3(-.56,.418,0),1.,.836,.977,"635334")
    crate(Vector3(.565,.33,.027),1.08,.66,1.02,"615137")
    crate(Vector3(-.481,1.168,.01),.894,.646,.88,"49503b")
    crate(Vector3(.635,.898,.08),.742,.476,.691,"77734c")
    crate(Vector3(.097,.167,.748),.94,.326,.423,"484632")

func camo(window):
    var w=2.25
    var h=1.26 if window else 1.94
    var z=.157 if window else -.55
    for signum in [-1,1]:
        box(Vector3(signum*1.037,h-.979,z+.085),Vector3(.079,2.,.075),"53452e")
    box(Vector3(0,h,z),Vector3(2.38,.067,.083),"5c5042")
    var points=[]
    var nx=23
    var ny=20
    for y in ny+1:
        var row=[]
        var v=y/float(ny)
        for x in nx+1:
            var u=x/float(nx)
            var edge=sin(PI*u)
            var height=h-(1.88 if window else 1.49)*v-.28*edge+.048*sin(u*23.+v*4.)
            var depth=z+v*(.73 if window else 1.18)+.065*cos(u*29.+v*2.)
            row.append(Vector3((u-.5)*w+rangef(.018),height+rangef(.066),depth))
        points.append(row)
    for y in ny:
        for x in nx:
            var p=points[y][x]
            tint("697045",3)
            quad(p,points[y+1][x],points[y+1][x+1],points[y][x+1],Vector2(x,y)/Vector2(nx,ny),Vector2.ONE/Vector2(nx,ny))
            if rng.randf()<.53:
                tint(pick(leaf),2)
                panel(p+Vector3(0,0,.075),Vector3(.073,rangef(.065),.017),Vector3(.029,.098,-.049))
func build(site,items):
    if items.is_empty():return null
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for code in items:
        var d=site.slots[code[0]]
        rng.seed=code.hash()
        var window=d[3]<2
        origin=Vector3(d[0],d[1],d[2])
        turn=Basis(Vector3.UP,(PI/2 if int(d[3])%2 else 0.)+(0. if window else rangef(.075)))
        match code[1]:
            "板":boards(window)
            "袋":bags(window)
            "箱":crates()
            "网":camo(window)
    return st.commit()
