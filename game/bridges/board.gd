extends Control
const Chart = preload("res://bridges/chart.gd")
const Field = preload("res://bridges/field.gd")
const INK = Color("0c171d")
const PANEL = Color("14242b")
const LINE = Color("29414a")
const LIGHT = Color("ebf0e9")
const DIM = Color("a4b8bd")
const MINT = Color("69e1b9")
const BLUE = Color("85c6ff")
const GOLD = Color("ffce78")
const RED = Color("ff907a")
var font := SystemFont.new()
var view := {}
var phase := ""
var notice := ""
var page := "facts"
var previous := ""
var mode := 0

func _ready() -> void:
	font.font_names = PackedStringArray(["PingFang SC","Microsoft YaHei","Noto Sans CJK SC","Arial"])
	# On macOS the first face of PingFang may be HK, with incomplete SC coverage.
	if not font.has_char("敌".unicode_at(0)):
		var zh := SystemFont.new()
		zh.font_names = PackedStringArray(["Heiti SC","Songti SC","Arial Unicode MS","Noto Sans CJK SC"])
		font.fallbacks = [zh]
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func box(x:float,y:float,w:float,h:float,color:Color) -> void:
	draw_rect(Rect2(x,y,w,h),color)

func line(x:float,y:float,u:float,v:float,c:Color,thick:float=1) -> void:
	draw_line(Vector2(x,y),Vector2(u,v),c,thick,true)

func label(x:float,y:float,value:String,sz:int=16,color:Color=LIGHT,width:int=-1) -> void:
	draw_string(font,Vector2(x,y),value,HORIZONTAL_ALIGNMENT_LEFT,width,sz,color)

func badge(x:float,y:float,w:float,title:String,c:Color) -> void:
	box(x,y,w,25,Color(INK,0.9))
	draw_string(font,Vector2(x,y+18),title,HORIZONTAL_ALIGNMENT_CENTER,w,14,c)

func stamp(t:int) -> String:
	return "%04.1f" % (t/1000000.0)

func _draw() -> void:
	if view.is_empty():
		return
	var actual := view.has("result")
	box(0,0,1280,800,INK)
	box(28,24,4,50,MINT)
	label(46,49,"双桥阻击战",28)
	label(47,75,"连队指挥    /    河谷防御    ·    单人",15,DIM)
	var phase_title: String = {"preparing":"战前部署","running":"交战中","paused":"已暂停","finished":"战斗复盘"}[phase]
	label(555,53,phase_title,18,GOLD if phase=="paused" else MINT)
	label(655,55,stamp(view.at),31)
	label(740,54,"/  30 秒",17,DIM)
	if actual:
		var score: Dictionary = view.result
		var status := "尚未突破" if view.at<Field.END else "双桥守住"
		if not score.held:
			status = ("双桥" if not false in score.crossed else Field.NAME[score.crossed.find(true)])+"失守"
		label(895,54,status,24,MINT if score.held else RED)
		label(1044,52,"战场实况    /    "+stamp(view.at)+" 秒",16,DIM)
	else:
		label(894,52,"防守目标",17,MINT)
		label(989,53,"阻止敌军越过任一座桥的防线",17)
	box(28,99,820,470,PANEL)
	label(46,129,"战场实况" if actual else "连长态势图",18)
	label(210,129,"我方 ●",15,BLUE)
	label(289,129,"预备队 ●",15,MINT)
	label(384,129,"敌军 ◆",15,RED)
	label(467,129,"负伤 ◎",15,GOLD)
	label(555,129,"阵亡 ×" if actual else "倒地 ×",15,LIGHT)
	label(686,129,"全场位置" if actual else "空心 ◇ 旧位置",15,DIM)
	draw_set_transform(Vector2(28,148))
	Chart.terrain(self)
	Chart.units(self)
	draw_set_transform(Vector2.ZERO)
	box(869,99,383,470,PANEL)
	if phase=="preparing":
		_briefing()
	elif page=="people" and phase=="finished":
		_people()
	else:
		_log(actual)
	if phase!="finished":
		_status()
	elif page=="radio":
		label(30,605,"按当时的收件还原。敌情仅来自已送达的报告或获准设备。",16,DIM)
	else:
		var r: Dictionary = view.result
		label(30,605,"我方    阵亡 %d    负伤 %d"%[r.down[0],r.hurt[0]],18,BLUE)
		label(337,605,"敌方    阵亡 %d    负伤 %d"%[r.down[1],r.hurt[1]],18,RED)
		label(745,605,"拖动时间轴查看伤亡前后，切换「连长收件」对照情报。",16,DIM)
	if not notice.is_empty():
		label(30,775,notice,17,GOLD)
	else:
		label(30,775,"复盘按当时的记录还原，拖动不会再次开火或发报。" if phase=="finished" else "空格  开始 / 暂停        1  增援北桥        2  增援南桥        S  存档        L  读档",15,DIM)
	label(1026,775,"青石河    /    步兵攻防演练",15,DIM)
	for mark in view.get("deaths",[]):
		var x: float = 40.0+1196.0*mark.at/Field.END
		box(x-2,618 if mark.ours else 644,4,7,BLUE if mark.ours else RED)

func _briefing() -> void:
	label(894,136,"连长简报",22)
	label(894,177,"敌军分两路过河，主攻方向待查。",18)
	label(894,209,"一班守北桥，二班守南桥。",18)
	for i in 3:
		var y := 264+i*99
		line(894,y-28,1226,y-28,LINE)
		label(894,y,["01    选择重点警戒方向","02    预备队只有两人","03    伤亡会改变战斗"][i],17,[MINT,BLUE,GOLD][i])
		label(894,y+29,["重点方向持续观察，另一侧每 3 秒","开战后根据目击报告调派。命令和","受伤后行动与射击变慢。阵亡后"][i],16,LIGHT)
		label(894,y+53,["扫视一次，接敌后跟踪目标。","报告各需 0.8 秒，增援还要赶路。","无法再开火、观察或发出新报告。"][i],16,LIGHT)

func _log(actual: bool) -> void:
	label(894,134,"伤亡记录" if actual else "连长收件",20)
	label(1125,132,"命中时刻" if actual else "到达时刻",15,DIM)
	line(894,152,1226,152,LINE)
	var log: Array = view.losses if actual else view.reports
	if log.is_empty():
		label(894,210,"暂无伤亡。" if actual else "等待前沿回报…",17,DIM)
	for i in mini(8,log.size()):
		var e: Dictionary = log[-i-1]
		var y := 187+i*46
		var c := DIM
		var message := ""
		if actual:
			c = GOLD if e.hp else (RED if e.id in Field.BLUE else MINT)
			message = "%s → %s   %s"%["、".join(e.by),e.id,"负伤" if e.hp else "阵亡"]
		else:
			c = {"lost":RED,"hurt":GOLD,"enemy":RED,"down":MINT}.get(e.tone,DIM)
			message = e.who+(" · 设备 " if e.channel=="device" else "    ")+e.text
		label(891,y,stamp(e.at),15,DIM)
		label(948,y,message,16,c,290)
		line(894,y+15,1226,y+15,LINE)
	if not actual and not log.is_empty():
		label(894,553,"最近一条    "+stamp(log.back().seen)+" 秒观察   /   "+stamp(log.back().at)+" 秒送达",14,DIM)

func _people() -> void:
	label(894,133,"个人记忆    /    截至 "+stamp(view.at)+" 秒",19)
	for i in view.people.size():
		var row: Dictionary = view.people[i]
		var y: int = 175+64*i
		line(894,y-25,1226,y-25,LINE)
		label(894,y,row.id+"     接触 %d   ·   目击倒地 %d"%[row.seen,row.down],16,BLUE)
		var sent: String = "未发报" if row.last.is_empty() else stamp(row.last.sent)+" 秒发报 "+row.last.field
		var recall: String = "无回忆" if row.recall.is_empty() else stamp(row.recall.at)+" 秒回忆"
		if not row.orders.is_empty():
			var entry: Dictionary=row.orders.back()
			var state: String="已获准" if entry.status=="approved" else "等待"
			if entry.kind=="plan": state="已读预案"
			recall=stamp(entry.at)+" 秒"+("沿用预案" if entry.has("origin") else state)
		if row.receipts.size()>row.handled.size():
			recall="已送达，未处理"
		elif row.handled.size()>row.orders.filter(func(e):return e.kind=="order").size():
			recall="已处理，待判断"
		label(894,y+23,sent+"  /  "+recall,14,DIM,330)
	label(894,554,"发报时间与送达时间分开。接触按个人编号。",14,DIM)

func _status() -> void:
	if phase=="preparing":
		label(30,606,"当前重点警戒%s。根据两班的目击报告，决定预备队增援哪一座桥。"%Field.NAME[view.watch],18)
		label(30,639,previous if not previous.is_empty() else "守住 30 秒即达成目标。阵亡人数会记录在复盘中。",16,DIM)
		return
	var dead := 0
	var hurt := 0
	var down := 0
	for id in view.markers:
		var u: Dictionary = view.markers[id]
		if id in Field.BLUE:
			dead += int(u.hp==0)
			hurt += int(u.hp==1)
		elif u.status=="down":
			down += 1
	label(30,608,"我方回传     阵亡 %d     负伤 %d"%[dead,hurt],18,BLUE)
	label(342,608,"倒地线索 %d"%down,18,RED)
	label(30,641,"接触编号只在本人视角有效。不同目击可能指向同一人。",16,DIM)
	var last := "待命"
	if not view.orders.is_empty():
		var o: Dictionary = view.orders.back()
		last = o.text+"    /    "+stamp(o.at)+" 秒"
	label(887,611,"预备队    "+last,17,MINT)
