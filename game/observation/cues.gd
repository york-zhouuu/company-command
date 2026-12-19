extends RefCounted
## Station-specific translations of physical changes. No AI or UI input.
const D = preload("res://observation/deployment.gd")

static func around(frame: Dictionary, previous: Dictionary, extra: Array = []) -> Array:
	var changed: bool = frame.open != previous.open
	var cues := [{"kind":"视觉","field":"door","point":D.GATE,"instant":changed,
		"value":"主门开着" if frame.open else "主门关着",
		"transition":"目击主门开启" if frame.open else "目击主门落下"},
		{"kind":"空间","field":"layout","point":D.GATE,"value":"入口连接站台"}]
	if changed:
		cues.append({"kind":"听觉","field":"sound","point":D.GATE,"strength":1.0,
			"value":"入口方向一声响，来源不明","precision":"仅方向"})
	if frame.team.blocked and not previous.blocked:
		cues.append({"kind":"社会","field":"halt","point":Vector2(frame.team.x,frame.team.y),
			"value":"看见同伴停步","instant":true})
	cues.append_array(extra)
	return cues

static func personal(frame: Dictionary, previous: Dictionary, work: Dictionary, dispatched: bool) -> Dictionary:
	var own := {"west":[],"room":[],"platform":[]}
	var team: Dictionary = frame.team
	if dispatched:
		var state := "途中"
		if team.blocked:
			state = "前进受阻，原因未明"
		elif team.x >= D.Site.EXIT_X:
			state = "已抵达接应点"
		elif team.x > D.Site.DOOR_RIGHT:
			state = "已穿过主入口"
		if state != previous.route:
			own.west.append({"kind":"行动反馈","field":"route","owner":"west","value":state,
				"position":Vector2i(team.x,team.y)})
	if team.blocked:
		own.west.append({"kind":"身体","field":"body","owner":"west","value":"脚下走不动了"})
	if "operate" in team.limits.values():
		own.west.append({"kind":"身体","field":"hand","owner":"west","value":"手上使不上力"})
	if frame.at >= 5*D.S:
		own.room.append({"kind":"时间","field":"waiting","owner":"room","value":"已等候五秒"})
	if not work.progress.is_empty():
		own.platform.append({"kind":"行动反馈","field":"list","owner":"platform","value":work.progress})
	return own
