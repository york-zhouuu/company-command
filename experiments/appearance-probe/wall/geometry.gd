extends RefCounted

# The same mesh is used in all viewing modes.
const NX = 384
const NY = 192
const PITCH = 3.2 / NY
const STRIDE = NX + 1
const SIDE = STRIDE * (NY + 1)
var p := PackedVector3Array()
var uv := PackedVector2Array()
var n := PackedVector3Array()
var idx := PackedInt32Array()
var solid := PackedByteArray()
var contacts := Image.create(1024,1024,false,Image.FORMAT_L8)
var rim := SurfaceTool.new()
var rng := RandomNumberGenerator.new()

func inside(i:int, j:int) -> bool:
    return i>=0 and i<NX and j>=0 and j<NY and solid[j*NX+i]!=0

func side(a:int, b:int, fractured:bool) -> void:
    var u := p[a]
    var v := p[b]
    var w := p[b+SIDE]
    var q := p[a+SIDE]
    var center := (u+v+w+q)*0.25
    var tone := Color("a17559")
    if fractured:
        center += Vector3(rng.randf_range(-.019,.019),rng.randf_range(-.018,.018),rng.randf_range(-.035,.035))
        tone = Color("91664e").lerp(Color("c59775"),rng.randf())
    else:
        tone = Color("b59378") if int(u.y*19/3.2*10)%10<2 else Color("994f35")
    rim.set_color(tone)
    for vv in [u,q,center, q,w,center, w,v,center, v,u,center]:
        rim.add_vertex(vv)

func build(key:String) -> ArrayMesh:
    rng.seed = 42
    var shape = Image.load_from_file("res://data/"+key+"_shape.png")
    assert(shape.get_width()==STRIDE and shape.get_height()==NY+1)
    var mesh := ArrayMesh.new()
    rim.begin(Mesh.PRIMITIVE_TRIANGLES)
    rim.set_smooth_group(-1)
    p.resize(2*SIDE)
    uv.resize(2*SIDE)
    n.resize(2*SIDE)
    solid.resize(NX*NY)
    for j in NY+1:
        for i in NX+1:
            var k=j*STRIDE+i
            var c=shape.get_pixel(i,j)
            var xy=Vector2(float(i)/NX,float(j)/NY)
            uv[k]=xy
            uv[k+SIDE]=xy
            var pos=Vector3(xy.x*6.4-3.2,3.2-xy.y*3.2,.18)
            if c.b>0 and i>0 and j>0 and i<NX and j<NY:
                pos.x+=rng.randf_range(-.006,.006)*c.b
                pos.y+=rng.randf_range(-.006,.006)*c.b
            var depth = c.g * (.087 if key=="rifle" else .24)
            p[k]=pos-Vector3(0,0,depth)
            p[k+SIDE]=pos-Vector3(0,0,.36-depth*.68)
            if i<NX and j<NY: solid[j*NX+i]=1 if c.r<.5 else 0
    # Discard unsupported islands detached by the fracture contour.
    var keep := PackedByteArray()
    keep.resize(NX*NY)
    var todo := PackedInt32Array()
    for i in NX:
        if inside(i,NY-1): todo.append((NY-1)*NX+i)
    var current := 0
    while current<todo.size():
        var cell := todo[current]
        current+=1
        if keep[cell]: continue
        keep[cell]=1
        for next in [cell-NX,cell+NX,cell-1,cell+1]:
            if next<0 or next>=NX*NY or abs(next%NX-cell%NX)>1: continue
            if solid[next] and not keep[next]: todo.append(next)
    solid=keep
    for j in NY+1:
        for i in NX+1:
            var k=j*STRIDE+i
            var k0=k-maxi(0,mini(i,1))
            var k1=k+mini(1,NX-i)
            var up=k-mini(j,1)*STRIDE
            var down=k+mini(NY-j,1)*STRIDE
            var dir=(p[down]-p[up]).cross(p[k1]-p[k0]).normalized()
            n[k]=dir
            n[k+SIDE]=-dir
            if not inside(i,j): continue
            var pt=p[k]
            var floor_x=512+roundi(64*(pt.x+.72*pt.y))
            var floor_y=512-roundi(64*.58*pt.y)
            contacts.fill_rect(Rect2i(floor_x-2,floor_y-2,5,5),Color(.72,.72,.72))
            var a=k
            var b=k+1
            var d=k+STRIDE
            var c=d+1
            idx.append_array(PackedInt32Array([a,b,d,b,c,d, a+SIDE,d+SIDE,b+SIDE,b+SIDE,d+SIDE,c+SIDE]))
            if not inside(i,j-1): side(a,b,j!=0)
            if not inside(i+1,j): side(b,c,i!=NX-1)
            if not inside(i,j+1): side(c,d,j!=NY-1)
            if not inside(i-1,j): side(d,a,i!=0)
    var arrays=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=p
    arrays[Mesh.ARRAY_NORMAL]=n
    arrays[Mesh.ARRAY_TEX_UV]=uv
    arrays[Mesh.ARRAY_INDEX]=idx
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    rim.generate_normals()
    rim.commit(mesh)
    return mesh

func gravel(key:String) -> ArrayMesh:
    var builder=SurfaceTool.new()
    builder.begin(Mesh.PRIMITIVE_TRIANGLES)
    builder.set_smooth_group(-1)
    rng.seed=226
    var count={"rifle":145,"tank":540,"bomb":1480}[key]
    for i in count:
        var r=rng.randf()
        var s=(.009+.115*r*r)
        if key=="rifle":s*=.25
        elif key=="bomb":s*=1.74
        var center_x=0.42
        var width=1.32 if key=="bomb" else (1.17 if key=="rifle" else .55)
        var px=clampf(center_x+rng.randfn(0,width),-3.6,3.6)
        var pz=absf(rng.randfn(0,.86 if key=="bomb" else .53))+.26
        if rng.randf()<.25:pz=-pz
        var bump=exp(-pow(abs(px-center_x)/width,2.0)-abs(pz)*1.5)
        var pos=Vector3(px,s*.34+max(0.0,bump-.09)*rng.randf()*({"rifle":0.0,"tank":.28,"bomb":.64}[key]),pz)
        var rad=clampi(roundi(s*64),1,20)
        for oy in range(-rad,rad+1):
            for ox in range(-rad,rad+1):
                var fx=roundi(512+64*(px+.18*s))+ox
                var fz=roundi(512+64*(pz-.12*s))+oy
                var v=clampf(1.4-(ox*ox+oy*oy)/float(rad*rad),.0,1.)
                if fx>=0 and fx<1024 and fz>=0 and fz<1024 and contacts.get_pixel(fx,fz).r<v:
                    contacts.set_pixel(fx,fz,Color(v,v,v))
        var basis=Basis.from_euler(Vector3(rng.randf_range(-.48,.48),rng.randf_range(0,6.28),rng.randf_range(-.4,.4)))
        var v=[]
        for point in [Vector3(-1,-.5,-.55),Vector3(1,-.5,-.55),Vector3(1,-.5,.55),Vector3(-1,-.5,.55),Vector3(-1,.5,-.55),Vector3(1,.5,-.55),Vector3(1,.5,.55),Vector3(-1,.5,.55)]:
            point += Vector3(rng.randf(),rng.randf(),rng.randf())*.4-Vector3.ONE*.20
            v.append(pos+basis*(point*s))
        var ink=Color("783c2c").lerp(Color("af9279") if rng.randf()<.53 else Color("514037"),rng.randf())
        builder.set_color(ink)
        for q in [0,3,2,0,2,1, 4,5,6,4,6,7, 3,7,6,3,6,2, 1,5,4,1,4,0, 0,4,7,0,7,3, 2,6,5,2,5,1]:
            builder.add_vertex(v[q])
    builder.generate_normals()
    return builder.commit()

func contact_texture():
    contacts.generate_mipmaps()
    return ImageTexture.create_from_image(contacts)
