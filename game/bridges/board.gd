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
var brief:=""
var selected:=""
var recipient:=""
var orders_only:=true
var follow:=false
var version:=0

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
		label(989,53,view.objective,17)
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
	if follow: _tracking()
	draw_set_transform(Vector2.ZERO)
	box(869,99,383,470,PANEL)
	if phase=="preparing":
		_briefing()
	elif page=="timeline" and actual:
		_timeline()
	elif page=="paths" and phase=="finished":
		_paths()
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
		label(30,775,"B  切换演练        J  联合演练        空格  开战        1 / 2  直接增援        3  委派一班" if phase=="preparing" else "复盘按当时的记录还原，拖动不会再次开火或发报。" if phase=="finished" else "空格  开始 / 暂停        1  增援北桥        2  增援南桥        S  存档        L  读档",15,DIM)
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
		label(894,y+53,["扫视一次，接敌后跟踪目标。","报告分段传递，转报需要时间。","无法再开火、观察或发出新报告。"][i],16,LIGHT)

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
	if not actual and not view.conflicts.is_empty():
		label(894,553,"同一接触有相互矛盾的报告，位置待核实",14,GOLD)
	elif not actual and not log.is_empty():
		label(894,553,"最近一条    "+stamp(log.back().seen)+" 秒观察   /   "+stamp(log.back().at)+" 秒送达",14,DIM)

func _paths() -> void:
	label(891,135,("指令传递" if orders_only else "全部传递")+"  /  截至 "+stamp(view.at)+" 秒",18)
	var kinds:={"report":"报告","feedback":"回音","order":"命令","ask":"追问","delegate":"转达","verify":"核实","confirmation":"答复","operation":"操作"}
	var states:={"flight":"在途","held":"暂存","failed":"未送达","expired":"过期","interrupted":"中断","unavailable":"未发出"}
	var items:Array=view.paths
	if orders_only:
		items=items.filter(func(e):return e.kind in ["feedback","order","ask","delegate","mission","assignment","appointment","acknowledge"])
	if items.is_empty(): label(890,198,"此时尚无记录",16,DIM)
	for i in mini(7,items.size()):
		var e:Dictionary=items[-1-i]
		var y:=176+54*i
		var route:String=e.sender+" → "+e.to if e.to!="" else e.sender
		label(890,y,stamp(e.begin)+"    "+route+"    "+e.get("label",kinds.get(e.kind,e.kind)),16,BLUE,342)
		var note:String=states.get(e.state,"")
		if e.state=="arrived":
			note=stamp(e.at)+" 已达"
			if e.has("read"): note+="    "+stamp(e.read)+" 本人处理"
		label(944,y+24,note,14,DIM,280)
	label(890,555,"再次点击下方按钮切换指令与全部传递",14,DIM)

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
		if row.unread_order:
			recall="已送达，未处理"
		elif row.pending_order:
			recall="已处理，待判断"
		label(894,y+23,sent+"  /  "+recall,14,DIM,330)
	label(894,554,"发报时间与送达时间分开。接触按个人编号。",14,DIM)

func _status() -> void:
	if phase=="preparing":
		if not brief.is_empty():
			label(30,606,"3    委派一班    /    "+brief+"。   1、2 仍可直接派预备队。",18,MINT)
		else: label(30,606,"当前重点警戒%s。根据两班的目击报告，决定预备队增援哪一座桥。"%Field.NAME[view.watch],18)
		label(30,639,previous if not previous.is_empty() else "守住 30 秒即达成目标。阵亡人数会记录在复盘中。",16,DIM)
		return
	var mark:Dictionary=view.markers.get(selected,{})
	var pos:String="位置未知" if not mark.has("p") else "位置 "+stamp(mark.seen)+" 秒"+(" · 旧" if mark.old else "")
	var hp:="伤情未知"
	if mark.has("hp"):
		hp=("已确认" if mark.health_current else "上次")+" "+["阵亡","负伤","正常"][mark.hp]+" "+stamp(mark.checked)+" 秒"
	var tally:=[0,0,0]
	for who in view.roster:
		var u:Dictionary=view.markers.get(who,{})
		if u.get("health_current",false): tally[u.hp]+=1
	label(30,598,selected+"    "+pos+"    /    "+hp,16,BLUE)
	label(493,598,"阵亡 %d    伤 %d    正常 %d    未明 %d"%[tally[0],tally[1],tally[2],view.roster.size()-tally[0]-tally[1]-tally[2]],16,DIM)
	label(884,600,"预备队  /  "+(view.orders[version-1].text if version else "尚未发令"),17,MINT)
	for i in view.can_contact.size():
		var who:String=view.can_contact[i]
		var records:Array=view.feedback.get(str(version)+"/"+who,[])
		var summary:="待命"
		if not records.is_empty():
			var parts:=[]
			for stage in ["terminal","reply","accepted"]:
				var proof:=records.filter(func(r): return r.kind==stage)
				if proof.is_empty(): continue
				parts.append(proof.back().text.replace("本人回复 · ","答复"))
			if parts.is_empty():
				summary=records.back().text+(" · 逾时待查" if view.at-records.back().at>=view.remind else " · 尚无回音")
			else: summary=" / ".join(parts)
		label(884,627+i*26,who+"    "+summary,15,GOLD if who==recipient else DIM,360)

func _tracking() -> void:
	var center:Dictionary=view.markers.get(selected,{})
	if not center.get("follow",false): return
	box(560,4,254,106,Color(INK,0.96))
	label(571,26,"跟随  /  "+selected+"    "+stamp(center.seen)+" 秒",14,MINT)
	var focus:=Vector2(685,67)
	for id in view.markers:
		var u:Dictionary=view.markers[id]
		if not u.has("p") or u.get("old",true): continue
		var p:Vector2=focus+(u.p-center.p)*3.0
		if absf(p.x-focus.x)<113 and absf(p.y-focus.y)<31:
			draw_circle(p,5,MINT if id==selected else (BLUE if id in Field.BLUE else RED))
	draw_arc(focus,11,0,TAU,24,LIGHT,1.3,true)

func _timeline() -> void:
	label(892,137,"行动记录    /    截至 "+stamp(view.at)+" 秒",19)
	var verbs:={"rejected":"迟答未执行","invalid":"无效答复","assigned":"接下守桥责任","release":"解除委派","dispatch":"派出","request":"向连部请示","plan":"完成判断","vacant":"岗位空缺","succeed":"接任一班长","requested":"申请判断","computing":"开始判断","answered":"答复可用","superseded":"已被替代","expired":"超过期限","unavailable":"判断未返回","recompute":"恢复后重算","advance":"开始增援","blocked":"接近段受阻","search":"踏查中","surveyed":"查明便道","queue":"申请通行","cross":"进入便道","finish":"离开窄口","arrived":"抵达阵地","hold":"停止前进","cancel":"收到撤令","replaced":"改令中断","down":"阵亡中断"}
	var items:Array=view.timeline
	if items.is_empty(): label(894,193,"此刻还没有行动记录",16,DIM)
	for i in mini(11,items.size()):
		var e:Dictionary=items[-i-1]
		var y:=177+i*35
		label(894,y,stamp(e.at),16,DIM)
		label(952,y,e.who,16,BLUE,90)
		label(1048,y,verbs.get(e.phase,e.phase)+e.get("to",""),16,GOLD if e.phase in ["blocked","down"] else LIGHT,185)
