extends RefCounted
## Station responsibilities and role-side comparison inputs. No world handle.
const D = preload("res://observation/deployment.gd")
const S = D.S
var state := {"checked":0, "work":0, "finished":-1, "reading":0, "allowed":true,
	"requests":[], "active":{}, "history":[], "promise":false}
var choice := "auto"
var retention := "clear"

func event(at: int, text: String) -> void:
	state.history.append({"at":at,"text":text})

func received(message: Dictionary, memory) -> void:
	state.requests.append(message.duplicate(true))
	event(message.at,"收到「%s」" % message.text)
	memory.remember(message.to,{"field":"request","value":message.text,
		"seen":message.issued,"arrived":message.at,"kind":"命令","id":message.key},message.at)
	if message.required:
		state.promise = true
		memory.remember(message.to,{"field":"commitment","value":"门况尚待核实",
			"seen":message.at,"kind":"责任","id":message.key+"/promise"},message.at)

func _choose(at: int, memory, who: String) -> void:
	if not state.active.is_empty():
		return
	if state.requests.is_empty():
		if state.promise and choice=="auto" and not state.get("retried",false):
			state.retried = true
			state.active = {"mode":"look","start":at,"remaining":800000}
			event(at,"仍须核实，继续观察")
		return
	var request: Dictionary = state.requests.pop_front()
	var mode := choice
	var last: Dictionary = memory.latest(who,"door",at)
	# Selection uses the role's available evidence, never the request's wording.
	if mode == "auto":
		if not last.is_empty() and at-last.seen <= 2*S:
			mode = "recall"
		elif state.checked < D.CHECKLIST.size() and state.allowed and not state.promise:
			mode = "read"
		else:
			mode = "look"
	request.mode = mode
	request.start = at
	request.remaining = {"recall":300000,"look":800000,"read":1500000}[mode]
	if mode=="read":
		request.remaining -= state.reading
	state.active = request
	event(at,("履职规则" if choice=="auto" else "角色侧对照")+" · "+{"read":"查通告","look":"重看入口","recall":"凭印象答复"}[mode])

func set_access(at: int, allowed: bool) -> void:
	state.allowed = allowed
	event(at,"恢复查阅权限" if allowed else "停止查阅，保留已读部分")

func advance(at: int, priority: String, memory, who: String, interrupted: bool) -> Dictionary:
	var dt := D.Site.STEP
	var work := {"look":false,"focus":0.85,"reply":"","progress":"","review":false,"job":"核对名单"}
	if interrupted:
		work.job = "注意被打断"
		return work
	_choose(at,memory,who)
	var active: Dictionary = state.active
	if not active.is_empty():
		var mode: String = active.mode
		work.job = {"read":"核对旧通告","recall":"回想","look":"重新观察"}[mode]
		if mode == "read" and not state.allowed:
			work.job = "查阅中止"
			state.active = {}
			work.reply = "denied"
			return work
		active.remaining = maxi(0,active.remaining-dt)
		if mode == "read":
			state.reading += dt
			if state.reading == 500000:
				memory.read_source(who,"notice",{"field":"heading","seen":-S,"value":"通告日期为昨日"},at,state.allowed)
				event(at,"读到通告日期")
		if active.remaining == 0:
			if mode == "read":
				memory.read_source(who,"notice",{"field":"notice","seen":-S,"value":D.NOTICE},at,state.allowed)
				state.reading = 0
			work.reply = mode
			work.look = mode == "look"
			work.review = work.look
			state.active = {}
		return work
	if (priority == "watch" and at <= 5*S) or state.finished >= 0:
		work.look = true
		work.focus = 0.0
		work.job = "留意入口"
	else:
		state.work += dt
		if state.work >= S:
			state.checked += 1
			state.work -= S
			work.progress = "名单已核 %d / %d" % [state.checked,D.CHECKLIST.size()]
			event(at,work.progress)
			if state.checked == D.CHECKLIST.size():
				state.finished = at
	return work

func restore(data: Dictionary) -> bool:
	if not data.has_all(state.keys()):
		return false
	state = data.duplicate(true)
	return true
