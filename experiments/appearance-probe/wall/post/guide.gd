extends "res://house/home.gd"
const CFG="res://post/site.json"
const STORE="res://../views/post/"
func _ready():
    world()
    switch_to(2)
    camera_at(1)
    orbit=.58
    angle=.405
    span=23.2
    var focus=Vector3(2.2,2.6,-1.9)
    cam.size=span
    cam.position=focus+Vector3(sin(orbit)*cos(angle),sin(angle),cos(orbit)*cos(angle))*65.
    cam.look_at(focus)
    top.hide()
    help.hide()
    var content=JSON.parse_string(FileAccess.get_file_as_string(CFG))
    for mark in content.slots:
        var d=content.slots[mark]
        var v=Vector3(d[0],d[1]+(.2 if d[3]>=2 else 0.),d[2])
        var l=Label.new()
        hud.add_child(l)
        var bg=StyleBoxFlat.new()
        bg.set_corner_radius_all(17)
        bg.bg_color=Color(["87432e","164454","314924"][int(d[4])])
        bg.set_border_width_all(2)
        bg.border_color=Color("fef3d8")
        l.add_theme_stylebox_override("normal",bg)
        l.add_theme_font_size_override("font_size",21)
        l.text=mark
        l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        l.size=Vector2(34,34)
        l.position=cam.unproject_position(v)-Vector2(17,17)
    for i in 6:await get_tree().sampled
    var err=get_viewport().get_texture().get_image().save_png(STORE+"site.png")
    get_tree().quit(err)

