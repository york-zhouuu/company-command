extends Control
const WatchPanel = preload("res://ui/watch_panel.gd")
var page := "people"
## The tactical overlay receives a projection, never a world or a session.
const INK = Color("0c171d")
const PAPER = Color("14242c")
const LINE = Color("2c424a")
const LIGHT = Color("e4eee9")
const DIM = Color("9eb3b7")
const MINT = Color("66e2ba")
const GOLD = Color("ffc271")
const BLUE = Color("85bffa")
const RED = Color("ff927b")
var font := SystemFont.new()
var view := {}
var phase := "preparing"
var notice := ""
var previous := ""

func _ready() -> void:
	font.font_names = PackedStringArray(["PingFang SC","Microsoft YaHei","Noto Sans CJK SC","Arial"])
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func box(x:float,y:float,w:float,h:float,color:Color) -> void:
	draw_rect(Rect2(x,y,w,h),color)

func line(x:float,y:float,u:float,v:float,c:Color,thick:float=1) -> void:
	draw_line(Vector2(x,y),Vector2(u,v),c,thick,true)

func label(x:float,y:float,value:String,sz:int=16,color:Color=LIGHT,width:int=-1) -> void:
	draw_string(font,Vector2(x,y),value,HORIZONTAL_ALIGNMENT_LEFT,width,sz,color)

func stamp(t:int) -> String:
	return "%05.2f" % (t/1000000.0)

func _draw() -> void:
	if view.is_empty():
		return
	box(0,0,1280,800,INK)
	box(28,26,4,49,MINT)
	label(46,50,"西站接应",28)
	label(47,76,"02    /    观察分工     ·     北站台" if view.has("plan") else "01    /    单人指挥演练     ·     北站台",15,DIM)
	var mode: String = {"preparing":"待命","running":"指挥中","paused":"已暂停","finished":"局后复盘"}[phase]
	label(536,52,mode,19,GOLD if phase=="paused" else MINT)
	label(646,54,stamp(view.at),30)
	label(744,53,"/  20.00 秒",16,DIM)
	label(890,53,"空格  重新部署" if phase=="finished" else "空格  开始 / 暂停 / 继续     S 存档   L 读档",16,DIM)
	if view.has("plan"):
		WatchPanel.draw(self)
		return
	box(28,100,796,462,PAPER)
	box(842,100,410,462,PAPER)
	_map()
	_inbox()
	_footer()

func _map() -> void:
	var real := view.has("facts")
	label(50,132,"现场记录" if real else "连长态势图",20)
	label(223,132,"按当时事实还原" if real else "友军标记仅在收到报告后更新",15,DIM)
	label(721,132,"N   ↑",16,MINT)
	draw_set_transform(Vector2(46,152))
	box(0,0,760,390,Color("102027"))
	for i in range(0,760,24):
		line(i,0,i,390,Color("1b3037"))
	for j in range(0,390,24):
		line(0,j,760,j,Color("1b3037"))
	for x in range(15,752,18):
		box(x,38,4,26,LINE)
	for y in [43,59]:
		line(0,y,760,y,DIM,1.5)
	box(452,77,270,196,Color("20343a"))
	box(32,190,257,83,Color("20343a"))
	for x in [72,239,489,679]:
		box(x,261,13,12,Color("50646a"))
	for x in range(448,724,20):
		box(x,277,11,3,Color("6c8582"))
	for y in [71,284]:
		line(424,y,741,y,LINE,2)
	label(20,28,"西侧来向",14,DIM)
	if not view.has("plan"):
		label(452,102,"北站台",15,DIM)
	if not view.has("plan") or real or phase=="preparing":
		label(50,312,"集结区",15,DIM)
	for r in [Rect2(348,0,24,130),Rect2(348,270,24,36),Rect2(348,362,24,28)]:
		draw_rect(r,Color("547077"))
		for row in range(int(r.position.y)+5,int(r.end.y),9):
			line(350,row,369,row-4,LINE,2)
	# Intelligence available to the commander before the engagement.
	draw_dashed_line(Vector2(28,162),Vector2(580,162),Color(GOLD,0.6),2,7)
	for x in [42,56,70]:
		line(x,156,x+7,162,GOLD,2)
		line(x,168,x+7,162,GOLD,2)
	label(29,141,"预警  ·  约第 6 秒抵达门区",15,GOLD)
	draw_dashed_line(Vector2(125,230),Vector2(669,230),MINT,2,10)
	draw_circle(Vector2(672,230),16,MINT,false,2,true)
	line(665,230,679,230,MINT,2)
	line(672,223,672,237,MINT,2)
	label(646,210,"接应点",15,MINT)
	box(301,83,117,33,INK)
	label(316,106,"主防护门",16,GOLD)
	if not view.has("plan"):
		label(320,342,"手动侧门",15,DIM)
	else:
		WatchPanel.overlay(self)
	if real:
		if not view.facts.door.open:
			box(352,130,16,140,RED if view.facts.door.jam else GOLD)
		label(389,144,"卡住" if view.facts.door.jam else ("开" if view.facts.door.open else "关"),15,GOLD)
	else:
		draw_dashed_line(Vector2(360,130),Vector2(360,270),GOLD,2,5)
	var troop: Vector2 = Vector2(view.known.team)
	var van: Vector2 = Vector2(view.known.truck)
	if real:
		troop = Vector2(view.facts.team.x,view.facts.team.y)
		van = Vector2(view.facts.truck.x,view.facts.truck.y)
	box(troop.x-17,troop.y-11,34,22,INK)
	draw_rect(Rect2(troop.x-17,troop.y-11,34,22),MINT,false,2)
	line(troop.x-16,troop.y-10,troop.x+16,troop.y+10,MINT,1.8)
	line(troop.x-16,troop.y+10,troop.x+16,troop.y-10,MINT,1.8)
	label(troop.x-20,troop.y+34,"一班",15,MINT)
	box(van.x-20,van.y-12,40,24,BLUE)
	box(van.x-16,van.y-9,22,18,INK)
	for x in [-13,7]:
		for y in [-15,11]:
			box(van.x+x,van.y+y,8,5,BLUE)
	label(van.x+27,van.y+5,"通信车",15,BLUE)
	if real:
		var shot: Dictionary = view.facts.round
		if shot.state=="moving" or shot.state=="contact":
			draw_circle(Vector2(shot.x,shot.y),8,RED)
			draw_circle(Vector2(shot.x,shot.y),14,RED,false,1.5,true)
		label(464,339,"发信正常" if view.facts.radio.send else "发信中断",16,MINT if view.facts.radio.send else RED)
		label(464,368,"一班抵达" if troop.x>=672 else ("一班受阻" if view.facts.team.blocked else "一班尚未到达"),16)
	else:
		label(460,339,"一班位置依据",14,DIM)
		label(460,369,"出发前简报" if view.known.seen==0 else "第 "+stamp(view.known.seen)+" 秒回报",18,MINT)
	draw_set_transform(Vector2.ZERO)

func _source(id: String) -> String:
	match id.get_slice("/",0):
		"flight": return "来袭物"
		"walk": return "一班"
		"order": return "门禁控制"
		"outage": return "供电"
		_: return "现场"

func _inbox() -> void:
	var real := view.has("facts")
	label(864,134,"现场事件" if real else "收件记录",20)
	line(864,150,1230,150,LINE)
	var items: Array = view.events if real else view.reports
	if items.is_empty():
		label(865,195,"尚无事件" if real else "尚未收到回复",17,DIM)
	var y := 180
	for i in range(maxi(0,items.size()-5),items.size()):
		var item: Dictionary = items[i]
		label(865,y,stamp(item.at)+" s",14,GOLD if real else MINT)
		label(951,y,_source(item.source) if real else item.from,14,DIM)
		if not real and view.has("plan") and item.has("seen"):
			label(1117,y,"旧通告" if item.seen < 0 else stamp(item.seen)+" s 观察",13,DIM)
		label(865,y+24,item.text,16,LIGHT,365)
		y += 57
	line(864,461,1230,461,LINE)
	label(865,487,"当时连长收到的最后一份报告" if real else "最近发出的命令",14,DIM)
	var msg := "尚未下令"
	if real:
		msg = "尚无回复" if view.reports.is_empty() else view.reports.back().text
	elif not view.orders.is_empty():
		msg = view.orders.back().title
	label(865,522,msg,17,LIGHT,366)

func _footer() -> void:
	box(28,578,1224,194,PAPER)
	if phase=="finished":
		label(50,612,"拖动时间轴，比较现场与当时收到的报告",18)
		label(50,649,"00 s",14,DIM)
		label(1180,649,"20 s",14,DIM)
	else:
		label(50,613,"目标    让一班通过防护门，接到站内人员并保持通信。",19)
		label(50,646,"来袭物可能击中通信车。等一班过门后再关门，或提前让车驶离。关门太早会挡住一班。",16,DIM)
	label(50,750,notice if not notice.is_empty() else previous,15,GOLD if not notice.is_empty() else DIM,1170)
