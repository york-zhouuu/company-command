extends RefCounted
## Exercise direct mail. Reports, equipment packets and order deliveries
## retain their own times and authorizations. No access to world history.
const Field=preload("res://bridges/field.gd")
const DELAY=800000
var _links: Dictionary
var packets := []
var failed := []
var sent := []
var _mail := []
var _processed := {}
var deliveries := []

func _init(links: Dictionary) -> void:
	_links=links.duplicate(true)

func dispatch(order: Dictionary) -> void:
	for who in Field.RESERVE:
		var arrival: int=order.at+_links.get(who,{}).get("delivery",DELAY)
		_mail.append({"who":who,"order":order,"arrived":arrival,
			"due":arrival+_links.get(who,{}).get("attention",0)})

func next_due(end: int) -> int:
	for item in _mail:
		end=mini(end,item.due if item.has("delivered") else item.arrived)
	return end

func receive(at: int) -> Array:
	var result := []
	for item in _mail.duplicate():
		if item.arrived<=at and not item.has("delivered"):
			item.delivered=at
			deliveries.append({"who":item.who,"version":item.order.version,"at":at})
		if item.due<=at:
			_mail.erase(item)
			if item.order.version>_processed.get(item.who,0):
				_processed[item.who]=item.order.version
				result.append(item)
	return result

# Communicate only an observed fragment. A directional sound has no marker.
func report(who: String, fact: Dictionary, at: int, channel: String, attempt:=0) -> void:
	var link: Dictionary=_links.get(who,{})
	if channel=="device" and not link.get("contacts",false):
		return
	var message := {"who":who,"seen":fact.seen,"sent":at,"ref":fact.id,
		"field":fact.field,"attempt":attempt,"channel":channel,"text":fact.value,"tone":"sound" if fact.kind=="听觉" else "recall"}
	var markers := {}
	if fact.kind=="视觉":
		var fallen: bool=fact.status=="down"
		var lane:=int(fact.position.y>(Field.Y[0]+Field.Y[1])/2.0)
		message.text=Field.NAME[lane]+(" · 倒地 " if fallen else " · 发现 ")+fact.field
		message.tone="down" if fallen else "enemy"
		# Contact labels are local. Never de-duplicate people via a secret id.
		markers[who+"/"+fact.field]={"p":fact.position,"status":fact.status,
			"seen":fact.seen,"lane":lane,"ref":fact.id,"channel":channel,"precision":fact.precision}
	if channel=="report":
		if not link.get("send",true):
			failed.append(message)
			return
		sent.append(message)
	var duration: int=link.get(channel+"_delay",DELAY)
	_send(at+duration,markers,[message])

func _send(at: int, marks: Dictionary, reports: Array) -> void:
	packets.append({"at":at,"markers":marks,"reports":reports})

func telemetry(rows: Dictionary, at: int, losses: Array, crossed: Array, volleys: Array=[]) -> void:
	# The exercise grants friendly firing indicators, never their targets.
	var fired := []
	for shot in volleys:
		if shot.by in Field.BLUE and _links.get(shot.by,{}).get("fire",true):
			fired.append(shot.by)
	var alerts := []
	for lane in crossed:
		alerts.append({"who":"警戒线","seen":at,"tone":"lost","channel":"sensor",
			"text":Field.NAME[lane]+" · 敌军突破防线"})
	for loss in losses:
		if loss.id in Field.BLUE and _links.get(loss.id,{}).get("health",true):
			alerts.append({"who":"状态回传","seen":at,"tone":"lost" if loss.hp==0 else "hurt",
				"channel":"status","text":Field.NAME[loss.lane]+" · "+loss.id+("阵亡" if loss.hp==0 else "负伤")})
	if at%200000!=0 and alerts.is_empty() and fired.is_empty():
		return
	var marks := {}
	for who in Field.BLUE:
		var u: Dictionary=rows[who]
		var link: Dictionary=_links.get(who,{})
		var mark := {"channel":"status"}
		if at==0 or link.get("position",true):
			mark.merge({"p":u.p,"seen":at,"lane":u.lane})
		if at==0 or link.get("health",true):
			mark.merge({"hp":u.hp,"checked":at})
		marks[who]=mark
	_send(0 if at==0 else at+DELAY,marks,alerts)
	packets.back().fired=fired

func situation(at: int) -> Dictionary:
	var known := {}
	var reports := []
	var fired := []
	for p in packets:
		if p.at>at: continue
		if at-p.at<550000:
			fired.append_array(p.get("fired",[]))
		for key in p.markers:
			var mark: Dictionary=p.markers[key]
			var old: Dictionary=known.get_or_add(key,{})
			if key in Field.BLUE:
				if mark.get("seen",-1)>old.get("seen",-1):
					old.merge({"p":mark.p,"seen":mark.seen,"lane":mark.lane,"channel":"status"},true)
				if mark.get("checked",-1)>old.get("checked",-1):
					old.merge({"hp":mark.hp,"checked":mark.checked},true)
			elif mark.seen>old.get("seen",-1):
				known[key]=mark.duplicate()
		for report in p.reports:
			reports.append(report.merged({"at":p.at}))
	reports.sort_custom(func(a,b):return a.at<b.at if a.at!=b.at else a.who<b.who)
	return {"at":at,"markers":known,"reports":reports,"shots":[],"fired":fired}

func save() -> Dictionary:
	return {"packets":packets,"failed":failed,"deliveries":deliveries,"mail":_mail,"processed":_processed}.duplicate(true)

func restore(data: Dictionary, at: int, orders: Array) -> bool:
	if not data.has_all(["packets","failed","deliveries","mail","processed"]) or data.packets.is_empty():
		return false
	# Each issued order has a recipient-specific delivery or is still in transit.
	var covered := {}
	for receipt in data.deliveries:
		if receipt.at>at or receipt.version>orders.size(): return false
		covered.get_or_add(receipt.who,{})[receipt.version]=true
	for item in data.mail:
		if item.order not in orders: return false
		covered.get_or_add(item.who,{})[item.order.version]=true
		if item.order.at>at or item.due<=at or item.due<item.arrived: return false
	for who in Field.RESERVE:
		if covered.get(who,{}).size()!=orders.size(): return false
	for packet in data.packets:
		for mark in packet.markers.values():
			if mark.get("seen",0)>at or mark.get("checked",0)>at: return false
		for msg in packet.reports:
			if msg.seen>at or msg.seen>msg.get("sent",packet.at) or msg.get("sent",0)>packet.at:
				return false
	var copy:=data.duplicate(true)
	packets=copy.packets
	failed=copy.failed
	deliveries=copy.deliveries
	for packet in packets:
		for message in packet.reports:
			if message.channel=="report": sent.append(message)
	_mail=copy.mail
	_processed=copy.processed
	return true
