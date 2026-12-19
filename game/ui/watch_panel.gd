extends RefCounted
## Projected data only. No observer, world or evidence store in the drawing code.
const PEOPLE = ["west","room","platform"]
const NAMES = ["甲","乙","丙"]

static func _clock(b, at: int) -> String:
	return b.stamp(at)+" s" if at>=0 else "待确认"

static func _latest(records: Array, key: String, fallback := "暂无") -> String:
	return fallback if records.is_empty() else records.back()[key]

static func overlay(b) -> void:
	if b.view.plan.screen:
		b.line(334,185,334,222,b.GOLD,5)
		b.label(242,202,"遮挡屏",14,b.GOLD)
	b.line(490,65,490,151,b.DIM,3)
	b.line(490,151,632,151,b.DIM,3)
	b.label(518,99,"乙   侧室",15,b.BLUE)
	b.label(479,192,"丙   观察组",15,b.MINT)
	b.line(471,198,431,198,b.MINT,1.5)
	for pos in [Vector2(470,198), Vector2(552,110)]:
		b.draw_circle(pos,6,b.MINT)
	b.label(40,367,"甲  随队      乙  隔墙      丙  兼顾两项工作",14,b.DIM)
	if not b.view.has("facts"):
		for i in 2:
			var record: Dictionary = b.view.known.get(["door","list"][i],{})
			if not record.is_empty():
				b.label(51,303+i*27,b.stamp(record.seen)+" s   "+record.text,15,b.GOLD if i==0 else b.MINT,285)

static func _briefing(b) -> void:
	b.label(865,138,"观察组的两项职责",21)
	b.line(865,155,1229,155,b.LINE)
	var watch: bool = b.view.plan.priority=="watch"
	for i in 2:
		var y := 176+i*103
		var active: bool = watch if i==0 else not watch
		var ink = b.MINT if active else b.DIM
		b.box(864,y,364,89,b.INK)
		b.box(864,y,4,89,ink)
		b.label(882,y+32,["监看入口","核对名单"][i],19,ink)
		b.label(1158,y+32,"优先" if active else "随后",15,ink)
		b.label(882,y+65,["先盯入口 5 秒，发现变化就回报。","先核对 6 人名单，低头时可能漏看。"][i],16,b.LIGHT)
	b.label(866,414,"本局条件",15,b.DIM)
	b.label(866,445,("甲的视线受阻" if b.view.plan.screen else "甲的视线畅通")+"   /   "+("强制打断对照" if b.view.plan.interrupt else "综合判断注意力"),16)
	b.label(866,489,"备用电源能恢复控制，仍需下令开门。" if b.view.plan.outage else "正常供电，可自行选择开关门时机。",16,b.GOLD)
	b.label(866,529,"单击下方条件切换，再开始接应。",15,b.DIM)

static func _person(b, i: int, detail: bool) -> void:
	var x := 28+i*412
	var id: String = PEOPLE[i]
	var row: Dictionary = b.view.audit.people[id]
	var ink = [b.MINT,b.BLUE,b.GOLD][i]
	b.box(x,161,400,390,b.PAPER)
	b.box(x,161,400,3,ink)
	x += 19
	b.label(x,201,NAMES[i]+"   /   "+row.post,19,ink)
	if i==2:
		b.label(x+224,201,b.view.audit.duty,15,b.DIM,136)
	b.line(x,218,x+361,218,b.LINE)
	if detail:
		b.label(x,247,"输入预览   ·   未调用模型",14,b.DIM)
		var preview := _latest(row.briefs,"text","尚未组织材料")
		for j in 4:
			b.label(x,277+j*23,preview.substr(j*20,20),16,b.LIGHT,360)
		b.label(x,381,"本次材料来源",14,b.DIM)
		var keys: Array = [] if row.briefs.is_empty() else row.briefs.back().basis
		var kinds := []
		for e in row.entries:
			if e.id in keys and e.kind not in kinds:
				kinds.append(e.kind)
		b.label(x,408," · ".join(kinds) if not kinds.is_empty() else "无",14,ink,360)
		b.label(x,445,"最近一次发报",14,b.DIM)
		if not row.attempts.is_empty():
			var use: Dictionary = row.attempts.back()
			b.label(x,475,_clock(b,use.at)+"   "+use.reason+("  ·  已发" if use.sent else "  ·  未发出"),16,ink)
			b.label(x,507,use.text,16,b.LIGHT,359)
		return
	b.label(x,248,"本人察觉    /    最近三条",14,b.DIM)
	var y := 276
	for item in row.observations.slice(-3):
		b.label(x,y,b.stamp(item.seen)+"   "+item.kind,14,ink,113)
		b.label(x+119,y,item.value,15,b.LIGHT,242)
		y += 25
	if row.observations.is_empty():
		b.label(x,y,"暂无观察",15,b.DIM)
	b.label(x,362,"注意变化    /    只供复盘",14,b.DIM)
	var why: String = _latest(row.misses,"why","无遗漏记录")
	b.label(x,387,why+"    ·    分心 %d 次"%row.interrupts.size(),16,b.LIGHT)
	b.label(x,421,"最近形成的记忆",14,b.DIM)
	b.label(x,446,_latest(row.entries,"value"),16,b.LIGHT,359)
	b.label(x,483,"上次回想    /    用于报告",14,b.DIM)
	b.label(x,512,_latest(row.recalls,"value","尚未回报"),17,ink,359)

static func draw(b) -> void:
	var v: Dictionary = b.view
	var end := v.has("audit")
	var prep: bool = b.phase=="preparing"
	var watch: bool = v.plan.priority=="watch"
	b.box(28,567,1224,206,b.PAPER)
	if end and b.page!="scene":
		b.box(28,100,1224,49,b.PAPER)
		b.label(49,131,"现场    主门"+("开启" if v.facts.door.open else "关闭"),17,b.MINT)
		b.label(261,131,"名单核完    "+_clock(b,v.audit.finished),16)
		var msg := "暂无报告"
		if not v.reports.is_empty():
			var latest: Dictionary = v.reports.back()
			msg = b.stamp(latest.at)+" s   "+latest.from+"   "+latest.text
		b.label(550,131,"连长已收    "+msg,16,b.LIGHT,678)
		for i in 3:
			_person(b,i,b.page=="context")
	else:
		b.box(28,100,796,462,b.PAPER)
		b.box(842,100,410,462,b.PAPER)
		b._map()
		if prep:
			_briefing(b)
		else:
			b._inbox()
	var task := "优先监看入口" if watch else "优先核对名单"
	if end:
		var step := _latest(v.audit.work,"text","尚无进展")
		b.label(50,601,task+"    /    "+step,17,b.MINT,640)
		b.label(750,601,"拖动时间轴，比较个人经历、现场与收件",16,b.DIM)
		b.label(50,649,"00 s",14,b.DIM)
		b.label(1180,649,"20 s",14,b.DIM)
	else:
		b.label(50,606,"二班   /   "+task,20,b.MINT)
		b.label(344,606,"一班接人，二班确认入口和接应名单。你负责门禁与通信车。",17)
		b.label(50,644,"若门落下，在来袭物抵达前尝试开门并移车。追问和要求核实都要等下属回复。",16,b.DIM)
	var hint := "分工只设工作重点。下属回报按任务约定，未调用模型。"
	if end:
		hint = "局后复盘    /    对照原局时刻，不重新计算观察或记忆。"
	elif not prep:
		hint = "1  关门     2  开门     3  移车       ·       右侧时间依次为收到、观察。当前未接入模型。"
	b.label(50,751,b.notice if b.notice else hint,15,b.GOLD if b.notice else b.DIM)
