extends "res://street/block.gd"
# World origin is the shop threshold. The two recipes never reach the base mesh.
var phase=0
var detailed=false
var timber=false

func cut(i,j):
    var x=X0+.05*(i+.5)
    return j>=70 and x>-2.68 and x<2.54

func wall_cell(i,j):
    if phase>0 and cut(i,j):return false
    return super.wall_cell(i,j)

func shell():
    var strip=super.shell()
    if phase>0:
        for j in 192:
            for i in 384:
                if cut(floori(i/3.),64+floori(j/3.)):strip[j*384+i]=0
    return strip

func opening(x,y,z,door=false,side=false,shutters=true):
    if side or x>2.64 or y>0 or z!=.18:super.opening(x,y,z,door,side,shutters)

func box(p,s,col,kind=STONE,angle=Vector3.ZERO,strength=1.):
    # Remove old ground-floor plinth across the new storefront.
    if phase==1 and is_equal_approx(p.z,.197) and p.y<1. and s.x>10:
        super.box(Vector3(5.1,p.y,p.z),Vector3(5.,s.y,s.z),col,kind,angle,strength)
        return
    super.box(p,s,col,kind,angle,strength)

func building(n):
    phase=n
    return dwelling(1 if n==2 else 0)

# A faceted ellipsoid, or a wheel with a flat hub. Local x is the axle.
func oval(p,s,c,b=Basis.IDENTITY,tire=false):
    var slices=16 if tire else 10
    var profile=[[-1,0],[-1,.82],[-.72,1],[.72,1],[1,.82],[1,0]] if tire else [[-1,0],[-.92,.60],[-.65,.91],[0,1],[.65,.91],[.92,.60],[1,0]]
    for j in profile.size()-1:
        var last=[]
        for i in slices+1:
            var a=TAU*i/slices
            var pair=[]
            for k in 2:
                var v=profile[j+k]
                pair.append(p+b*(s*Vector3(v[0],v[1]*cos(a),v[1]*sin(a))))
            if i:
                basecol(c,STONE,rand.randf_range(.91,1.04))
                if j>0:tri(last[0],pair[1],pair[0])
                if j<profile.size()-2:tri(last[0],last[1],pair[1])
            last=pair

func truck(rich):
    start(130)
    var red="b04027"
    var black="272628"
    box(Vector3(0,.71,.06),Vector3(1.74,.29,6.04),"2e2922")
    for z in [-1.94,1.93]:
        for signum in [-1,1]:
            var p=Vector3(signum*.99,.57,z)
            oval(p,Vector3(.207,.53,.53),"1e1d1d",Basis.IDENTITY,true)
            oval(p+Vector3(signum*.203,0,0),Vector3(.042,.288,.288),"6d6761",Basis.IDENTITY,true)
            if rich:
                oval(p+Vector3(signum*.247,0,0),Vector3(.038,.149,.149),black,Basis.IDENTITY,true)
                box(p+Vector3(0,.65,0),Vector3(.53,.09,1.4),"443d37")
    box(Vector3(0,1.27,-2.64),Vector3(1.69,.91,1.05),red)
    box(Vector3(0,1.34,-1.37),Vector3(2.22,1.03,1.52),red)
    box(Vector3(0,2.11,-1.38),Vector3(2.12,.70,1.43),"213641",PANE)
    for side in [-1,1]:
        for z in [-2.07,-.69]:
            box(Vector3(1.06*side,2.1,z),Vector3(.092,.82,.10),red)
        box(Vector3(side*1.12,1.13,-1.36),Vector3(.19,.11,1.33),"59483b")
        if rich:
            box(Vector3(side*1.135,1.49,-1.34),Vector3(.028,.65,1.12),"a53826")
            box(Vector3(side*1.17,1.68,-.97),Vector3(.06,.05,.25),"ceb998")
            beam(Vector3(side*1.1,1.95,-2.07),Vector3(side*1.43,2.2,-1.94),.044,black)
            box(Vector3(side*1.43,2.21,-1.94),Vector3(.12,.3,.14),black)
    box(Vector3(0,2.54,-1.37),Vector3(2.32,.17,1.65),red)
    box(Vector3(0,1.06,1.39),Vector3(2.36,.26,3.94),"724333",WOOD)
    for side in [-1,1]:
        for j in 4:
            box(Vector3(side*1.12,1.28+j*.194,1.4),Vector3(.083,.164,3.94),"a56038",WOOD)
        for k in 5:box(Vector3(side*1.18,1.57,-.50+k*.95),Vector3(.077,.92,.075),"564939")
        box(Vector3(side*.92,.86,3.4),Vector3(.23,.165,.08),"c73e1e")
    box(Vector3(0,1.44,3.32),Vector3(2.27,.57,.084),"975430",WOOD)
    if rich:
        for j in 3:
            for k in 4:
                var p=Vector3((j-1)*.682,1.65,k*.92)
                box(p,Vector3(.65,.90,.89),"a27744",WOOD)
                for m in [-1,1]:box(p+Vector3(m*.23,0,0),Vector3(.055,.941,.905),"493b27")
                if j!=2 or k<2:oval(p+Vector3(0,.62,0),Vector3(.32,.24,.448),"cbb48a")
    else:
        for j in 2:
            box(Vector3(j-.5,1.79,1.13),Vector3(.97,1.12,3.13-j*.39),"bd945d",WOOD)
    return st.commit()

func display_front(n):
    start(154)
    phase=n
    for side in [-1,1]:
        box(Vector3(-.06+side*2.65,1.48,.34),Vector3(.22,2.93,.27),"234d48",WOOD)
    if n==0:
        for i in 4:
            var x=-2.00+i*1.30
            box(Vector3(x,1.5,.36),Vector3(1.28,2.36,.20),"284043",PANE)
            box(Vector3(x,.397,.48),Vector3(1.30,.75,.15),"25615b",WOOD)
            box(Vector3(x-.63,1.44,.49),Vector3(.11,2.70,.19),"28564d",WOOD)
            box(Vector3(x,2.23,.49),Vector3(1.35,.081,.12),"b7ae89",WOOD)
    if n<2:
        box(Vector3(-.06,2.88,.45),Vector3(5.67,.62,.42),"22524b",WOOD)
        for dy in [-.255,.255]:box(Vector3(-.06,2.88+dy,.672),Vector3(5.57,.034,.044),"f2d49b")
        for i in 14:
            if n==1 and i in range(1,9):continue
            box(Vector3(-2.66+i*.40,2.65,1.02),Vector3(.40,.064,1.08),"b97939" if i%2 else "decfa3",WOOD,Vector3(.37,0,0))
    else:
        beam(Vector3(-2.64,3.43,.44),Vector3(-.41,2.57,.47),.19,"422e22")
        beam(Vector3(2.64,3.48,.40),Vector3(.26,2.50,.20),.18,"604629")
    return st.commit()

func wreck(rich,shop,n,x):
    start(1979+n)
    # Rich engine version has its own wares and pieces. No reference to them in B.
    if n==1:
        for i in (72 if rich else 9):
            var p=Vector3(rand.randf_range(-2.7,2.57),.131,rand.randf_range(.41,3.2))
            box(p,Vector3(.065,.056,.52*rand.randf()+.08),"85a69e" if i%3 else "54462c",PANE,Vector3(0,rand.randf()*6,0))
    else:
        for i in (280 if rich else 20):
            var a=rand.randf_range(-2.76,2.69)
            var z=rand.randf_range(.2,2.84)
            var d=.08+rand.randf()*(.27 if rich else .53)
            var h=.12+.70*rand.randf()*(1.-z/3.)
            if absf(a-x+z*.79)<1.26:h=2.38+.18*rand.randf()
            box(Vector3(a,h,z),Vector3(d*1.33,d*.86,d),["c99978","a8563c","e3c6a3","823f2c"][i%4],RIM,Vector3(rand.randf(),rand.randf()*6,rand.randf()))
        for i in (22 if rich else 5):
            var dx=rand.randf_range(-2.2,2.2)
            var p=Vector3(dx,3.03+rand.randf()*.79,-.35)
            var q=Vector3(dx+rand.randf()-.51,2.59 if dx<.7 else .26,1.54+rand.randf()*1.2)
            beam(p,q,.146 if rich else .25,"755237")
        box(Vector3(x-.56,2.73,.74),Vector3(3.58,.29,1.93),"94806c",STONE,Vector3(.31,.14,-.06))
        box(Vector3(x+.9,1.51,1.98),Vector3(2.95,.52,.26),"22524b",WOOD,Vector3(.38,.2,-.74))
    if rich:
        for i in 55:
            var side=1. if i%3 else -1.
            var z=rand.randf_range(.55,4.22)
            var p=Vector3((x-.78*z)+side*rand.randf_range(1.58,3.29),.21+rand.randf()*.18,z)
            var a=rand.randf_range(-.8,.8)
            if shop==0:
                oval(p,Vector3(.51,.224,.315),["dac291","b69a6f","c69f5a"][i%3],Basis.from_euler(Vector3(.03,a,.11)))
                if i%3==0:oval(p+Vector3(.1,.39,-.03),Vector3(.50,.229,.32),"d3bb93",Basis.from_euler(Vector3(.1,-a,-.15)))
            else:
                box(p+Vector3(0,.006*i,0),Vector3(.23,.13,rand.randf_range(1.8,3.67)),["93512f","d9ac72","cb9361"][i%3],WOOD,Vector3(.11,a-.28,.14))
        if shop==0:
            for i in 580:
                var z=rand.randf_range(1.7,5.42)
                var a=(x-z*.74)+(2.5 if i%3 else -2.5)+rand.randfn(0.,.52)
                var h=.026 if z>3.4 else .108
                var rad=rand.randf_range(.025,.092)
                box(Vector3(a,h,z),Vector3(rad,.038,rad*1.6),"dda33e",STONE,Vector3(0,rand.randf()*6,.1))
        for i in 11:
            var p=Vector3(rand.randf_range(-4.8,3.),.19,rand.randf_range(.5,4.1))
            box(p,Vector3(.163,.21,.32),"804334",BRICK,Vector3(.23,rand.randf()*6,.11))
    return st.commit()
