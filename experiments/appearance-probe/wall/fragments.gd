extends RefCounted
# Cosmetic scatter. The original clay wall and its rubble stay available verbatim.
var rng := RandomNumberGenerator.new()
var st := SurfaceTool.new()
var contact := Image.create(1024,1024,false,Image.FORMAT_L8)
var bed := Image.create(512,512,false,Image.FORMAT_RF)

func scatter(state:int,center:=.42,variant:=0,pieces:=0):
    if state==0: return null
    rng.seed=1961+state+variant
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    st.set_smooth_group(-1)
    for i in (pieces if pieces>0 else [0,410,1570,4300][state]):
        var span:float=[0.,1.06,.66,1.47][state]
        var size:float=(.006+pow(rng.randf(),3.)*.122)*[0.,.21,.91,1.24][state]
        var x:=clampf(rng.randfn(center,span*(.66 if pieces else 1.)),-3.7,3.7)
        var z:=.19+size*.7+absf(rng.randfn(0.,.83 if state==3 else .57))
        if rng.randf()<.34: z=-z
        var cell:=Vector2i(roundi(x*50)+256,roundi(z*50)+256)
        var h:=bed.get_pixelv(cell).r
        var height:=size*rng.randf_range(.41,.95)
        var origin:=Vector3(x,h-.014,z)
        shard(origin, size, height)
        var rad:=maxi(1,roundi(size*50.))
        for dy in range(-rad,rad+1):
            for dx in range(-rad,rad+1):
                var w=1.-float(dx*dx+dy*dy)/(rad*rad)
                if w<=0.:continue
                var k:=cell+Vector2i(dx,dy)
                var level:float=(h+height*.72)*minf(1.,w*1.66)
                if level>bed.get_pixelv(k).r:bed.set_pixelv(k,Color(level,0,0))
        var radius:=maxi(1,roundi(size*83.))
        var mid:=Vector2i(roundi(x*64)+512,roundi(z*64)+512)
        for dy in range(-radius,radius+1):
            for dx in range(-radius,radius+1):
                var k:=mid+Vector2i(dx,dy)
                var v:=1.-float(dx*dx+dy*dy)/(radius*radius)
                if contact.get_pixelv(k).r<v:contact.set_pixelv(k,Color(v,v,v))
    st.generate_normals()
    return st.commit()

func shard(at:Vector3,r:float,h:float):
    var tint:=Color(.29,.144,.079).lerp(Color(.138,.058,.033),rng.randf())
    if rng.randf()<.49:tint=Color(.34,.29,.225).lerp(Color(.075,.062,.053),rng.randf())
    st.set_color(tint)
    var points:=PackedVector3Array()
    var turns:=rng.randi_range(5,8)
    var axis:=Basis(Vector3.UP,rng.randf()*TAU)
    var narrow:=rng.randf_range(.39,.85)
    var slope:=rng.randf_range(-.63,.63)
    for i in turns:
        var a:float=TAU*(i+rng.randf_range(-.23,.23))/turns
        var delta:=axis*Vector3(cos(a),0.,narrow*sin(a))*r*rng.randf_range(.68,1.17)
        points.append(at+delta*.79)
        points.append(at+delta+Vector3.UP*h*rng.randf_range(.13,.60))
        points.append(at+delta*rng.randf_range(.47,.96)+Vector3.UP*h*(.83+.32*rng.randf()+cos(a)*slope))
    var cap:=at+Vector3.UP*h
    for i in turns:
        var j:=i*3
        var k:=(i+1)%turns*3
        for ring in 2:
            var a:=j+ring
            var b:=k+ring
            for v in [a,b,a+1,b,b+1,a+1]:st.add_vertex(points[v])
        st.add_vertex(points[j+2])
        st.add_vertex(points[k+2])
        st.add_vertex(cap)
