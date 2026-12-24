extends RefCounted
# Each variant is a replaceable local strategy. No completed plans or fixed destinations.
const WEIGHTS=[[1.7,.55,1.05],[.6,1.7,.84],[1.,1.,0.]]
func plan(builder,who):
    var actions=[]
    var w=WEIGHTS[who]
    while true:
        var state=builder.apply(actions)
        var best=""
        var top=-INF
        for code in builder.options(state):
            var slot=builder.site.slots[code[0]]
            var area=int(slot[4])
            var part=builder.site.parts[code[1]]
            var already=state.zones[area]
            var score=w[0]*part[1]+w[1]*part[2]
            if who<2:
                score+=w[2]*((1.5 if area==0 else 0.)-.68*already[0]-.36*already[1])
            # Shorter haul from entry breaks ties. Upper floor and side wall take extra effort.
            score-=.018*(absf(slot[0]-3.55)+absf(slot[2]-.18)+slot[1])
            if score>top:
                top=score
                best=code
        if best=="":break
        actions.append(best)
    return actions
