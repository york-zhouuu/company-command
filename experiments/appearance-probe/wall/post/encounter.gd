extends RefCounted
# Isolated lane defence game. All times are integer tenths of a second.
const END=180
const LINE=4.94
const AXES=[-1.84,.85,6.24]
var posts=[]
var units=[]
var events=[]
var tick=0
var end=""
var choice=-1
var trails=[]
var deaths=[0,0]

func add_unit(id,blue,zone,position,start):
    units.append({"id":id,"blue":blue,"zone":zone,"pos":position,"hp":4,"ready":start,"target":""})

func _init(state):
    posts=state.zones.duplicate(true)
    for z in 3:
        add_unit(["林","周","唐"][z],true,z,Vector3(AXES[z],1.66,.47),maxi(2,11-2*posts[z][1]))
    add_unit("陈",true,-1,Vector3(3.55,.95,.83),0)
    for z in 3:
        for n in (4 if z==0 else 3):
            var p=Vector3(AXES[z]+(.58 if n%2 else -.58),.65,10.35+floori(n/2.)*1.35)
            add_unit("敌"+str(units.size()-3),false,z,p,12+3*n)
func dispatch(z):
    if tick>0 or choice>=0 or z<0 or z>2:return
    choice=z
    var u=units[3]
    u.zone=z
    u.ready=maxi(2,11-2*posts[z][1])+ceili(absf(AXES[z]-u.pos.x)*1.5)
    events.append({"t":tick,"command":"陈增援"+["左","中","右"][z]+"区"})
func step():
    if choice<0 or end!="":return
    tick+=1
    trails=trails.filter(func(t):return tick-t[0]<3)
    var hits={}
    for u in units:
        if u.hp==0:continue
        if not u.blue:
            u.pos.z-=(.047 if u.hp==4 else .032)
        elif u==units[3]:
            u.pos=u.pos.move_toward(Vector3(AXES[choice]+.76,1.,.89),.48)
    for i in units.size():
        var u=units[i]
        if u.hp<=0 or u.ready>tick:continue
        var best=-1
        var priority=INF
        for j in units.size():
            var v=units[j]
            if u.zone!=v.zone or u.blue==v.blue or v.hp<=0:continue
            var distance=v.pos.z if u.blue else u.pos.distance_to(v.pos)
            if distance<priority:
                best=j
                priority=distance
        if best<0:continue
        var target=units[best]
        hits.get_or_add(best,[]).append(u.id)
        trails.append([tick,u.pos,target.pos,u.blue])
        u.ready=tick+(7 if u.blue else 17)+(3 if u.hp<4 else 0)
    # Every shot released in this tick counts even if the shooter is also killed.
    for target in hits:
        var v=units[target]
        var old=v.hp
        var block=mini(posts[v.zone][0],hits[target].size()) if v.blue else 0
        posts[v.zone][0]-=block
        v.hp=maxi(0,v.hp-hits[target].size()+block)
        var effect="区域防护吸收" if old==v.hp else ("开火变慢" if v.blue else "移动和开火变慢")
        if v.hp==0:
            deaths[0 if v.blue else 1]+=1
            effect="停止防守" if v.blue else "停止突进"
        events.append({"t":tick,"by":hits[target],"to":v.id,"before":old,"after":v.hp,"blue":v.blue,"zone":v.zone,"blocked":block,"cause":"步枪射击","effect":effect})
    var live=0
    for u in units:
        if not u.blue and u.hp>0:
            live+=1
            if u.pos.z<=LINE and end=="":end=u.id+"越线，失守"
    if end=="" and (live==0 or tick>=END):end="守住防线"

func proof():
    return {"order":choice,"ticks":tick,"outcome":end,"deaths":deaths,"events":events,"remaining":posts}
