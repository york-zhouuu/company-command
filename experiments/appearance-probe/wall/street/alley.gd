extends "res://defense.gd"
# The squad is within the first room and the west alley. Check their dividing wall too.
func visible(a:Vector2,b:Vector2)->bool:
    for e in [-3.20,-3.00]:
        if (a.x-e)*(b.x-e)<0.:
            var z=lerpf(a.y,b.y,(e-a.x)/(b.x-a.x))
            if z>=-7.15 and z<=0.:return false
    return super.visible(a,b)
