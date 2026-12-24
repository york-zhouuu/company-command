extends "res://house/home.gd"
var works=MeshInstance3D.new()
func _ready():
    world()
    switch_to(2)
    add_child(works)
    var m=ShaderMaterial.new()
    m.shader=preload("res://post/pieces.gdshader")
    works.material_override=m
    hud.hide()
    set_pose(0)
func set_pose(side):
    var focus=Vector3(2.1,2.18,-1.54)
    var pan=[.28,-.52,2.84,.72][side]
    var tilt=[.49,.505,.512,.537][side]
    cam.size=24.85
    cam.position=focus+Vector3(sin(pan)*cos(tilt),sin(tilt),cos(pan)*cos(tilt))*65.
    cam.look_at(focus)
func install(items,mesh):
    works.mesh=mesh
    var side=0
    if items.size():
        side={"后":2,"左":1,"右":3}.get(items[-1].face,0)
        if items[-1].face=="地":
            var p=items[-1].pos
            if p[2]<-6.99:side=2
            elif p[0]<-3.:side=1
            elif p[0]>7.5:side=3
    set_pose(side)
    return side
