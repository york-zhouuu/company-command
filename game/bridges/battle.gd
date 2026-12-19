extends RefCounted
const Field = preload("res://bridges/field.gd")
const Session = preload("res://core/session.gd")
const Engagement = preload("res://bridges/engagement.gd")
const Contact = preload("res://bridges/contact.gd")
const Radio=preload("res://bridges/radio.gd")
const Roles=preload("res://bridges/roles.gd")
const DELAY = Radio.DELAY
const FORMAT = "bridges/2"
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
	ids = initial.keys()
	session = Session.new(parts,initial,battle)
	intel = Contact.new(parts,session,ids,focus,config.get("walls",Field.WALLS))
	radio = Radio.new(config.get("links",{}))
	roles = Roles.new(parts,session.run,intel,radio,config,ids)
	if saved_options==null:
		radio.telemetry(initial,0,[],[])
		roles.brief()
		roles.apply_ready(initial,0)

func pump(instance: String, wall: int) -> void:
	session.advance(instance,wall,_step,Field.END)

func dispatch(lane: int, limit := "") -> bool:
	if session.phase!="running" or lane not in [0,1]:
		return false
	if not orders.is_empty() and orders.back().lane==lane and orders.back().limit==limit:
		return false
	var plan: Dictionary=config.get("plan",{})
	var version: int=plan.version if plan.get("lane")==lane and orders.is_empty() else 0
	var text: String=("启动预案 · " if version else "增援")+Field.NAME[lane]
	var order := {"at":session.clock.now,"version":orders.size()+1,"lane":lane,"plan":version,
		"limit":limit,"text":text if limit.is_empty() else text+" · "+limit}
	orders.append(order)
	radio.dispatch(order)
	return true

func _step(start: int, finish: int) -> void:
	roles.decisions.resume_work(start)
	var cursor:=start
	while cursor<finish:
		var tick:=cursor-cursor%Field.STEP+Field.STEP
		var at: int=roles.decisions.next_due(radio.next_due(tick))
		if at>finish: break
		session.world.advance(session.run,at)
		var rows := Field.rows(session.world,ids)
		for item in radio.receive(at):
			if rows[item.who].hp>0:
				roles.receive(item,at)
		roles.apply_ready(rows,at)
		if at==tick:
			_tick(at,rows)
		cursor=at

func _tick(at: int, before: Dictionary) -> void:
	var w=session.world
	var changes := Engagement.maneuver(before,roles.destinations)
	if not changes.is_empty():
		if w.commit(session.run,at,"advance/%d"%at,"move",changes)!="applied":
			changes = {}
	var rows := Field.rows(w,ids)
	intel.scan(rows,at,_last)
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
	for loss in result.losses:
		intel.injury(loss,at)
	var crossed := []
	for id in changes:
		if id not in Field.BLUE and rows[id].p.x<=Field.LINE:
			crossed.append(rows[id].lane)
	radio.telemetry(Field.rows(w,Field.BLUE),at,result.losses,crossed,result.shots)

func situation(at: int) -> Dictionary:
	at=clampi(at,0,session.clock.now)
	var view: Dictionary=radio.situation(at)
	view.watch=intel.watch
	view.orders=orders.filter(func(o):return o.at<=at).duplicate(true)
	return view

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
	return view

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
		entries.append({"id":id,"receipts":receipts.duplicate(true),"handled":handled,"seen":seen.size(),"down":seen.values().count("down"),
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
		"radio":radio.save(),"roles":roles.save()}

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
	if not data.has_all(["battle","clock","world","intel","orders","radio","roles","config","commits"]):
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
	for i in data.orders.size():
		var o: Dictionary=data.orders[i]
		if o.get("version")!=i+1 or o.get("at",at+1)>at: return null
	game.orders = data.orders.duplicate(true)
	if not game.radio.restore(data.radio,at,game.orders) or not game.roles.restore(data.roles,at):
		return null
	return game
