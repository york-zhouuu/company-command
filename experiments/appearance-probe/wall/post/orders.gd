extends RefCounted
# The same construction boundary accepts the two planners' ordered commands.
var site=JSON.parse_string(FileAccess.get_file_as_string("res://post/site.json"))
func valid(code,stock,used,time):
    if not code is String or code.length()!=2:return "指令格式"
    if not site.slots.has(code[0]) or not site.stock.has(code[1]):return "不存在的点或材料"
    if code[0] in used:return "点位被占"
    if stock[code[1]]<1:return "库存不足"
    if code[1]=="箱" and site.slots[code[0]][3]<2:return "箱子只能落地"
    if time<site.cost:return "工时不足"
    return ""

func apply(plan):
    var stock=site.stock.duplicate()
    var used={}
    var costs=0
    var actions=[]
    var refused=[]
    var scores=[[0,0],[0,0],[0,0]]
    for code in plan:
        var reason=valid(code,stock,used,site.minutes-costs)
        if reason!="":
            refused.append([code,reason])
            continue
        var at=code[0]
        var kind=code[1]
        var z=int(site.slots[at][4])
        used[at]=kind
        stock[kind]-=1
        costs+=int(site.cost)
        for k in 2:scores[z][k]+=int(site.parts[kind][k+1])
        actions.append(code)
    return {"actions":actions,"minutes":costs,"left":stock,"used":used,"zones":scores,"refused":refused}

func options(state):
    var legal=[]
    for letter in site.slots:
        for k in site.stock:
            if valid(letter+k,state.left,state.used,site.minutes-state.minutes)=="":legal.append(letter+k)
    return legal
