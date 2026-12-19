extends SceneTree

func _initialize():
    var folder=ProjectSettings.globalize_path("res://../views/")
    var klein="--4b" in OS.get_cmdline_user_args()
    var grid=Image.create(1920,820,false,Image.FORMAT_RGB8)
    grid.fill(Color("16212b"))
    for col in 3:
        for row in 2:
            var scene=["rifle","tank","bomb"][col]
            var name=scene+"_"+str(row*3)
            if klein:
                name=scene+"_3" if row==0 else "klein/"+["rifle","warm1","bomb"][col]
            var image=Image.load_from_file(folder+name+".jpg")
            image.convert(Image.FORMAT_RGB8)
            image.resize(632,404,Image.INTERPOLATE_LANCZOS)
            grid.blit_rect(image,Rect2i(0,0,632,404),Vector2i(4+640*col,3+410*row))
    var err=grid.save_jpg(folder+("klein/overview.jpg" if klein else "daylight.jpg"),.96)
    quit(0 if err==OK else 1)
