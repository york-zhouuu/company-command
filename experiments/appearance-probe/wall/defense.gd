extends RefCounted

# One tick is 100 ms. A and B hold the exposed lane, C is the player's reserve.
# The enemy support rifle D can only engage through empty cells of the actual wall.
const Geo = preload("res://geometry.gd")
const LIMIT = 180
const LINE = 2.85
const HEIGHT = 1.52
var solid:PackedByteArray
var team:Array
var tick := 0
var order := false
var events := []
var result := ""
var shots := []
var gap:bool

func soldier(id:String, blue:bool,x:float,z:float):
    return {"id":id,"blue":blue,"p":Vector2(x,z),"hp":4,"aim":-1,"ready":0}

func _init(cells:PackedByteArray):
    solid=cells
    team=[
        soldier("林",true,-3.69,1.32),soldier("周",true,-4.68,2.14),
        soldier("陈",true,.43,2.14),
        soldier("敌甲",false,-3.76,-2.18),soldier("敌乙",false,-4.74,-2.95),
        soldier("敌丙",false,-4.28,-3.96),soldier("敌丁",false,.45,-2.46)]
    gap=visible(team[6].p,team[2].p)

# An accepted wall revision changes the next query, never a shot already resolved.
func wall_changed(cells:PackedByteArray):
    solid=cells
    gap=visible(Vector2(.45,-2.46),Vector2(.43,2.14))

func visible(a:Vector2,b:Vector2)->bool:
    if minf(a.y,b.y)>.18 or maxf(a.y,b.y)<-.18: return true
    # Intersect the finite thickness of the wall, not just its centre plane.
    var left:=0.
    var right:=1.
    if not is_equal_approx(b.y,a.y):
        var f:=(-.18-a.y)/(b.y-a.y)
        var g:=(.18-a.y)/(b.y-a.y)
        left=maxf(0.,minf(f,g))
        right=minf(1.,maxf(f,g))
    var x0:=lerpf(a.x,b.x,left)
    var x1:=lerpf(a.x,b.x,right)
    var row:=floori((3.2-HEIGHT)/Geo.PITCH)
    var start:=maxi(0,floori((minf(x0,x1)+3.2)/Geo.PITCH))
    var end:=mini(Geo.NX-1,floori((maxf(x0,x1)+3.2)/Geo.PITCH))
    for col in range(start,end+1):
        if solid[row*Geo.NX+col]:return false
    return true

func command(reinforce:bool):
    if result!="" or team[2].hp==0:return
    order=reinforce
    events.append({"t":tick,"order":"预备队增援左翼" if order else "预备队警戒墙后"})

func step():
    if not result.is_empty():return
    tick+=1
    shots.clear()
    for i in range(2,6):
        var u=team[i]
        if u.hp<=0:continue
        var speed:=1. if u.hp==4 else .7
        if i==2:
            u.p=u.p.move_toward(Vector2(-3.4,2.59) if order else Vector2(.43,2.14),.265*speed)
        else:
            u.p.y+=speed*(.072 if u.aim<0 else .054)
    var hits:={}
    for i in team.size():
        var u=team[i]
        if u.hp==0:continue
        var close:=5.8
        var next:=-1
        for j in team.size():
            var v=team[j]
            if v.blue==u.blue or v.hp==0:continue
            var d:float=u.p.distance_to(v.p)
            if d<close and visible(u.p,v.p):
                close=d
                next=j
        if u.aim!=next:
            u.aim=next
            u.ready=maxi(u.ready,tick+(5 if u.blue else 14))
        elif next>=0 and u.ready<=tick:
            hits.get_or_add(next,[]).append(u.id)
            shots.append([i,next])
            u.ready=tick+(12 if u.hp==4 else 19)
    # Simultaneous fire. A lethal volley never cancels a shot already fired.
    for target in hits:
        var v=team[target]
        var before:int=v.hp
        v.hp=maxi(0,v.hp-hits[target].size())
        var consequence:="停火，退出防守" if v.blue else ("停止掩护" if target==6 else "停止突进")
        if v.hp>0:
            consequence="射速降低" if target in [0,1,6] else "射速与移动减慢"
            v.ready=maxi(tick+2,v.ready)
        events.append({"t":tick,"by":hits[target],"to":v.id,"blue":v.blue,"before":before,"hp":v.hp,
            "cause":"步枪命中","effect":consequence})
    var attackers:=0
    for i in range(3,6):
        var u=team[i]
        if u.hp<=0:continue
        attackers+=1
        if u.p.y>=LINE:result=u.id+" 越线，失守"
    if result=="" and (attackers==0 or tick>=LIMIT):
        result="守住防线" if attackers else "突击组全灭，守住防线"

func evidence():
    var losses:=[0,0]
    for u in team:
        if u.hp==0:losses[0 if u.blue else 1]+=1
    return {"central_sight":gap,"events":events,"ticks":tick,"result":result,"deaths":losses}
