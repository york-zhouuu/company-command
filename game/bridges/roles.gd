extends RefCounted
## Dual-bridge exercise adapters for personal options, choices and approval.
const Field=preload("res://bridges/field.gd")
const Decisions=preload("res://bridges/decisions.gd")
const Methods=preload("res://action/options.gd")
const Motion=preload("res://action/execution.gd")
var motion
const Planner=preload("res://command/planning.gd")
var planner:=Planner.new()
var decisions
var _intel
var _radio
var _book
var _cfg:Dictionary
var _tickets:={}
var _mail_counts:={}
var _checks:={}
var _own:={}
var _arrived:={}
var _planned := {}
var _received := {}
var _offered := {}
var _aim := {}
var destinations := {}
var _brief: Dictionary

func _init(parts, run: String, intel, radio, book, config: Dictionary, ids: Array):
	motion=Motion.new(parts.passage_provider,config.get("approach",{}))
	_intel=intel
	_radio=radio
	_book=book
	_cfg=config
	for id in ids:
		var link:Dictionary=config.links.get(id,{})
		if link.has("attention"):
			config.get_or_add("rules",{}).get_or_add(id,{}).notice_delay=link.attention
	decisions=Decisions.new(parts,run,config.get("rules",{}),ids,config.get("pools",{}))
	_brief=config.get("plan",{})

func _ask(who: String, kind: String, material: Dictionary, options: Array, extra: Dictionary, key: String) -> void:
	options.append({"id":"wait"})
	var input := {"who":who,"kind":kind,"at":material.at,"material":material,"options":options}
	input.merge(extra)
	decisions.ask(input,key)

func brief() -> void:
	if _brief.is_empty(): return
	for who in Field.RESERVE:
		_intel.memory.remember(who,{"kind":"简报","field":"plan","value":_brief.text,
			"seen":0,"id":"plan/"+str(_brief.version)},0)
		var doc: Dictionary=_intel.memory.material(who,0,"预案",["plan","body"])
		_ask(who,"plan",doc,[{"id":"prepare"},{"id":"reconsider"}],{"plan":_brief},who+"/plan")

func notice(note:Dictionary,at:int) -> void:
	var who:String=note.who
	_mail_counts[who]=_mail_counts.get(who,0)+1
	var key:="%s/inbox/%d"%[who,_mail_counts[who]]
	_tickets[key]=note.ticket
	_intel.memory.deliver(who,key,note.title,at)
	var doc:Dictionary=_intel.memory.material(who,at,"收件提示",["body"])
	_ask(who,"notice",doc,[{"id":"read"}],{"mail":key,"title":note.title,"sender":note.from},key)

func _handle(input:Dictionary,at:int) -> void:
	var who:String=input.who
	var key:String=input.mail
	var body:Dictionary=_radio.open(who,_tickets[key],at)
	if body.is_empty(): return
	if body.kind in ["mission","appointment","acknowledge","assignment"]:
		_staff_mail(who,body,input,at)
		return
	if body.kind=="order":
		if _book.apply(who,body.order,at):
			receive({"who":who,"order":body.order,"arrived":input.at},at)
			if _cfg.get("replies",false):
				_ask(who,"reply",_intel.memory.material(who,at,"主动答复",["order"]),[{"id":"reply"}],{"mail":key},key+"/reply")
		return
	var entry:={"id":key,"field":key,"kind":"来信","seen":input.at,"arrived":input.at,"value":input.title,"sender":input.sender}
	var kind:String=body.kind
	var options:=[]
	var fields:=[key,"body"]
	match kind:
		"report","confirmation":
			var r:Dictionary=body.report
			entry.value=r.text
			entry.seen=r.seen
			entry.origin=r.ref
			entry.account=r.duplicate(true)
			entry.account.erase("attempt")
			if who in Field.BLUE:
				kind="confirmed" if kind=="confirmation" else "forward"
				options=[{"id":"forward"},{"id":"summarize"},{"id":"comment"}]
				if kind=="forward": options.append({"id":"verify"})
				fields.append_array(_intel.senses.observed_fields(who,"视觉"))
			else:
				kind="shared"
				options=[{"id":"check"}]
		"delegate":
			entry.value="请转达给"+body.to+" · "+body.order.original
			options=[{"id":"relay"}]
		"verify":
			entry.value="请核实"+body.field
			fields.append(body.field)
			options=[{"id":"confirm"}]
		"ask":
			entry.value="是否收到第%d版命令？"%body.version
			kind="reply"
			fields.append("order")
			options=[{"id":"reply"}]
	_intel.memory.remember(who,entry,at)
	var doc:Dictionary=_intel.memory.material(who,at,"处理来信",fields)
	_ask(who,kind,doc,options,{"mail":key},key+"/act")

func _staff_mail(who:String,body:Dictionary,input:Dictionary,at:int) -> void:
	var post:Dictionary=_radio.roster.incumbent()
	match body.kind:
		"assignment":
			if _book.apply(who,body.order,at):
				receive({"who":who,"order":body.order,"arrived":input.at},at)
				_radio.acknowledge(body.order,who,at)
			return
		"acknowledge":
			if post.who==who:
				_book.duties.acknowledge(body.version,input.sender,at)
			return
		"appointment":
			if not _book.Authority.appoint(post,body.appointment,who): return
			_radio.roster.accept(who,body.appointment,at)
			_status_report(who,at,"接任"+post.post,"term/"+str(post.number))
		"mission":
			if not _book.accept_duty(who,body.order,at): return
	var transfer:Dictionary=_book.duties.brief()
	if transfer.is_empty(): return
	var task:Dictionary=transfer.mission
	_intel.memory.remember(who,{"field":"duty","id":"duty/%d"%task.version,"seen":task.at,
		"arrived":at,"kind":"岗位责任","value":task.original},at)
	_command(who,transfer,at)

func _status_report(who:String,at:int,text:String,key:String) -> void:
	_radio.report(who,{"field":"duty","id":key,"seen":at,"kind":"工作","value":text},at,"report")

func _command(who:String,brief:Dictionary,at:int,trigger:Dictionary={}) -> void:
	var again:=not trigger.is_empty()
	var task:Dictionary=brief.mission
	if at>=task.deadline: return
	var scope:Dictionary=_radio.roster.incumbent()
	if scope.who!=who: return
	var fields:=["duty","body"]
	fields.append_array(_intel.senses.observed_fields(who,"视觉"))
	var doc:Dictionary=_intel.memory.material(who,at,"分工复查" if again else "守桥委派",fields)
	var extra:={"stamp":scope.number,"mission":task,"assigned":brief.assigned,
		"confirmed":brief.confirmed,"review":again}
	if trigger.has("awaiting"): extra.awaiting=trigger.awaiting
	_ask(who,"command",doc,planner.methods(who,brief),extra,who+"/command")

func _publish_plan(input:Dictionary,entry:Dictionary,at:int) -> void:
	var who:String=input.who
	var v:int=input.mission.version
	var office:Dictionary=_radio.roster.incumbent()
	if office.who!=who or office.number!=input.stamp or _book.duties.post_version!=v or at>=input.mission.deadline:
		entry.status="stale"
		return
	# A reply may have been read while this review was queued or running.
	# Recheck only the trigger that justified this decision, not the world.
	if input.review and not planner.applicable(input,_book.duties.brief()):
		entry.status="stale"
		return
	var delay:int=0
	var awaiting:=""
	if entry.choice.begins_with("assign/"):
		var recipient:String=entry.choice.trim_prefix("assign/")
		if not _book.propose(who,input.stamp,recipient,at):
			entry.status="unauthorized"
			return
		entry.status="published"
		_status_report(who,at,"已派"+recipient+"增援","sent/%d/%s"%[v,recipient])
		if not input.review and not entry.has("review_after"):
			delay=_cfg.command.review
			awaiting=recipient
	elif entry.choice=="request":
		_status_report(who,at,"申请连部增援","request/"+str(v))
	delay=entry.get("review_after",delay)
	if at+delay>=input.mission.deadline: delay=0
	planner.decided(who,v,at,entry.choice,delay,awaiting)

func reconsider(at:int) -> void:
	for r in planner.due(at):
		if _radio.roster.incumbent().who!=r.actor or _book.duties.post_version!=r.version: continue
		var brief:Dictionary=_book.duties.brief()
		if brief.is_empty() or not planner.applicable(r,brief): continue
		_command(r.actor,brief,at,r)

func obstacle(who:String,at:int,observation:Dictionary,here:Vector2) -> void:
	var order:Dictionary=_received[who]
	var brief:String=Field.NAME[order.lane]+(" · 发现便道" if observation.has("width") else " · 入口受阻")
	var cue:={"kind":"通行","field":"passage","id":"passage/%s/%d"%[who,at],"seen":at,"value":brief}
	cue.merge(observation)
	_intel.memory.remember(who,cue,at)
	var doc:Dictionary=_intel.memory.material(who,at,"通路",["order","passage","body"])
	var methods:=Methods.options(motion.geometry,cue,_width(who),here,Field.position(who,order.lane))
	_ask(who,"route",doc,methods,{"version":order.version},who+"/route")

func _width(who:String) -> float:
	return _cfg.get("widths",{}).get(who,1.0)

func receive(item: Dictionary, at: int) -> void:
	var who: String=item.who
	var order: Dictionary=item.order
	_received[who]=order
	motion.stop(who,at,"cancel" if order.lane<0 else "replaced")
	destinations.erase(who)
	_intel.memory.remember(who,{"id":"order/"+str(order.version),"field":"order","kind":"命令",
		"value":order.text,"seen":order.at,"arrived":item.arrived},at)
	var doc: Dictionary=_intel.memory.material(who,at,"接令",["order","body"])
	if order.lane<0:
		_planned.erase(who)
		return
	var plan: Dictionary=_planned.get(who,{})
	if not plan.is_empty() and plan.version==order.plan and plan.lane==order.lane and order.limit.is_empty() and _intel.memory.current(who,plan.basis,at):
		var entry := {"who":who,"at":at,"kind":"order","choice":"go","origin":plan.attempt,
			"basis":doc.fields,"version":order.version,"arrived":item.arrived,"requested":at}
		decisions.log.append(entry)
		_submit(who,order,entry)
	else:
		var options := Methods.advance(motion.geometry,_own[who],Field.position(who,order.lane),_width(who),order)
		_ask(who,"order",doc,options,{"order":order,"arrived":item.arrived},who+"/order")
	_planned.erase(who)

func _submit(who: String, order: Dictionary, entry: Dictionary) -> void:
	if not _book.can_move(who,order):
		entry.status="not_authorized"
		return
	entry.status="approved"
	entry.lane=order.lane
	destinations[who]=order.lane
	motion.start(who,order,Field.position(who,order.lane),_width(who),entry.at)

func _offer(who: String, fact: Dictionary, at: int) -> void:
	var key: String=who+"/"+fact.field
	var status: String=fact.get("status","heard")
	if _offered.get(key)==status: return
	_offered[key]=status
	if who in Field.BLUE: _radio.report(who,fact,at,"device")
	consider_report(who,fact.field,at)

# A later request to confirm a contact must use what the speaker knows
# now. Re-reading a source does not send anything on its own.
func consider_report(who: String, field: String, at: int) -> void:
	var doc: Dictionary=_intel.memory.material(who,at,"直报",[field])
	if doc.facts.is_empty(): return
	var options:=[{"id":"send"},{"id":"recall"}]
	if doc.facts.front().get("status","")=="down": options.append({"id":"correct"})
	if _cfg.links.get(who,{}).get("urgent",false): options.append({"id":"urgent"})
	_ask(who,"report",doc,options,{},who+"/"+field+"/"+doc.facts.front().get("status","heard"))

func consider(who: String, own: Dictionary, at: int) -> void:
	var doc: Dictionary=_intel.current_view(who,at)
	var options := []
	var reach: float=Field.POST_RANGE if who in Field.BLUE else Field.RANGE
	for fact in doc.facts:
		if who in Field.BLUE or _cfg.partners.has(who):
			_offer(who,fact,at)
		if fact.kind!="视觉" or fact.status!="active": continue
		var distance: float=own.p.distance_to(fact.position)
		if distance<=reach+3.0:
			options.append({"id":fact.field,"distance":roundi(distance),"ref":fact.id})
	var key:=who+"/aim"
	if decisions.pending(key): return
	if options.is_empty():
		_aim.erase(who)
		return
	_ask(who,"aim",doc,options,{"moving":own.moving,"previous":_aim.get(who,"")},key)

func apply_ready(rows: Dictionary, at: int) -> void:
	for who in Field.RESERVE: _own[who]=rows[who].p
	var answers:Array=decisions.ready(at)
	while not answers.is_empty():
		_apply(answers,rows,at)
		answers=decisions.ready(at)

func _apply(answers:Array,rows:Dictionary,at:int) -> void:
	for answer in answers:
		var input: Dictionary=answer.input
		var entry: Dictionary=answer.decision
		var who: String=input.who
		if not answer.valid: continue
		if rows[who].hp<=0:
			entry.status="incapacitated"
			continue
		# A report quotes a dated direct observation, even if it is now old.
		# An action on changing evidence needs a fresh judgment.
		if input.kind in ["aim","order","plan"] and not _intel.memory.current(who,input.material,at):
			entry.status="reconsider"
			if input.kind=="order" and _received[who].version==input.order.version:
				var doc: Dictionary=_intel.memory.material(who,at,"接令",["order","body"])
				_ask(who,"order",doc,input.options.slice(0,-1),{"order":input.order,"arrived":input.arrived},who+"/order")
			continue
		match input.kind:
			"command": _publish_plan(input,entry,at)
			"route":
				if not _intel.memory.current(who,input.material,at) or not motion.choose(who,input.version,entry.choice,at):
					entry.status="stale"
				elif entry.choice=="report":
					for fact in input.material.facts:
						if fact.field=="passage": _radio.report(who,fact,at,"report",entry.attempt)
			"notice":
				if entry.choice=="read": _handle(input,at)
			"shared":
				if entry.choice=="check": _checks[who]=at
			"delegate","reply","forward","confirmed","verify":
				if entry.choice=="wait": continue
				var known:Dictionary={}
				if input.kind=="verify":
					for f in input.material.facts:
						if f.kind in ["视觉","听觉"]: known=f
				elif input.kind=="reply":
					for f in input.material.facts:
						if f.field=="order": known={"version":int(f.id.get_slice("/",1))}
				_radio.respond(who,_tickets[input.mail],entry.choice,at,known)
			"aim":
				if entry.choice=="wait": _aim.erase(who)
				else: _aim[who]=entry.choice
				# Accept a combined proposal outside the menu. Each additional
				# step still needs an actual personal observation and a link.
				for step in answer.also:
					if who not in Field.BLUE or not step is Dictionary or step.get("action")!="report": continue
					for fact in input.material.facts:
						if fact.id==step.get("ref") and fact.kind=="视觉":
							entry.get_or_add("reports",[]).append(fact.id)
							_radio.report(who,fact,at,"report",entry.attempt)
							break
			"report":
				if entry.choice in ["send","urgent","correct"]:
					_radio.report(who,input.material.facts.front(),at,"report",entry.attempt,entry.choice=="urgent",entry.choice=="correct")
				elif entry.choice=="recall":
					var field: String=input.material.facts.front().field
					var recalled: Dictionary=_intel.memory.recall(who,field,at)
					if not recalled.value.is_empty():
						var statement := {"kind":"回忆","field":field,"seen":recalled.seen,
							"id":recalled.basis.front(),"value":recalled.value}
						_radio.report(who,statement,at,"report",entry.attempt)
			"plan":
				if entry.choice=="prepare" and not _received.has(who):
					_planned[who]={"version":input.plan.version,"lane":input.plan.lane,
						"attempt":entry.attempt,"basis":input.material}
			"order":
				entry.merge({"version":input.order.version,"arrived":input.arrived})
				if entry.choice=="go": _submit(who,input.order,entry)

# Resolve only a current personal contact. Range is checked at the scene,
# not disclosed as a query against an invisible target.
func authorized(rows: Dictionary, at: int) -> Dictionary:
	var aim := {}
	for who in rows:
		if rows[who].hp<=0 or not _aim.has(who): continue
		var target: String=_intel.senses.resolve(who,_aim[who],at)
		if target.is_empty() or rows[target].hp<=0: continue
		var reach: float=Field.POST_RANGE if who in Field.BLUE else Field.RANGE
		if rows[who].p.distance_to(rows[target].p)<=reach:
			aim[who]=target
	return aim

func check_posts(rows:Dictionary,at:int) -> void:
	for who in destinations:
		var order:Dictionary=_received[who]
		if rows[who].p==Field.position(who,order.lane) and _arrived.get(who)!=order.version:
			_arrived[who]=order.version
			_book.duties.arrived(who,order.version,at)
			_radio.arrival(who,order,at)

func consume_checks() -> Dictionary:
	var checks:=_checks
	_checks={}
	return checks

func save() -> Dictionary:
	return {"planner":planner.save(),"motion":motion.save(),"tickets":_tickets,"counts":_mail_counts,"checks":_checks,"arrived":_arrived,"planned":_planned,"received":_received,"offered":_offered,"aim":_aim,
		"destinations":destinations,"decisions":decisions.save()}.duplicate(true)

func restore(data: Dictionary, at: int) -> bool:
	if not data.has_all(["tickets","counts","checks","arrived","planned","received","offered","aim","destinations","decisions"]): return false
	if not decisions.restore(data.decisions,at) or not planner.restore(data.get("planner",{}),at): return false
	# An order or a plan alone cannot prove a person's prior choice.
	var prepared := {}
	var approved := {}
	for e in decisions.log:
		if e.kind=="plan" and e.choice=="prepare":
			prepared[e.who]=e.attempt
		if e.kind=="order" and e.status=="approved":
			if e.has("origin") and prepared.get(e.who)!=e.origin: return false
			approved[e.who]=e.lane
	for who in data.planned:
		if prepared.get(who)!=data.planned[who].attempt: return false
	for who in data.destinations:
		if approved.get(who)!=data.destinations[who]: return false
	_tickets=data.tickets.duplicate()
	_mail_counts=data.counts.duplicate()
	_checks=data.checks.duplicate()
	_arrived=data.arrived.duplicate()
	_planned=data.planned.duplicate(true)
	for id in data.received:
		if not _book.applies_to(id,data.received[id]): return false
	_received=data.received.duplicate(true)
	_offered=data.offered.duplicate()
	_aim=data.aim.duplicate()
	destinations=data.destinations.duplicate()
	if not motion.restore(data.get("motion",{}),_received,at): return false
	return true
