extends "res://post/post.gd"
const Geo=preload("res://free/geometry.gd")
const STORE="res://../views/free/"
const MODES_FREE=["white","rule","free","old","first","plain","second","third","fourth","fifth"]
const NAMES_FREE=["白模 · 自由布置","纯引擎","自由布置 · 50 分钟","原 21 点","自由停工 · 首轮","未施工","逐步看图","逐步口令","自定总量","允许无效接头"]
const IDX=[2,0,2,1,3,-1,4,5,6,7]
var white_override=false
var original_street
var rear_street
func read_doc(path):return JSON.parse_string(FileAccess.get_file_as_string(path))
func _ready():
    automated="--photos" in args or "--timing" in args
    get_window().title="临街民房   ·   自由布置"
    world()
    original_street=street.mesh
    switch_to(2)
    hud.add_child(panel)
    panel.setup(self)
    hud.add_child(status)
    status.add_theme_stylebox_override("normal",top.get_theme_stylebox("normal"))
    status.add_theme_font_override("font",exercise.font)
    status.add_theme_font_size_override("font_size",16)
    status.position=Vector2(20,692)
    top.mouse_filter=Control.MOUSE_FILTER_IGNORE
    help.mouse_filter=Control.MOUSE_FILTER_IGNORE
    status.mouse_filter=Control.MOUSE_FILTER_IGNORE
    add_child(fixtures)
    decor.shader=preload("res://post/pieces.gdshader")
    fixtures.material_override=decor
    var recorded=read_doc(SAVE+"run.json")
    var sources=[]
    for version in ["","first/","second/","third/","fourth/","fifth/"]:
        var src=read_doc(STORE+version+"plans.json")
        assert(src.site==FileAccess.get_sha256("res://free/site.json"))
        sources.append(src)
    source=sources[0]
    for i in 3:
        var items=recorded.sets[i]
        var row=[]
        for src in sources:items.append(src.profiles[i].state)
        for item in items:
            var begin=Time.get_ticks_usec()
            mesh_for(item)
            row.append(Time.get_ticks_usec()-begin)
        prep.append(row)
        sets.append(items)
    choose(0,2)
    set_view(0)
    if "--photos" in args:photos()
    if "--timing" in args:
        bench_runner=load("res://free/bench.gd").new()
        bench_runner.run(self)

func mesh_for(state):
    if state.actions.is_empty():return null
    if state.actions[0] is String:return super.mesh_for(state)
    var id=JSON.stringify(state.actions)
    if not cache.has(id):cache[id]=Geo.new().bake(state.actions)
    return cache[id]
func layout():
    var group=IDX[variant]
    if group<0:return builder.apply([])
    var state=sets[leader][group]
    if completed>=state.actions.size():return state
    var parts=state.actions.slice(0,completed)
    if group<2:return builder.apply(parts)
    var subset=builder.apply([])
    for piece in parts:
        subset.actions.append(piece)
        subset.left[piece.kind]-=1
        subset.minutes+=builder.site.cost
        for j in 2:subset.zones[piece.zone][j]+=builder.site.parts[piece.kind][j+1]
    return subset
func choose(i,v):
    if request!=null and (leader!=i or panel.visible):request.obsolete=true
    if request==null:notice=""
    leader=i
    variant=v
    var white=v==0 or white_override
    var state=layout()
    fixtures.mesh=mesh_for(state)
    decor.set_shader_parameter("white",white)
    switch_to(0 if white else 2)
    if panel.visible:panel.reset()
    refresh()
func refresh():
    var state=layout()
    top.text="  %s     /     %s%s      ·      %d 米视宽      ·      施工 %d / %d 分钟  "%[builder.site.profiles[leader][0],NAMES_FREE[variant]," · 白模" if white_override and variant!=0 else "",roundi(span),state.minutes,builder.site.minutes]
    status.visible=not panel.visible
    var codes=[]
    for item in state.actions:
        if item is String:codes.append(item)
        else:codes.append(item.kind+(item.face if item.how=="新" else item.how+str(int(item.parent))))
    status.text="顺序    "+("   ".join(codes) if codes.size() else "未施工")+"       ·       剩余   袋 %d    板 %d    网 %d    箱 %d"%[state.left["袋"],state.left["板"],state.left["网"],state.left["箱"]]
    if notice!="":status.text=notice
    help.text="← → 班长   1 白模   2 引擎   3 自由   4 原 21 点   5 首轮   6 空楼   7–0 试验   W 切白模   空格 回放   ↑ ↓ 步进   V 镜头   R 重算   B 交火   Esc 退出"
    if panel.visible:help.text="选择援左、援中或援右开战    ·    切换班长或方案将重新部署    ·    B 返回布置视图    Esc 退出"
func set_view(i):
    cam.near=57.7 if i==4 else .05
    if i<4:
        street.mesh=original_street
        super.set_view(i)
        return
    viewpoint=i
    if rear_street==null:rear_street=preload("res://free/rear.gd").new().street()
    street.mesh=rear_street
    span=20.
    orbit=PI-.16
    angle=.405
    aim()
func aim():
    if viewpoint!=4 or panel.visible:
        super.aim()
        return
    var center=Vector3(2.2,3.31,-5.88)
    cam.size=span
    cam.position=center+Vector3(sin(orbit)*cos(angle),sin(angle),cos(orbit)*cos(angle))*65.
    cam.look_at(center)
    refresh()
    top.text+="   ·   屋后检查，隐藏树和前景屋顶"
func _unhandled_input(e):
    if automated:return
    if e is InputEventKey and e.pressed and not e.echo:
        var k=e.keycode
        if k>=KEY_0 and k<=KEY_9:
            white_override=false
            choose(leader,9 if k==KEY_0 else k-KEY_1)
        match k:
            KEY_W:
                if variant!=0:
                    white_override=not white_override
                    choose(leader,variant)
            KEY_LEFT:choose((leader+2)%3,variant)
            KEY_RIGHT:choose((leader+1)%3,variant)
            KEY_ESCAPE:get_tree().quit()
            KEY_V:
                if not panel.visible:set_view((viewpoint+1)%5)
            KEY_B:toggle_fight()
            KEY_R:
                if not panel.visible and request==null:
                    playing=false
                    request=preload("res://free/worker.gd").new()
                    request.start(self,leader)
                    notice="本机 Qwen3.5 2B 正在重算 %s 的布置，原画面保留。换人或开战后不会覆盖当前方案。"%builder.site.profiles[leader][0]
                    refresh()
            KEY_G:street.visible=not street.visible
            KEY_SPACE:
                if not panel.visible:
                    if variant==5:variant=2
                    if completed>=int(builder.site.minutes/builder.site.cost):completed=0
                    playing=not playing
                    watch=0.
                    choose(leader,variant)
            KEY_DOWN,KEY_UP:
                if not panel.visible:
                    playing=false
                    completed=clampi(completed+(1 if k==KEY_UP else -1),0,int(builder.site.minutes/builder.site.cost))
                    choose(leader,variant)
    elif e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT):
        orbit-=e.relative.x*.007
        angle=clampf(angle+e.relative.y*.005,.19,1.23)
        aim()
    elif e is InputEventMouseButton and e.pressed:
        if e.button_index==MOUSE_BUTTON_WHEEL_UP:span=maxf(14.,span/1.09)
        if e.button_index==MOUSE_BUTTON_WHEEL_DOWN:span=minf(75.,span*1.09)
        aim()
func _process(dt):
    if request!=null:
        request.pump()
        if request.has("plans"):
            if not request.prepared(request.index):return
            var i=request.index
            var proposal=request.result(i)
            var data=request.read("plans")
            var built=proposal.state
            if i!=leader or panel.visible or request.obsolete:
                notice="已丢弃过期方案，当前布置不变。"
            elif data.site!=source.site or data.weights!=source.weights or not built.refused.is_empty():
                notice="未通过版本或资源核对，保留原布置。"
            else:
                var same=sets[i][2].actions==built.actions
                cache[JSON.stringify(built.actions)]=request.final_mesh
                sets[i][2]=built
                completed=int(builder.site.minutes/builder.site.cost)
                white_override=false
                playing=false
                choose(i,2)
                notice="本机重新规划用时 %.2f 秒   ·   %s   ·   %d 件已建成"%[proposal.ms*.001,"与前次相同" if same else "本次新布置",built.actions.size()]
            request.dispose()
            request=null
            refresh()
        elif request.failed():
            notice="模型未返回，保留原布置。"
            request.dispose()
            request=null
            refresh()
    if playing:
        watch+=dt
        if watch>.77:
            watch=0.
            completed+=1
            choose(leader,variant)
            if completed>=int(builder.site.minutes/builder.site.cost):playing=false

func capture(tag):
    for i in 4:await get_tree().sampled
    var im=get_viewport().get_texture().get_image()
    var err
    if tag.ends_with("_clay"):
        err=im.save_webp(STORE+"shots/"+tag+".webp",true,.93)
    else:err=im.save_png(STORE+"shots/"+tag+".png")
    assert(err==OK and im.get_size()==Vector2i(1280,820))

func photos():
    hud.hide()
    var cameras=CAMERAS+["back"]
    for v in cameras.size():
        if "--rear-only" in args and v!=4:continue
        set_view(v)
        for i in 3:
            for j in [0,2,4,6,7,8,9,1,3]:
                if v!=4 and j in [1,3]:continue
                choose(i,j)
                var label="%s_%d_%s"%[cameras[v],i,MODES_FREE[j]]
                if v==4 or not "--extras" in args:await capture(label)
                if j in [4,6,7,8,9]:
                    white_override=true
                    choose(i,j)
                    await capture(label+"_clay")
                    white_override=false
        if v==4:
            choose(0,5)
            await capture("back_plain")
        print("Captured ",cameras[v])
    if "--extras" in args:
        get_tree().quit()
        return
    hud.show()
    set_view(0)
    choose(0,2)
    await capture("controls")
    toggle_fight()
    var battles=[]
    for i in 3:
        var pairs=[]
        for v in [1,3,2,4,6,7,8,9]:
            choose(i,v)
            var group=[]
            for z in 3:
                panel.buttons[4].pressed.emit()
                panel.buttons[z].pressed.emit()
                while panel.running:
                    panel.advance()
                    if i==0 and v==2 and z==0 and panel.game.tick==36:
                        panel.running=false
                        await capture("fight")
                        panel.running=true
                group.append(panel.game.proof())
            pairs.append(group)
        battles.append(pairs)
    var data={"sets":sets,"prep":prep,"battles":battles}
    FileAccess.open(STORE+"run.json",FileAccess.WRITE).store_string(JSON.stringify(data,"  ")+"\n")
    get_tree().quit()
