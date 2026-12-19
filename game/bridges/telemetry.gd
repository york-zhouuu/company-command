extends RefCounted
## Server-side exercise devices. Only granted fields leave each device.
const Channels=preload("res://bridges/channels.gd")
const Field=preload("res://bridges/field.gd")
var _cfg:Dictionary
var _network
var _view
func _init(cfg,network,knowledge):
	_cfg=cfg
	_network=network
	_view=knowledge

func sample(rows:Dictionary,at:int,losses:Array,crossed:Array,volleys:Array=[]) -> void:
	var firing:=[]
	for shot in volleys:
		if shot.by in _cfg.roster: firing.append(shot.by)
	var items:=[]
	for lane in crossed:
		if _cfg.get("alarm",true):
			items.append({"kind":"report","report":{"who":"警戒线","seen":at,"tone":"lost","channel":"sensor",
				"text":Field.NAME[lane]+" · 敌军突破防线"}})
	if at%200000!=0 and losses.is_empty() and firing.is_empty() and items.is_empty(): return
	for who in _cfg.roster:
		var rule:Dictionary=_cfg.links.get(who,{})
		var u:Dictionary=rows[who]
		var item:={"kind":"friend","who":who,"seen":at}
		var position:bool=rule.get("position",true) and at<rule.get("position_until",Field.END+1)
		var health:bool=rule.get("health",true) and at<rule.get("health_until",Field.END+1)
		if at==0:
			position=rule.get("start_position",true)
			health=rule.get("start_health",true)
		if position:
			item.merge({"p":u.p,"lane":u.lane,"fire":who in firing and rule.get("fire",true)})
		if health:
			item.hp=u.hp
			for loss in losses:
				if loss.id==who:
					items.append({"kind":"report","subject":who,"report":{"who":"状态回传","seen":at,"tone":"lost" if loss.hp==0 else "hurt",
						"channel":"status","text":who+("阵亡" if loss.hp==0 else "负伤")}})
		if item.has("p") or item.has("hp"): items.append(item)
	if at==0:
		for i in items: _view.accept(at,i)
	elif not items.is_empty():
		_network.send("telemetry/%d"%at,"设备",Channels.HQ,{"kind":"telemetry","items":items},at,_cfg.get("telemetry_delay",800000))

func report(who:String,fact:Dictionary,channel:String,attempt:int) -> Dictionary:
	var msg:={"who":who,"seen":fact.seen,"ref":fact.id,"field":fact.field,"attempt":attempt,"channel":channel,
		"text":fact.value,"tone":"sound" if fact.kind=="听觉" else "recall","origin":who}
	var grant:={"kind":"report","report":msg}
	if fact.kind=="视觉":
		var lane:=int(fact.position.y>(Field.Y[0]+Field.Y[1])/2.0)
		var fallen:bool=fact.status=="down"
		msg.text=Field.NAME[lane]+(" · 倒地 " if fallen else " · 发现 ")+fact.field
		msg.tone="down" if fallen else "enemy"
		grant.point={"p":fact.position,"status":fact.status,"seen":fact.seen,"lane":lane,"ref":fact.id,
			"contact":who+"/"+fact.field,"precision":fact.precision,"channel":channel}
		grant.summary={"who":who,"seen":fact.seen,"channel":channel,"tone":"direction","text":Field.NAME[lane]+"方向有动静"}
	return grant
