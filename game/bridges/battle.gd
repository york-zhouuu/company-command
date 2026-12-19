extends RefCounted
const Field = preload("res://bridges/field.gd")
const Session = preload("res://core/session.gd")
const Engagement = preload("res://bridges/engagement.gd")
const Contact = preload("res://bridges/contact.gd")
const Radio=preload("res://bridges/radio.gd")
const Roles=preload("res://bridges/roles.gd")
const DELAY = Radio.DELAY
const FORMAT = "bridges/6"
const Drills=preload("res://bridges/drills.gd")
const Channels=preload("res://bridges/channels.gd")
const Orders=preload("res://bridges/orders.gd")
var book
var knowledge
var session
var intel
var main: int
var ids: Array
var orders := []
var radio
var roles
var config: Dictionary
# A projection of E2, never an independent list of battle outcomes.
var events: Array:
	get:
		var result := []
		for e in session.world.history("exchange"):
			if not e.detail.shots.is_empty():
				result.append({"at":e.at,"shots":e.detail.shots,"losses":e.detail.losses})
		return result
var _last := []

func _init(parts, focus := 0, attack := 0, battle := "", saved_options: Variant=null) -> void:
	main = attack
	config = (parts.exercise if saved_options==null else saved_options).duplicate(true)
	var initial := Field.setup(main,config.get("names",{}))
	for who in config.get("positions",{}):
		initial[who].p=config.positions[who]
	ids = initial.keys()
	if config.has("approach"):
		var site:Dictionary=config.approach
		initial[site.id]={"width":site.width,"side":site.side}
	session = Session.new(parts,initial,battle)
	intel = Contact.new(parts,session,ids,focus,config.get("walls",Field.WALLS))
	intel.patrol=config.get("patrol",{})
	var cfg:=Channels.deployment(config)
	knowledge=parts.knowledge_provider.new(cfg.access,cfg.roster,cfg.get("life",1800000))
	radio=Radio.new(parts,cfg,session.world,knowledge)
	book=Orders.new(cfg,radio,knowledge)
	orders=book.versions
	roles = Roles.new(parts,session.run,intel,radio,book,cfg,ids)
	if saved_options==null:
		knowledge.accept(0,{"kind":"objective","text":"阻止敌军越过任一座桥的防线"})
		radio.sensors.sample(initial,0,[],[])
		roles.brief()
		roles.apply_ready(initial,0)

func pump(instance: String, wall: int) -> void:
	session.advance(instance,wall,_step,Field.END)

func dispatch(lane:int,limit:="",request:="",original:="") -> bool:
	return session.phase=="running" and book.issue(session.clock.now,lane,limit,request,original)

func entrust(request:String="") -> bool:
	return session.phase=="running" and book.entrust(session.clock.now,request)

func contact(action:String,who:String,version:int,request:="",via:="") -> bool:
	return session.phase=="running" and book.contact(session.clock.now,action,who,version,request,via)

func inspect(ticket:String) -> bool:
	return session.phase=="running" and radio.inspect(ticket,session.clock.now)

func _step(start: int, finish: int) -> void:
	roles.apply_ready(Field.rows(session.world,ids),start)
	var cursor:=start
	while cursor<finish:
		var tick:=cursor-cursor%Field.STEP+Field.STEP
		var at: int=roles.decisions.next_due(radio.next_due(tick))
		if at>finish: break
		session.world.advance(session.run,at)
		var rows := Field.rows(session.world,ids)
		for note in radio.advance(at): roles.notice(note,at)
		roles.apply_ready(rows,at)
		if at==tick:
			_tick(at,rows)
		for feedback in radio.take_feedback():
			intel.memory.remember(feedback.who,{"kind":"本端反馈","field":"transmit","id":"local/"+feedback.key,"seen":at,"value":feedback.value},at)
		cursor=at

func _tick(at: int, before: Dictionary) -> void:
	var w=session.world
	var changes := Engagement.maneuver(before,roles,at,w)
	if not changes.is_empty():
		if w.commit(session.run,at,"advance/%d"%at,"move",changes)!="applied":
			changes = {}
	var rows := Field.rows(w,ids)
	roles.motion.committed(rows,at)
	roles.check_posts(rows,at)
	roles.reconsider(at)
	intel.scan(rows,at,_last,roles.consume_checks())
	for who in ids:
		if rows[who].hp>0 and rows[who].lane>=0:
			roles.consider(who,rows[who],at)
	roles.apply_ready(rows,at)
	var result := Engagement.exchange(rows,roles.authorized(rows,at),at)
	if not result.write.is_empty():
		var detail := {"shots":result.shots,"losses":result.losses}
		if w.commit(session.run,at,"combat/%d"%at,"exchange",result.write,{},detail)!="applied":
			result = {"shots":[],"losses":[]}
	_last = result.shots
	Drills.damage(w,session.run,config.get("approach",{}),_last,at)
	for loss in result.losses:
		intel.injury(loss,at)
		if loss.hp==0:
			radio.interrupt(loss.id,at)
			radio.vacancy(loss.id,at)
			roles.motion.stop(loss.id,at,"down")
	var crossed := []
	for id in changes:
		if id not in Field.BLUE and rows[id].p.x<=Field.LINE:
			crossed.append(rows[id].lane)
	radio.sensors.sample(Field.rows(w,Field.BLUE),at,result.losses,crossed,result.shots)

func situation(at: int) -> Dictionary:
	at=clampi(at,0,session.clock.now)
	if session.phase!="finished" and knowledge.rights(at)!=knowledge.rights(session.clock.now):
		at=session.clock.now
	var view: Dictionary=knowledge.view(at)
	view.watch=intel.watch
	view.remind=config.get("remind",3000000)
	view.can_contact=Field.RESERVE.filter(func(id): return id in view.roster)
	return view

func allow_effect(request:Dictionary) -> bool:
	return session.phase=="running" and knowledge.release(request,session.clock.now)

func review(at: int) -> Dictionary:
	if session.phase!="finished":
		return {}
	at = clampi(at,0,Field.END)
	var view := situation(at)
	view.markers = Field.rows(session.world,ids,at)
	view.shots = []
	view.fired = []
	view.losses = []
	for e in events:
		if e.at>at:
			break
		if at-e.at<550000:
			view.shots.append_array(e.shots.duplicate(true))
		for loss in e.losses:
			var entry: Dictionary = loss.duplicate(true)
			entry.at = e.at
			view.losses.append(entry)
	view.result = Field.verdict(view.markers)
	view.timeline=roles.motion.history.filter(func(e):return e.at<=at).duplicate(true)
	var replies:Array=roles.decisions.trace(at)
	var invalid:Dictionary={}
	for e in roles.decisions.log:
		if e.at<=at and e.get("status") in ["incapacitated","reconsider","stale","unauthorized","invalid"]:
			invalid.get_or_add(e.who,{})[e.attempt]="invalid" if e.status=="invalid" else "rejected"
	for row in replies:
		if row.phase=="answered":
			row.phase=invalid.get(row.who,{}).get(row.attempt,row.phase)
	view.timeline.append_array(replies)
	for records in [roles.planner.history,book.duties.history]:
		view.timeline.append_array(records.filter(func(e):return e.at<=at).duplicate(true))
	for term in radio.roster.terms:
		if term.at>0 and term.at<=at:
			view.timeline.append({"at":term.at,"who":term.get("former",term.who),"phase":"vacant" if term.who=="" else "succeed"})
	# Preserve chronology across simultaneous request, answer and movement.
	var priority:={"succeed":-1,"requested":0,"computing":1,"answered":2,"plan":3,"dispatch":4}
	view.timeline.sort_custom(func(a,b):return a.at<b.at or (a.at==b.at and priority.get(a.phase,3)<priority.get(b.phase,3)))
	return view

func communications(at:int) -> Array:
	if session.phase!="finished": return []
	return radio.history(clampi(at,0,Field.END))

func witnesses(at: int) -> Array:
	if session.phase!="finished":
		return []
	var entries := []
	for id in Field.BLUE:
		var row: Dictionary = intel.memory.review(id,at)
		var seen := {}
		var heard := ""
		for e in row.entries:
			if e.kind=="视觉":
				seen[e.field] = e.status
			elif e.kind=="听觉":
				heard = e.value
		var reports: Array=radio.sent.filter(func(r):return r.who==id and r.sent<=at)
		var actions: Array=roles.decisions.log.filter(func(r):return r.who==id and r.kind in ["order","plan"] and r.at<=at)
		var receipts: Array=radio.deliveries.filter(func(r):return r.who==id and r.at<=at)
		var handled: Array=row.entries.filter(func(e):return e.kind=="命令")
		var unread:=receipts.any(func(r):return not handled.any(func(h):return h.id=="order/"+str(r.version)))
		var pending:=handled.any(func(h):return not actions.any(func(a):return a.get("version",0)==int(h.id.get_slice("/",1))))
		entries.append({"unread_order":unread,"pending_order":pending,"id":id,"receipts":receipts.duplicate(true),"handled":handled,"seen":seen.size(),"down":seen.values().count("down"),
			"sound":heard,"last":reports.back().duplicate(true) if not reports.is_empty() else {},
			"recall":row.recalls.back() if not row.recalls.is_empty() else {},"orders":actions.duplicate(true)})
	return entries

func save() -> Dictionary:
	if session.phase not in ["running","paused"] or session.clock.now!=session.world.now:
		return {}
	var world: Dictionary = session.world.save()
	return {"format":FORMAT,"battle":session.battle,"main":main,"watch":intel.watch,
		"clock":session.clock.save(),"world":world,"commits":world.changes.size(),
		"intel":intel.save(),"orders":orders.duplicate(true),"config":config.duplicate(true),
		"radio":radio.save(),"roles":roles.save(),"book":book.save(),"knowledge":knowledge.save()}

# Check the historical evidence, never fire again during restoration.
func _recover_exchange() -> bool:
	for e in session.world.history("exchange"):
		if not e.detail.get("shots") is Array or not e.detail.get("losses") is Array:
			return false
		var hits := {}
		for shot in e.detail.shots:
			if not shot is Dictionary or not shot.has_all(["by","to","from","end","lane"]):
				return false
			hits.get_or_add(shot.to,[]).append(shot.by)
		for loss in e.detail.losses:
			if not loss is Dictionary or not loss.has_all(["id","by","hp","lane"]):
				return false
			if hits.get(loss.id)!=loss.by or e.write.get(loss.id,{}).get("hp")!=loss.hp:
				return false
			hits.erase(loss.id)
		if not hits.is_empty():
			return false
		for who in e.write:
			if e.write[who].has("hp") and not e.detail.losses.any(func(l): return l.id==who):
				return false
		if e.at==session.clock.now-session.clock.now%Field.STEP:
			_last=e.detail.shots
	return true

static func load_game(parts, data: Dictionary, wall: int):
	if not data.get("format") is String or data.format!=FORMAT or data.get("main") not in [0,1] or data.get("watch") not in [0,1]:
		return null
	if not data.has_all(["battle","clock","world","intel","orders","radio","roles","config","commits","book","knowledge"]):
		return null
	if not data.world is Dictionary or not data.world.get("changes") is Array or data.world.changes.size()!=data.commits:
		return null
	if not data.config is Dictionary or not data.battle is String or data.battle.is_empty():
		return null
	var game = new(parts,data.watch,data.main,data.battle,data.config)
	var s = game.session
	if not s.restore_clock(data.clock,wall) or not s.world.recover(data.world):
		return null
	var at: int = s.clock.now
	if at!=s.world.now or at>=Field.END or not game._recover_exchange() or not game.intel.restore(data.intel,at):
		return null
	if not game.knowledge.restore(data.knowledge,at) or not game.book.restore(data.book,data.orders,at): return null
	if not game.radio.restore(data.radio,at,game.orders,game.book.duties.children): return null
	if not data.roles.get("tickets") is Dictionary: return null
	for key in data.roles.tickets:
		var ticket:int=data.roles.tickets[key]
		if not data.radio.originals.has(ticket): return null
		var receipt:Dictionary=data.radio.originals[ticket]
		var who:String=receipt.notice.who
		if not game.intel.memory.has_notice(who,key,receipt.notice.arrived): return null
	if not game.roles.restore(data.roles,at):
		return null
	return game
