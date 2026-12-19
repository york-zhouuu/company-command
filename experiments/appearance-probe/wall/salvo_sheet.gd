extends SceneTree

func _initialize():
    var folder=ProjectSettings.globalize_path("res://../views/salvo/")
    # Give the offline viewer the very same RGBA bytes that accept_patch received.
    for shot in range(1,5):
        var path=folder+"gallery/%d_patch"%shot
        var buf=FileAccess.get_file_as_bytes(path+".rgba")
        if buf.size()!=384*384*4:
            push_error("缺少完整的局部贴图 "+path)
            quit(1)
            return
        var patch=Image.create_from_data(384,384,false,Image.FORMAT_RGBA8,buf)
        if patch.save_png(path+".png")!=OK:
            push_error("无法导出局部贴图 "+path)
            quit(1)
            return
    var grid=Image.create(1920,1640,false,Image.FORMAT_RGB8)
    grid.fill(Color("14212a"))
    for col in 3:
        for row in 4:
            var im=Image.load_from_file(folder+"step%d_%d.jpg"%[row+1,col])
            im.convert(Image.FORMAT_RGB8)
            im.resize(632,404,Image.INTERPOLATE_LANCZOS)
            grid.blit_rect(im,Rect2i(0,0,632,404),Vector2i(4+640*col,3+410*row))
    var err=grid.save_jpg(folder+"all.jpg",.96)
    assert(err==OK)
    var short=grid.get_region(Rect2i(0,410*3,1920,410))
    quit(short.save_jpg(folder+"overview.jpg",.96))
