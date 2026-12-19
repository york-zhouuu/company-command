extends RefCounted
## Static, fictional terrain. Markers and fire come only from the selected view.
const Field = preload("res://bridges/field.gd")
const SCALE = 1.80
const SEA = Color("193d48")
const LAND = Color("233630")
const ROAD = Color("495044")
const RIM = Color("53695d")

static func bank(x: float,y: float) -> float:
	return x+sin(y*0.037)*8+sin(y*0.09)*2.3+sin(y*0.13)

static func terrain(b) -> void:
	b.box(0,0,820,406,LAND)
	# Two riverbanks and a narrow ribbon of current.
	for i in 203:
		var y := i*2.0
		var left := bank(320,y)
		var right := bank(462,y+21)
		b.box(left-9,y,right-left+18,2,Color("455949"))
		b.box(left,y,right-left,2,SEA)
		b.box(left+4,y,2,2,Color("345965"))
		b.box(right-7,y,2,2,Color("345965"))
		if i%6==0:
			b.line(left+55,y,left+54,y+5,Color("316175"))
	for i in range(2,820,41):
		b.line(i,0,i,406,Color(0.74,0.85,0.8,0.055))
	for j in range(0,406,41):
		b.line(0,j,820,j,Color(0.74,0.85,0.8,0.055))
	# Raised ground between the crossings, with wooded edges.
	for i in range(6):
		for x in [216,615]:
			b.draw_arc(Vector2(x,203),23+i*7,0,TAU,50,Color(0.8,0.86,0.6,0.10),1.1,true)
	for i in range(138):
		var pos := Vector2(10+(i*97)%792,9+(i*73)%385)
		if pos.x>285 and pos.x<490 or absf(pos.y-203)>36 and pos.y>22 and pos.y<385:
			continue
		b.draw_circle(pos+Vector2(1,3),7,Color("152825"))
		b.draw_circle(pos,6,Color("405842") if i%3==0 else Color("344c3b"))
		b.draw_arc(pos,5,3.4,5.3,10,Color("648060"),1.1,true)
	for lane in 2:
		var y: float = Field.Y[lane]*SCALE
		b.box(0,y-37,820,74,ROAD)
		for x in [0,498]:
			var width := 306 if x==0 else 322
			for h in [-35,35]:
				b.line(x,y+h,x+width,y+h,Color("696d54"),1.5)
		b.box(291,y-53,205,114,Color("102632"))
		b.box(288,y-58,205,116,Color("4c5653"))
		for x in range(290,491,14):
			b.line(x,y-53,x,y+53,Color("3d4847"),1.8)
		for h in [-56,56]:
			b.line(288,y+h,493,y+h,Color("879589"),3)
			for x in range(288,494,40):
				b.box(x-3,y+h-4,7,9,Color("acb4a3"))
		b.draw_dashed_line(Vector2(6,y),Vector2(814,y),Color("868876"),1,9)
		for x in [700,741,782]:
			b.line(x+6,y-6,x,y,Color("97997c"),2)
			b.line(x,y,x+6,y+6,Color("97997c"),2)
		for h in [-1,1]:
			for j in 4:
				b.box(200+j%2*4,y+h*10+h*j*12-5,8,10,Color("988f68"))
		b.badge(351,y-87,80,Field.NAME[lane],b.LIGHT)
		b.badge(126,y-87,117,("一班" if lane==0 else "二班")+("  ·  警戒" if b.view.watch==lane else "  ·  轮巡"),b.BLUE)
		b.draw_dashed_line(Vector2(99,y-56),Vector2(99,y+56),b.GOLD,2,6)
	b.badge(18,190,88,"预备队",b.MINT)
	b.label(334,209,"青   石   河",16,Color("88bbc2"))
	b.label(694,209,"敌军来向   ←",15,b.RED)
	b.label(16,32,"防线  ┆",15,b.GOLD)

static func units(b) -> void:
	var v: Dictionary = b.view
	var actual := v.has("result")
	for dead in [true,false]:
		for id in v.markers:
			var u: Dictionary = v.markers[id]
			if not u.has("p"): continue
			if (u.get("hp",1)==0 or u.get("status")=="down")!=dead:
				continue
			var p: Vector2 = u.p*SCALE
			var ours: bool = id in Field.BLUE
			var c: Color = (b.MINT if id in Field.RESERVE else b.BLUE) if ours else b.RED
			var old: bool = u.get("old",false)
			if dead:
				b.draw_circle(p,10,b.INK)
				for i in [-1,1]:
					b.draw_line(p+Vector2(-6,i*6),p+Vector2(6,-i*6),c,3,true)
				if ours and id in Field.POST:
					b.badge(p.x-58,p.y-12,40,id,b.DIM)
				continue
			var r := 10.0
			b.draw_circle(p,r+3,b.INK)
			if ours:
				if id==b.selected:
					b.draw_arc(p,20,0,TAU,32,b.MINT,1.7,true)
				if old:
					b.draw_arc(p,r,0,TAU,24,c,2,true)
					continue
				b.draw_circle(p,r,c if actual or u.get("health_current",false) else b.DIM)
				b.draw_line(p+Vector2(-3,-4),p+Vector2(3,0),b.INK,2,true)
				b.draw_line(p+Vector2(-3,4),p+Vector2(3,0),b.INK,2,true)
			else:
				var poly := PackedVector2Array([p+Vector2(-12,0),p+Vector2(0,-12),p+Vector2(12,0),p+Vector2(0,12),p+Vector2(-12,0)])
				if old:
					b.draw_polyline(poly,Color(c,0.68),2,true)
				else:
					b.draw_colored_polygon(poly,c)
				if not old:
					b.draw_line(p+Vector2(-4,0),p+Vector2(4,0),b.INK,2,true)
			if id in v.fired:
				b.draw_arc(p,18,0,TAU,30,b.GOLD,2,true)
			if u.get("hp")==1 and (actual or u.get("health_current",false)):
				b.draw_arc(p,14,0,TAU,24,b.GOLD,2.5,true)
			if ours and id in Field.POST:
				b.badge(p.x-58,p.y-12,40,id,c)
	for shot in v.shots:
		var a: Vector2 = shot.from*SCALE
		var z: Vector2 = shot.end*SCALE
		var tint: Color = b.BLUE if shot.by in Field.BLUE else b.RED
		b.draw_line(a,z,Color(tint,0.26),6,true)
		b.draw_line(a,z,tint,1.6,true)
		b.draw_circle(a,4,b.GOLD)
		b.draw_arc(z,18,0,TAU,24,b.GOLD,2,true)
		for j in 6:
			var d := Vector2.from_angle(j*TAU/6)
			b.draw_line(z+d*19,z+d*24,b.GOLD,1.5,true)
