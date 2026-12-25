extends RefCounted
## H2 owns the mechanism. E3 supplies one dated use, never a pose.
const Mechanism = preload("../resources/interaction_rules.gd")
var models := {}
var installations := {}
var power: Callable
var _claims := {}
var _world
var _epsilon: float
var _running := false

func configure(world, rules: Dictionary, electricity: Callable, tolerance: float) -> void:
	_world = world
	models = rules
	power = electricity
	_epsilon = tolerance

func register(id: String, member: Dictionary) -> void:
	var joint: Dictionary = member.get("hinge",{})
	if joint.has("model"): installations[id] = joint.duplicate(true)

func regions() -> Dictionary:
	var result := {}
	for id in installations:
		var h: Dictionary = installations[id]
		var definition: Dictionary = models[h.model]
		if definition.has("sensor"): result[id] = {"frame":h.rest,"box":definition.sensor}
	return result

# A restored motor belongs to its installed joint. A detached body has
# independent air motion and cannot simultaneously follow a powered chord.
func origins(live: Dictionary, air: Dictionary, cut: Dictionary) -> bool:
	var parts := {}
	for id in installations:
		var h: Dictionary = installations[id]
		for subject in [id,h.host]:
			if not parts.has(subject): parts[subject] = _world.row_at(subject,cut).get("structure",{})
	for id in live:
		if not installations.has(id) or air.has(id) or not intact(parts[id],parts): return false
		var original: Dictionary = installations[id]
		var p: Dictionary = parts[id]
		for key in original:
			if key not in ["fraction","locked"] and p.hinge.get(key)!=original[key]: return false
		var state: Dictionary = live[id]
		for sibling in original.members:
			if intact(parts.get(sibling,{}),parts) and live.get(sibling,{}).get("control")!=state.get("control"): return false
		if not state.has("leg"): continue
		var leg: Dictionary = state.leg
		if leg.start>cut.at or leg.end<=cut.at or leg.span!=_step(original): return false
		if leg.end-leg.start!=maxi(1,ceili(absf(leg.target-leg.initial)*models[original.model].stroke_us)): return false
		@warning_ignore("integer_division")
		var next_edge: int = leg.start+((cut.at-leg.start)/leg.span+1)*leg.span
		if leg.due!=mini(leg.end,next_edge): return false
		if not is_equal_approx(p.hinge.fraction,_fraction(leg,cut.at)): return false
		if leg.start<cut.at and not p.frame.is_equal_approx(pose(id,leg,cut.at)): return false
	return true

func motor_loads(live: Dictionary) -> Dictionary:
	var loads := {}
	for id in live:
		var state: Dictionary = live[id]
		var h: Dictionary = installations[id]
		if h.supply.is_empty() or not state.has("leg") or state.leg.reason=="loss": continue
		var rating: Dictionary = models[h.model].power
		loads.get_or_add(h.supply,{})[id] = {"host":h.feed_host,"function":rating.function,"rate":rating.per_second}
	return loads

func activate() -> void:
	_running = true

func issue(cut: Dictionary, request: Dictionary, live: Dictionary) -> Dictionary:
	if not _running or _world.cursor()!=cut: return {}
	if request.has("discard"):
		_claims.erase(request.discard)
		return {}
	var id: String = request.part
	var h: Dictionary = installations.get(id,{})
	if h.is_empty(): return {}
	var actual: Dictionary = _world.row_at(id,cut).get("structure",{})
	if request.phase=="stop": actual = {"hinge":h}
	elif not actual.has("hinge") or actual.get("moving",false) or actual.get("loose",false) or actual.pieces.is_empty(): return {}
	var joint: Dictionary = actual.hinge
	var rule: Dictionary = models[h.model]
	var method: Dictionary = rule.methods.get(request.method,{})
	if method.is_empty() or request.version!=h.version or request.local<0 or request.local>=method.steps.size(): return {}
	var stage: Dictionary = method.steps[request.local]
	if request.face!=stage.face or request.group!=[h.drive,"drive"] or request.lease<=0 or request.actor not in request.team: return {}
	var active: Dictionary = live.get(id,{})
	var holder: Dictionary = active.get("control",{})
	var answer := {"status":"ok","fraction":joint.fraction,"held":holder.get("work")==request.work and holder.get("lease")==request.lease,
		"blocked":active.has("blocked"),"locked":joint.locked,"due":active.get("leg",{}).get("end",-1)}
	if request.phase=="preview":
		if stage.op in ["open","press","close"]:
			var proposed := {}
			_start(proposed,joint,cut.at,stage.get("target",0.0 if stage.op=="close" else 1.0),"preview")
			if proposed.has("leg"):
				answer.motion = proposed.leg
				answer.pose = pose(id,proposed.leg,proposed.leg.due)
		return answer
	if request.phase not in ["start","finish","stop","exchange"] or request.until<cut.at: return {}
	if request.phase=="start":
		if not holder.is_empty(): return {}
	elif request.phase=="exchange":
		if holder.get("lease")!=request.previous or holder.get("work")!=request.work: return {}
	elif request.phase=="stop" and not answer.held:
		for member in h.members:
			var linked: Dictionary = live.get(member,{}).get("control",{})
			if linked.get("work")==request.work and linked.lease==request.lease:
				holder = linked
				break
		if holder.get("work")!=request.work or holder.lease!=request.lease: return {}
	elif not answer.held: return {}
	if request.phase!="start":
		for name in ["part","method","version","local","face","group"]:
			if holder.get(name)!=request[name]: return {}
		if request.phase!="exchange" and (holder.actor!=request.actor or holder.team!=request.team): return {}
		if request.phase=="finish" and cut.at<holder.get("since",holder.cut.at)+stage.duration: return {}
	for token in _claims.keys():
		if _claims[token].cut!=cut: _claims.erase(token)
	var token: String = preload("../runtime/vault.gd").identity()
	var action := request.duplicate(true)
	action.cut = cut.duplicate()
	var completed: int = request.get("completed",0)
	if completed<0 or completed>stage.duration or (completed>0 and not stage.get("resumable",false)): return {}
	action.since = holder.get("since",cut.at) if request.phase=="exchange" else cut.at-completed
	action.op = stage.op
	action.target = stage.get("target",0.0 if stage.op=="close" else 1.0)
	_claims[token] = action
	answer.control = token
	return answer

func valid(packet: Dictionary, key: String, actor: String, cut: Dictionary) -> bool:
	if packet.action.size()!=1: return false
	var ref: Dictionary = _claims.get(packet.action.control,{})
	return ref.get("cut")==cut and ref.key==key and ref.part==packet.target and ref.actor==actor

func _step(h: Dictionary) -> int:
	var rule: Dictionary = models[h.model]
	if rule.motion!="rotate": return rule.stroke_us
	var r: float = rule.pivot.length()
	if r<=_epsilon: return maxi(1,rule.stroke_us/4)
	var angle := minf(PI*0.5,2.0*acos(clampf(1.0-_epsilon*0.25/r,-1,1)))
	return maxi(1,floori(angle*rule.stroke_us/absf(rule.angle)))

func _start(record: Dictionary, h: Dictionary, at: int, target: float, reason: String) -> void:
	if record.get("leg",{}).get("target")==target: return
	record.erase("leg")
	if h.fraction==target: return
	var time := maxi(1,ceili(absf(target-h.fraction)*models[h.model].stroke_us))
	var span := _step(h)
	record.leg = {"start":at,"end":at+time,"initial":h.fraction,"target":target,"reason":reason,
		"span":span,"due":at+mini(span,time)}

func next(record: Dictionary) -> int:
	var at: int = record.get("leg",{}).get("due",-1)
	for name in ["return_at","reconsider","sensing_until","power_edge"]:
		if record.has(name): at = record[name] if at<0 else mini(at,record[name])
	if record.has("control"):
		var until: int = record.control.until
		at = until if at<0 else mini(at,until)
	return at

static func _fraction(leg: Dictionary, at: int) -> float:
	return lerpf(leg.initial,leg.target,clampf(float(at-leg.start)/(leg.end-leg.start),0,1))

# Evaluate both ends on the original chord, including after unrelated cuts.
func pose(id: String, leg: Dictionary, at: int) -> Transform3D:
	var h: Dictionary = installations[id]
	var rule: Dictionary = models[h.model]
	var left: int = leg.start+maxi(0,((at-leg.start)/leg.span))*leg.span
	var right := mini(left+leg.span,leg.end)
	var a: Transform3D = h.rest*Mechanism.pose(rule,_fraction(leg,left))
	if at==left or left==right: return a
	var b: Transform3D = h.rest*Mechanism.pose(rule,_fraction(leg,right))
	return a.interpolate_with(b,float(at-left)/(right-left))

func extend(flight: Dictionary, live: Dictionary) -> Dictionary:
	if flight.at<=flight.start: return flight
	for id in live:
		if not live[id].has("leg"): continue
		var leg: Dictionary = live[id].leg
		var a := pose(id,leg,flight.start)
		var b := pose(id,leg,flight.at)
		flight.paths[id] = [{"at":flight.start,"point":a.origin,"basis":a.basis},{"at":flight.at,"point":b.origin,"basis":b.basis}]
	return flight

func reach(parts: Dictionary, records: Dictionary, flight: Dictionary, proof: Dictionary, out) -> void:
	var stopped := {}
	for hit in proof.get("contacts",[]):
		for member in [hit.a,hit.b]:
			if records.get(member,{}).has("leg"):
				for id in installations[member].members: stopped[id] = true
	for id in records:
		if not parts.has(id) or not flight.paths.has(id) or not records[id].has("leg"): continue
		var state: Dictionary = records[id]
		var leg: Dictionary = state.leg
		var reached: int = maxi(flight.start,flight.at-1) if stopped.has(id) else flight.at
		var part: Dictionary = parts[id]
		part.frame = pose(id,leg,reached)
		part.hinge.fraction = _fraction(leg,reached)
		var curve: Array = flight.paths[id]
		var last: Dictionary = curve.back()
		if reached>flight.start and reached<flight.at: curve.insert(curve.size()-1,{"at":reached,"point":part.frame.origin,"basis":part.frame.basis})
		last.point = part.frame.origin
		last.basis = part.frame.basis
		out.result.record.get_or_add("travel",{})[id] = {"from":flight.start,"to":reached,"fraction":part.hinge.fraction,
			"leg":leg.duplicate(),"control":state.get("control",{}),"stopped":stopped.has(id)}
		if stopped.has(id):
			state.blocked = true
			state.erase("leg")
		elif reached==leg.end: state.erase("leg")
		elif reached==leg.due: leg.due = mini(leg.end,leg.due+leg.span)

func intact(p: Dictionary, parts: Dictionary) -> bool:
	if not p.has("hinge") or p.get("moving",false) or p.get("loose",false) or p.get("inactive",false): return false
	var h: Dictionary = p.hinge
	var frame: Dictionary = parts.get(h.host,{})
	return not frame.is_empty() and not frame.get("moving",false) and not frame.get("loose",false) and frame.pieces.any(func(piece):return piece.box.intersects(h.mount)) and p.pieces.any(func(piece):return piece.box.intersects(h.attachment))

func _apply(state: Dictionary, h: Dictionary, cmd: Dictionary, at: int) -> void:
	if cmd.phase in ["finish","stop"]:
		if cmd.phase=="finish":
			if cmd.op=="lock": h.locked = true
			if cmd.op=="unlock": h.locked = false
		state.erase("control")
		if state.get("leg",{}).get("reason")=="hand": state.erase("leg")
		return
	state.control = cmd.duplicate(true)
	state.erase("return_at")
	state.erase("blocked")
	if cmd.op in ["open","close","press"]:
		_start(state,h,at,cmd.target,"button" if cmd.op=="press" else "hand")
	elif cmd.op=="hold": state.erase("leg")

func _automatic(state: Dictionary, h: Dictionary, at: int, sensed: bool, powered: bool) -> void:
	var rule: Dictionary = models[h.model]
	state.erase("reconsider")
	var change: bool = state.get("sensed",false)!=sensed or state.get("powered",true)!=powered
	var previous: bool = state.get("sensed",false)
	state.erase("sensing_until")
	if h.members.any(func(k):return models[installations[k].model].has("sensor")):
		state.sensed = sensed
		if not sensed or not powered:
			state.erase("entered")
			if previous and not sensed and rule.return_us>=0 and not state.has("control") and (state.has("leg") or h.fraction>0):
				state.return_at = at+rule.return_us
		else:
			var settle: int = state.get_or_add("entered",at)+rule.get("dwell_us",0)
			if settle>at: state.sensing_until = settle
	if rule.has("power"): state.powered = powered
	if change: state.erase("blocked")
	if h.locked:
		state.erase("leg")
		state.erase("return_at")
		return
	if not powered:
		state.erase("return_at")
		if state.get("leg",{}).get("reason")!="loss": state.erase("leg")
		if rule.power.loss!="stop" and not state.has("blocked"): _start(state,h,at,1.0 if rule.power.loss=="open" else 0.0,"loss")
		return
	if state.has("control") or state.has("blocked"):
		state.erase("return_at")
		return
	if sensed and not state.has("sensing_until"):
		state.erase("return_at")
		_start(state,h,at,1.0,"sensor")
	elif state.has("return_at") or (not state.has("leg") and h.fraction>0.0 and rule.get("return_us",-1)>=0):
		var due: int = state.get_or_add("return_at",at+rule.return_us)
		if at>=due:
			state.erase("return_at")
			_start(state,h,at,0.0,"return")

func _contact_remains(parts: Dictionary, h: Dictionary, cmd: Dictionary) -> bool:
	var face: Dictionary = h.controls[cmd.face]
	var member: Dictionary = parts.get(h.host if face.get("fixed",false) else cmd.part,{})
	return member.get("pieces",[]).any(func(piece):return piece.box.intersects(face.box) and (not cmd.has("patch") or piece.box.grow(_epsilon).has_point(cmd.patch)))

func resolve(parts: Dictionary, packets: Array, state: Dictionary, cut: Dictionary, sensors: Dictionary, out) -> void:
	var live: Dictionary = state.drives
	if not _running: return
	var controls := {}
	var sources := {}
	var feeds := {}
	var available := {}
	var power_edges := {}
	var at: int = cut.at
	for packet in packets:
		if not packet.action.has("control"): continue
		var cmd: Dictionary = _claims[packet.action.control]
		var group: String = installations[cmd.part].drive
		sources.get_or_add(group,[]).append(packet.source.event)
		controls[group] = {"source":packet.source.event,"action":cmd,"id":packet.id}
	for id in installations:
		if not parts.has(id): continue
		var h: Dictionary = installations[id]
		if not h.supply.is_empty():
			var rated: Dictionary = models[h.model].power
			var access: Dictionary = power.call("available",cut,{"id":h.supply,"host":h.feed_host,"source":id,"rule":rated})
			available[id] = access.get("active",false)
			if access.get("until",-1)>at: power_edges[id] = access.until
			feeds.get_or_add(h.supply,{})[id] = {"host":h.feed_host,"rate":rated.per_second,"function":rated.function,"enabled":false}
	var rejected := {}
	for group in controls:
		var change: Dictionary = controls[group]
		var cmd: Dictionary = change.action
		for id in installations[cmd.part].members:
			var part: Dictionary = parts.get(id,{})
			var record: Dictionary = live.get(id,{})
			var op: String = cmd.op
			if cmd.phase=="stop":
				var held: Dictionary = record.get("control",{})
				if not held.is_empty() and (held.work!=cmd.work or held.lease!=cmd.lease): rejected[group] = "changed_holder"
				continue
			if sources[group].size()!=1 or not intact(part,parts): rejected[group] = "detached"
			elif id==cmd.part and cmd.phase not in ["finish","stop"] and not _contact_remains(parts,part.hinge,cmd): rejected[group] = "lost_face"
			elif cmd.phase=="start" and (record.has("control") or (op in ["open","press"] and part.hinge.locked) or (op=="lock" and part.hinge.fraction>0)): rejected[group] = "blocked"
			elif cmd.phase=="finish" and op in ["open","close"] and part.hinge.fraction!=cmd.target: rejected[group] = "stopped"
			elif cmd.phase=="start" and op in ["open","close","press"] and not available.get(id,true): rejected[group] = "unpowered"
		if rejected.has(group):
			for event in sources[group]: out.result.get_or_add("rejected",{})[event] = rejected[group]
		else:
			out.result.record.get_or_add("controls",{})[change.source] = cmd.duplicate(true)
			out.result.responses[change.source] = [{"id":change.id,"status":"applied"}]
	for id in installations:
		if not parts.has(id): continue
		var h: Dictionary = installations[id]
		var group: String = h.drive
		if not intact(parts[id],parts):
			live.erase(id)
			continue
		h = parts[id].hinge
		var record: Dictionary = live.get_or_add(id,{})
		if controls.has(group) and not rejected.has(group): _apply(record,h,controls[group].action,at)
		if record.has("control") and (record.control.until<=at or record.control.team.any(func(actor):return not _world.row_at(actor,cut).get("present",false))):
			record.erase("control")
			if record.get("leg",{}).get("reason")=="hand": record.erase("leg")
		var sense: bool = h.members.any(func(m):return sensors.get(m,false))
		var powered: bool = h.members.all(func(m):return available.get(m,true))
		if record.has("control") and not _contact_remains(parts,installations[record.control.part],record.control):
			record.erase("control")
			if record.get("leg",{}).get("reason")=="hand": record.erase("leg")
		_automatic(record,h,at,sense,powered)
		record.erase("power_edge")
		if not h.supply.is_empty() and record.has("leg") and record.leg.reason!="loss":
			feeds[h.supply][id].enabled = true
			if power_edges.has(id): record.power_edge = power_edges[id]
		if record.is_empty(): live.erase(id)
	out.result.feeds = feeds
	out.result.record.drives = live.duplicate(true)

func clear() -> void:
	_claims.clear()

