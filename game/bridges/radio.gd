extends RefCounted
## Battle communication adapter. The transport owns each leg. Character
## handling lives in the personal inbox; the player sees only published grants.
const Channels=preload("res://bridges/channels.gd")
const Sensors=preload("res://bridges/telemetry.gd")
const HQ=Channels.HQ
const DELAY=800000
const Roster=preload("res://command/roster.gd")
const Authority=preload("res://command/authority.gd")
var roster
var transport
var sensors
var sent:=[]
var failed:=[]
var deliveries:=[]
var _cfg:Dictionary
var _view
var _world
var _ops:=[]
var _seen:={}
var _originals:={}
var _used:={}
var _receipts:={}
var _completed:={}
var _busy:={}
var _updates:={}
var _outcomes:=[]


func _init(parts,cfg:Dictionary,world,knowledge):
	_cfg=cfg
	roster=Roster.new(cfg)
	_world=world
	_view=knowledge
	transport=parts.delivery_provider.new()
	sensors=Sensors.new(cfg,transport,knowledge)

func _link(who:String) -> Dictionary:
	return _cfg.links.get(who,{})

func _post(target:String,at:int) -> String:
	return roster.holder(target,at)

func duty(order:Dictionary,post:String,at:int) -> void:
	transport.send("mission/%d"%order.version,HQ,post,{"kind":"mission","order":order,"ttl":_cfg.deadline},at,DELAY,_cfg.deadline)

func send_child(child:Dictionary,at:int) -> void:
	var actor:String=child.issuer
	var target:String=child.targets.front()
	var key:="child/%d/%d/%s"%[child.version,child.term,target]
	_operate(actor,target,{"kind":"assignment","order":child,"post":child.post_id},at,key)

func acknowledge(child:Dictionary,who:String,at:int) -> void:
	if not _link(who).get("return",true): return
	var key:="accepted/%d/%s"%[child.version,who]
	_operate(who,child.post_id,{"kind":"acknowledge","version":child.version},at,key)

func vacancy(who:String,at:int) -> void:
	var empty:Dictionary=roster.casualty(who,at,_world)
	if not empty.has("candidate") or not _cfg.command.get("succession_link",true): return
	transport.send("appoint/%d"%empty.number,HQ,empty.candidate,{"kind":"appointment","appointment":empty},at,DELAY,_cfg.deadline)

func _qualify(target:String,source:String,body:Dictionary,at:int) -> Dictionary:
	if target==HQ:
		if body.get("private",false) and body.term!=_view.rights(at).term: return {}
		return {"recipient":target}
	var who:=_post(target,at)
	if who=="":
		if _cfg.has("command") and target==_cfg.command.post:
			return {"retry":at+100000} if body.has("ttl") else {}
		for change in _cfg.posts:
			if change.post==target and change.at>at: return {"retry":change.at}
		return {"retry":at+body.ttl} if body.get("ttl",0)>0 else {}
	var rule:=_link(who)
	if not rule.get("receive",true): return {}
	if at<rule.get("offline_until",0):
		return {"retry":rule.offline_until} if rule.get("hold",false) else {}
	if body.kind=="assignment":
		var child:Dictionary=body.order
		var term:Dictionary=roster.incumbent()
		if who not in child.targets or term.who!=source or term.number!=child.term or at>=child.deadline: return {}
	if body.kind=="order" and who not in body.order.targets: return {}
	return {"recipient":who}

func _feedback(at:int,who:String,v:int,stage:String,text:String,attempt:String) -> void:
	_view.accept(at,{"kind":"feedback","who":who,"version":v,"stage":stage,"text":text,"attempt":attempt})

func transmit(order:Dictionary,target:String,at:int,key:String) -> void:
	var rule:=_link(target)
	var delay:int=rule.get("delivery",DELAY)
	if order.version>1: delay=rule.get("revision_delay",delay)
	var body:={"kind":"order","order":order,"ttl":rule.get("ttl",-1),"attempt":key}
	transport.send(key,HQ,target,body,at,delay,body.ttl)
	_feedback(at,target,order.version,"sent","已发出",key)

func enquire(who:String,v:int,at:int,key:String) -> void:
	transport.send(key,HQ,who,{"kind":"ask","version":v},at,_link(who).get("query_delay",DELAY))
	_feedback(at,who,v,"ask","已追问",key)

func delegate(order:Dictionary,via:String,who:String,at:int,key:String) -> void:
	transport.send(key,HQ,via,{"kind":"delegate","version":order.version,"order":order,"to":who},at,_link(via).get("delivery",DELAY))
	_feedback(at,who,order.version,"via","请"+via+"转达",key)

func _return(who:String,version:int,stage:String,text:String,at:int,attempt:String) -> void:
	var rule:=_link(who)
	if not rule.get("send",true) or not rule.get("return",true): return
	transport.send(stage+"/"+attempt,who,HQ,{"kind":"feedback","who":who,"version":version,
		"stage":stage,"text":text,"attempt":attempt},at,rule.get("return_delay",DELAY))

func arrival(who:String,order:Dictionary,at:int) -> void:
	if not _cfg.get("acceptance",false): return
	var key:="objective/%s/%d"%[who,order.version]
	if _completed.has(key): return
	_completed[key]=at
	_return(who,order.version,"accepted","已确认到位",at,key)

func report(who:String,fact:Dictionary,at:int,channel:String,attempt:=0,direct:=false,correction:=false) -> void:
	var grant:Dictionary=sensors.report(who,fact,channel,attempt)
	if correction: grant.correction=true
	var key:="%s/%s/%s/%d"%[who,channel,fact.id,attempt]
	if channel=="device":
		if _link(who).get("contacts",false):
			grant.report.sent=at
			transport.send(key,who,HQ,grant,at,_link(who).get("device_delay",DELAY))
		return
	if _link(who).get("private",false):
		grant.private=true
		grant.term=_view.rights(at).term
	var target:String=_cfg.routes.get(who,_cfg.partners.get(who,HQ))
	if direct and _link(who).get("urgent",false): target=HQ
	if target in _cfg.leaders: grant.ttl=_cfg.deadline
	_operate(who,target,grant,at,key)

func _operate(who:String,target:String,body:Dictionary,at:int,key:String) -> void:
	if _used.has(key): return
	_used[key]=true
	var duration:int=_link(who).get("operation",_cfg.get("operation",0))
	# Only an actual manual send occupies the sender's transmitter.
	var start:int=maxi(at,_busy.get(who,at)) if duration>0 else at
	_busy[who]=start+duration
	var op:={"who":who,"target":target,"body":body,"key":key,"start":start,"due":start+duration}
	if duration==0: _finish(op,at)
	else: _ops.append(op)

func _finish(op:Dictionary,at:int) -> void:
	var rule:=_link(op.who)
	var alive:bool=_world.read(op.who,["hp"]).get("hp",0)>0
	if not alive or not rule.get("send",true) or (op.body.has("post") and _post(op.body.post,at)!=op.who):
		failed.append({"who":op.who,"at":at,"key":op.key,"reason":"interrupted" if not alive else "unavailable"})
		if alive: _outcomes.append({"who":op.who,"at":at,"value":"本机未能发出","key":op.key})
		return
	if op.due>op.start:
		var proof:={"actor":op.who,"began":op.start}
		if _world.commit(_world.run,at,"radio/"+op.key,"transmit",{}, {},proof)!="applied": return
	var body:Dictionary=op.body
	if body.kind=="report":
		body.report.sent=at
		var field_key:String=op.who+"/"+body.report.field
		if body.erase("correction") and _updates.has(field_key):
			body.report.corrects=_updates[field_key]
			if body.has("point"): body.point.corrects=body.report.corrects
		_updates[field_key]=body.report.ref
		sent.append(body.report.duplicate(true))
	if body.kind=="feedback" and not rule.get("return",true): return
	var wait:int=rule.get("report_delay",DELAY) if body.kind=="report" else rule.get("return_delay",DELAY)
	if body.kind in ["order","assignment"]: wait=rule.get("relay_delay",DELAY)
	for window in rule.get("delays",[]):
		if window.start<=at and at<window.end: wait=window.delay
	transport.send(op.key,op.who,op.target,body,at,wait,body.get("ttl",-1))

func next_due(end:int) -> int:
	for op in _ops: end=mini(end,op.due)
	return transport.next_due(end)

func interrupt(who:String,at:int) -> void:
	# Only unfinished manual work belongs to the operator. In-flight mail
	# is owned by the transport and survives a casualty.
	for op in _ops.duplicate():
		if op.who==who:
			_ops.erase(op)
			failed.append({"who":who,"at":at,"key":op.key,"reason":"interrupted"})
	_busy.erase(who)

func advance(at:int) -> Array:
	for op in _ops.duplicate():
		if op.due<=at:
			_ops.erase(op)
			_finish(op,at)
	var notices:=[]
	for leg in transport.receive(at,_qualify):
		var b:Dictionary=leg.body
		var who:String=leg.recipient
		if who==HQ:
			_publish(leg,at)
			continue
		var ref:String=leg.key
		if b.kind=="order":
			deliveries.append({"who":who,"at":at,"version":b.order.version,"key":leg.key})
			if _link(who).get("ack",_cfg.get("acks",true)):
				_return(who,b.order.version,"terminal","终端已收",at,b.attempt)
			ref="order/%s/%d"%[who,b.order.version]
		if _seen.has(ref): continue
		_seen[ref]=at
		if _world.read(who,["hp"]).get("hp",0)<=0: continue
		var title:String={"mission":"岗位命令","assignment":"班长命令","appointment":"岗位交接","acknowledge":"分工回音","order":"新命令","report":"情况报告","delegate":"转达请求","ask":"询问","verify":"核实请求","confirmation":"核实回复"}.get(b.kind,"来信")
		var note:={"who":who,"arrived":at,"title":title,"from":leg.source,"ticket":leg.id}
		_originals[leg.id]={"notice":note,"body":b,"target":leg.target,"key":leg.key}
		notices.append(note.duplicate())
	return notices

func _publish(leg:Dictionary,at:int) -> void:
	var b:Dictionary=leg.body
	if b.kind=="telemetry":
		for item in b.items: _view.accept(at,item)
	elif b.kind=="report":
		if _cfg.get("attachments",false) and b.has("point"):
			var ticket:String="附件%d"%(_receipts.size()+1)
			_receipts[ticket]={"body":b,"term":_view.rights(at).term,"arrived":at}
			_view.accept(at,{"kind":"notice","title":"待查原件","ticket":ticket,"private":true})
			_view.accept(at,{"kind":"report","report":b.summary})
		else: _view.accept(at,b)
	elif b.kind=="feedback": _view.accept(at,b)

func inspect(ticket:String,at:int) -> bool:
	var record:Dictionary=_receipts.get(ticket,{})
	var access:Dictionary=_view.rights(at)
	if record.is_empty() or record.has("opened") or record.term!=access.term or not access.get("originals",true): return false
	record.opened=at
	_view.accept(at,record.body.merged({"private":true,"restricted":true}))
	_view.accept(at,{"kind":"opened","ticket":ticket})
	return true

func open(who:String,ticket:int,at:int) -> Dictionary:
	var item:Dictionary=_originals.get(ticket,{})
	if item.is_empty() or item.notice.who!=who or _post(item.target,at)!=who: return {}
	if not _link(who).get("read",true): return {}
	item.read=at
	return item.body.duplicate(true)

func respond(who:String,ticket:int,choice:String,at:int,known:Dictionary) -> void:
	var original:Dictionary=_originals[ticket]
	if original.notice.who!=who or not original.has("read") or _post(original.target,at)!=who: return
	var body:Dictionary=original.body
	var key:String=original.key+"/"+choice
	match choice:
		"relay":
			if body.kind!="delegate" or not _link(who).get("relay",true) or body.to not in body.order.targets: return
			_operate(who,body.to,{"kind":"order","order":body.order,"attempt":key},at,key)
		"reply":
			var v:int=body.get("version",body.get("order",{}).get("version",0))
			var text:="未见该令"
			if not known.is_empty(): text="本人回复 · 收到第%d版"%known.version
			_operate(who,HQ,{"kind":"feedback","who":who,"version":v,"text":text,"stage":"reply","attempt":original.key},at,key)
		"verify":
			if original.target not in _cfg.leaders: return
			_operate(who,original.notice.from,{"kind":"verify","return_to":original.target,"ref":body.report.ref,"field":body.report.field},at,key)
		"confirm":
			if known.is_empty(): return
			var grant:Dictionary=sensors.report(who,known,"report",0)
			grant.kind="confirmation"
			_operate(who,body.return_to,grant,at,key)
		"forward","summarize","comment":
			if original.target not in _cfg.leaders: return
			var data:=body.duplicate(true)
			data.kind="report"
			data.post=original.target
			var r:Dictionary=data.report
			r.via=who
			r.who=who
			r.quoted=original.notice.from
			r.text="转"+original.notice.from+" · "+r.text
			if choice=="comment":
				r.opinion="建议复核"
				r.text+=" · "+r.opinion
			if choice=="summarize" and data.has("summary"):
				data.erase("point")
				r.text=data.summary.text
				r.tone="direction"
			_operate(who,HQ,data,at,key)

func take_feedback() -> Array:
	# Return only feedback the operator could observe, never the remote failure.
	var local:=_outcomes
	_outcomes=[]
	return local

func history(at:int) -> Array:
	var trace:=[]
	var held:={}
	for e in transport.trace(at):
		if e.state=="held": held[e.id]=true
	for leg in transport.legs:
		if leg.sent>at or leg.body.kind=="telemetry": continue
		var row:={"sender":leg.source,"to":leg.target,"begin":leg.sent,"kind":leg.body.kind,
			"state":"held" if held.has(leg.id) else "flight","ref":leg.body.get("report",{}).get("ref","")}
		if row.kind=="feedback": row.label={"terminal":"终端回执","reply":"本人答复","accepted":"验收"}.get(leg.body.stage,"回音")
		if row.kind in ["mission","assignment","appointment","acknowledge"]:
			row.label={"mission":"连长委派","assignment":"班长派工","appointment":"接任通知","acknowledge":"分工回音"}[row.kind]
		if row.kind=="order": row.label="命令 · 第%d版"%leg.body.order.version
		if leg.get("at",at+1)<=at:
			row.state=leg.state
			row.at=leg.at
			row.to=leg.get("recipient",leg.target)
			var opened:Dictionary=_originals.get(leg.id,{})
			if opened.get("read",at+1)<=at: row.read=opened.read
		trace.append(row)
	for f in failed:
		if f.at<=at: trace.append({"sender":f.who,"to":"","begin":f.at,"kind":"operation","state":f.reason})
	trace.sort_custom(func(a,b):return a.begin<b.begin)
	return trace

func save() -> Dictionary:
	var data:Dictionary=transport.save()
	data.merge({"terms":roster.terms,"updates":_updates,"busy":_busy,"sent":sent,"failed":failed,"deliveries":deliveries,"ops":_ops,"seen":_seen,
		"originals":_originals,"used":_used,"receipts":_receipts,"completed":_completed})
	return data.duplicate(true)

func restore(data:Dictionary,at:int,orders:Array,children:Array) -> bool:
	if not roster.restore(data.get("terms",[]),at): return false
	if not data.has_all(["busy","updates","sent","failed","deliveries","ops","seen","originals","used","receipts","completed"]): return false
	if not transport.restore(data,at): return false
	var expected:={}
	for leg in data.legs:
		if leg.body.kind=="feedback" and leg.body.stage=="terminal":
			if not data.deliveries.any(func(d):return d.key==leg.body.attempt and d.who==leg.body.who): return false
		if leg.body.kind=="assignment" and leg.body.order not in children: return false
		if leg.body.kind=="mission" and leg.body.order not in orders: return false
		if leg.body.kind=="order":
			var v:int=leg.body.order.version
			if v<1 or v>orders.size() or leg.body.order!=orders[v-1]: return false
			if leg.state=="arrived": expected[leg.key]=leg.at
	for d in data.deliveries:
		if expected.get(d.key)!=d.at: return false
		expected.erase(d.key)
	if not expected.is_empty(): return false
	for ticket in data.originals:
		var record:Dictionary=data.originals[ticket]
		if ticket<0 or ticket>=data.legs.size() or data.legs[ticket].body!=record.body or data.legs[ticket].get("recipient")!=record.notice.who: return false
	for op in data.ops:
		if op.due<at or op.start>op.due: return false
	var copy:=data.duplicate(true)
	_updates=copy.updates
	_busy=copy.busy
	sent=copy.sent
	failed=copy.failed
	deliveries=copy.deliveries
	_ops=copy.ops
	_seen=copy.seen
	_originals=copy.originals
	_used=copy.used
	_receipts=copy.receipts
	_completed=copy.completed
	return true
