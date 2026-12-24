extends "res://post/pieces.gd"
# Each order has a continuous oriented envelope, independent of the old marker catalogue.
func vec(a):return Vector3(a[0],a[1],a[2])
func solid(item):
    var kind=item.kind
    var wall=item.face!="地"
    var dims=vec(item.dim)
    var axes=Basis(vec(item.axes[0]),vec(item.axes[1]),vec(item.axes[2]))
    var p=vec(item.pos)
    var part=preload("res://post/pieces.gd").new()
    part.rng.seed=(kind+item.face+str(item.span)).hash()
    part.st.begin(Mesh.PRIMITIVE_TRIANGLES)
    match kind:
        "袋":part.bags(wall)
        "板":part.boards(wall)
        "箱":part.crates()
        "网":part.camo(wall)
    var raw=part.st.commit_to_arrays()
    var points=raw[Mesh.ARRAY_VERTEX]
    var bounds=AABB(points[0],Vector3.ZERO)
    for point in points:bounds=bounds.expand(point)
    var factor=dims/bounds.size
    var center=bounds.get_center()
    for i in points.size():
        var mapped=(points[i]-center)*factor
        assert(mapped.abs().x<=dims.x*.5+.0001 and mapped.abs().y<=dims.y*.5+.0001 and mapped.abs().z<=dims.z*.5+.0001)
        st.set_color(raw[Mesh.ARRAY_COLOR][i])
        st.set_uv2(raw[Mesh.ARRAY_TEX_UV2][i])
        vertex(p+axes*mapped,raw[Mesh.ARRAY_TEX_UV][i],(axes*(raw[Mesh.ARRAY_NORMAL][i]/factor)).normalized())
    # Mounting feet bridge the relief of the window trim. Ground shims fill kerb drops.
    origin=p
    turn=axes
    if wall:
        for signum in [-1,1]:
            box(Vector3(signum*dims.x*.32,0,-dims.z*.5-.073),Vector3(.115,dims.y*.76,.217),"493928")
    elif item.how!="叠":
        var bed=p.y-dims.y*.5
        if bed>-.069:
            box(Vector3(0,-dims.y*.5-(bed+.07)*.5,0),Vector3(dims.x*.97,bed+.081,dims.z*.95),"524438")
    origin=Vector3.ZERO
    turn=Basis.IDENTITY
func bake(actions):
    if actions.is_empty():return null
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for item in actions:solid(item)
    return st.commit()
