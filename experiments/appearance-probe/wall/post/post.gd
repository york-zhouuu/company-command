extends "res://house/home.gd"
const BOOK=preload("res://post/orders.gd")
const Rules=preload("res://post/rules.gd")
const Pieces=preload("res://post/pieces.gd")
const UI=preload("res://post/hud.gd")
const SAVE="res://../views/post/"
const NAMES=["white","rule","model","plain","rulewhite","bare"]
const TITLES=["白模 · 模型布置","纯引擎","模型辅助","未施工","白模 · 引擎布置","空楼白模"]
const CAMERAS=["street","near","left","far"]
var builder=BOOK.new()
var fixtures=MeshInstance3D.new()
var decor=ShaderMaterial.new()
var panel=UI.new()
var source
var sets=[]
var cache={}
var leader=0
var variant=2
var completed=10
var playing=false
var watch=0.
var status=Label.new()
var prep=[]
var automated=false
var bench_runner
var request
var notice=""
func _ready():
    automated="--photos" in args or "--timing" in args
    get_window().title="临街民房   ·   三位班长"
    world()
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
    source=JSON.parse_string(FileAccess.get_file_as_string(SAVE+"plans.json"))
    assert(FileAccess.get_sha256(SAVE+"site.png")==source.image)
    assert(FileAccess.get_sha256("res://post/site.json")==source.site)
    for i in 3:
        var begin=Time.get_ticks_usec()
        var rule=builder.apply(Rules.new().plan(builder,i))
        var rule_us=Time.get_ticks_usec()-begin
        begin=Time.get_ticks_usec()
        var learned=builder.apply(source.profiles[i][0].plan)
        var validate_us=Time.get_ticks_usec()-begin
        assert(rule.refused.is_empty() and learned.refused.is_empty())
        sets.append([rule,learned])
        var row={"rule_us":rule_us,"validate_us":validate_us,"bake_us":[]}
        for item in sets[i]:
            begin=Time.get_ticks_usec()
            mesh_for(item)
            row.bake_us.append(Time.get_ticks_usec()-begin)
        prep.append(row)
    choose(0,2)
    set_view(0)
    if "--photos" in args:photos()
    if "--timing" in args:
        bench_runner=load("res://post/bench.gd").new()
        bench_runner.run(self)

func mesh_for(state):
    if state.actions.is_empty():return null
    var id=",".join(state.actions)
    if not cache.has(id):cache[id]=Pieces.new().build(builder.site,state.actions)
    return cache[id]
func layout():
    if variant in [3,5]:return builder.apply([])
    var state=sets[leader][0 if variant in [1,4] else 1]
    if completed>=state.actions.size():return state
    return builder.apply(state.actions.slice(0,completed))
func choose(i,v):
    if request!=null and (leader!=i or panel.visible):request.obsolete=true
    if request==null:notice=""
    leader=i
    variant=v
    var white=v in [0,4,5]
    var state=layout()
    fixtures.mesh=mesh_for(state)
    decor.set_shader_parameter("white",white)
    switch_to(0 if white else 2)
    if panel.visible:panel.reset()
    refresh()
func refresh():
    var state=layout()
    top.text="  %s     /     %s      ·      %d 米视宽      ·      施工 %d / %d 分钟  "%[builder.site.profiles[leader][0],TITLES[variant],roundi(span),state.minutes,builder.site.minutes]
    status.visible=not panel.visible
    status.text="施工顺序     "+("    ".join(state.actions) if state.actions.size() else "尚未开工")+"       ·       剩余   袋 %d    板 %d    网 %d    箱 %d"%[state.left["袋"],state.left["板"],state.left["网"],state.left["箱"]]
    if notice!="":status.text=notice
    help.text="← → 班长   1 模型白模   2 引擎   3 模型   4 空楼   5 引擎白模   6 空楼白模   空格 施工   ↑ ↓ 步进   V 镜头   R 重算   B 交火   Esc 退出"
    if panel.visible:help.text="选择援左、援中或援右开战    ·    切换班长或方案将重新部署    ·    B 返回布置视图    Esc 退出"

func set_view(i):
    viewpoint=i
    span=[34.,21.8,23.,62.][i]
    orbit=[.43,.27,-.4,.43][i]
    angle=[.55,.41,.48,.55][i]
    aim()
func aim():
    var center=Vector3(2.2,2.64,-1.85) if viewpoint in [0,3] else Vector3(2.2,2.41,-1.48)
    if panel.visible:center=Vector3(5.62,1.37,3.5)
    cam.size=span
    cam.position=center+Vector3(sin(orbit)*cos(angle),sin(angle),cos(orbit)*cos(angle))*65.
    cam.look_at(center)
    panel.queue_redraw()
    refresh()
func toggle_fight():
    playing=false
    completed=int(builder.site.minutes/builder.site.cost)
    panel.visible=not panel.visible
    choose(leader,variant)
    set_view(0)
    if panel.visible:
        span=30.
        orbit=.13
        angle=.78
        aim()
func _unhandled_input(e):
    if automated:return
    if e is InputEventKey and e.pressed and not e.echo:
        var k=e.keycode
        if k>=KEY_1 and k<=KEY_6:choose(leader,k-KEY_1)
        match k:
            KEY_LEFT:choose((leader+2)%3,variant)
            KEY_RIGHT:choose((leader+1)%3,variant)
            KEY_ESCAPE:get_tree().quit()
            KEY_V:
                if not panel.visible:set_view((viewpoint+1)%4)
            KEY_B:toggle_fight()
            KEY_R:
                if not panel.visible and request==null:
                    playing=false
                    request=preload("res://post/worker.gd").new()
                    request.start(leader)
                    notice="本机 Qwen3.5 2B 正在重算 %s 的布置，原画面保留。换人或开战后不会覆盖当前方案。"%builder.site.profiles[leader][0]
                    refresh()
            KEY_G:street.visible=not street.visible
            KEY_SPACE:
                if not panel.visible:
                    if variant in [3,5]:variant=2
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
        if request.has("plans"):
            var i=request.index
            var proposal=request.result(i)
            var data=request.read("plans")
            var built=builder.apply(proposal.plan)
            if i!=leader or panel.visible or request.obsolete:
                notice="已丢弃过期方案，当前布置不变。"
            elif data.image!=source.image or data.site!=source.site or not built.refused.is_empty():
                notice="模型方案未通过场地或资源核对，保留原布置。"
            else:
                var same=sets[i][1].actions==built.actions
                sets[i][1]=built
                completed=int(builder.site.minutes/builder.site.cost)
                playing=false
                choose(i,2)
                notice="本机重新规划用时 %.2f 秒   ·   %s   ·   %s"%[proposal.ms*.001,"与前次相同" if same else "本次新布置","  ".join(built.actions)]
            request=null
            refresh()
        elif request.failed():
            notice="模型未返回，保留原布置。"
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
    var err=im.save_png(SAVE+"shots/"+tag+".png")
    assert(err==OK and im.get_size()==Vector2i(1280,820))

func photos():
    hud.hide()
    for v in 4:
        set_view(v)
        for i in 3:
            for j in [0,1,2,4]:
                choose(i,j)
                await capture("%s_%d_%s"%[CAMERAS[v],i,NAMES[j]])
        for j in [3,5]:
            choose(0,j)
            await capture(CAMERAS[v]+"_"+NAMES[j])
        print("Captured ",CAMERAS[v])
    hud.show()
    set_view(0)
    choose(0,2)
    await capture("controls")
    toggle_fight()
    var battles=[]
    for i in 3:
        var pairs=[]
        for v in [1,2]:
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
    FileAccess.open(SAVE+"run.json",FileAccess.WRITE).store_string(JSON.stringify(data,"  ")+"\n")
    get_tree().quit()
