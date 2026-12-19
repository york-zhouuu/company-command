extends SceneTree
func _initialize():
    var folder=ProjectSettings.globalize_path("res://../views/")
    var grid=Image.create(1560,670,false,Image.FORMAT_RGB8)
    grid.fill(Color("16212b"))
    for i in 3:
        for j in 2:
            var file=["rifle","tank","bomb"][i]+"_"+str(j*2)+".jpg"
            var a=Image.load_from_file(folder+file)
            a.convert(Image.FORMAT_RGB8)
            a.resize(514,329,Image.INTERPOLATE_LANCZOS)
            grid.blit_rect(a,Rect2i(0,0,514,329),Vector2i(3+i*520,3+j*335))
    var err=grid.save_jpg(folder+"comparison.jpg",.95)
    quit(0 if err==OK else 1)
