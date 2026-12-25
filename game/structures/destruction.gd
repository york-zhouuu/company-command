extends RefCounted
## A candidate only lives inside the E2 publication that requested it.
## The live state contains clocks and work, never an alternative world.
const Stability = preload("stability.gd")
const Dynamics = preload("dynamics.gd")
const Fracture = preload("fracture.gd")
const Thermal = preload("thermal.gd")
const Frame = preload("frame.gd")
const Outcome = preload("consequences.gd")
const Solid = preload("solids.gd")
var _kit
var _permit
var _fixed = {}
var _originals := {}
var drive = preload("drive.gd").new()
var _work = {"drives":{},"at":0,"heat":{},"rates":{},"since":{},"air":{},"loads":{},"held":{},"revision":0,"last":[]}
var _initial = {}
var occupied_domain := false
var _world
var _generation = 0
var _closed = false
var _deadline = -1
var _deadlines := {}

# P6 returns only the patches resolved at observation, never the whole component.
func surface(grant: Dictionary) -> Dictionary:
	var basis := {"run":_world.cursor().run,"seq":grant.seq,"at":grant.at}
	if not _world.valid_point(basis): return {}
	var row: Dictionary = _world.row_at(grant.entity,basis)
	if not row.has("structure") or row.geometry.version!=grant.version: return {}
	return {"samples":grant.samples.duplicate(),"error":grant.error,"at":grant.at}

func install(world, sites, catalog, _restoring: bool, rules: Dictionary, electricity: Callable) -> String:
	_kit = sites.kit
	_world = world
	_permit = sites.permit
	var root: Dictionary = sites.origin
	_fixed = root.loads
	_originals = root.origins
	_generation = sites.revision
	_work.revision = _generation
	if root.revision!=_kit.revision:
		return "incompatible_materials"
	occupied_domain = not root.origins.is_empty()
	if not occupied_domain:
		drive.configure(world,rules,electricity,0.0)
		world.register_physics(self,catalog,0.0)
		return ""
	drive.configure(world,rules,electricity,_kit.data.precision)
	for id in root.origins:
		var adopted = world.row_at(id,world.cursor())
		if not adopted.get("structure",{}).get("pieces") is Array or adopted.structure.source!=id:
			return "missing_adopted_structure/"+id
		if not root.graph.nodes.has(id):
			return "missing_initial_support/"+id
		drive.register(id,root.origins[id])
		_initial[id] = true
	world.register_physics(self,catalog,_kit.data.precision)
	return ""

# Old opening keys retain the exact local AABB. Transforming the world
# bounding box backwards would enlarge rotated openings. Bind the original
# coordinates to the frozen profile before using the area's identifier.
func original_opening(gate: Dictionary) -> Dictionary:
	var member: Dictionary = _originals.get(gate.get("leaf"),{})
	if member.is_empty() or not gate.get("key","").begins_with('["opening",'): return {}
	var address = JSON.parse_string(gate.key)
	if not address is Array or address.size()!=3 or address[1]!=gate.leaf or not address[2] is String: return {}
	var area = bytes_to_var(address[2].hex_decode())
	if not area is AABB or not area.has_volume() or var_to_bytes(area).hex_encode()!=address[2]: return {}
	var box: AABB = member.frame*area
	if not box.is_equal_approx(gate.region): return {}
	return {"axis":_kit.data.members[member.profile].axis,"local":area,"frame":member.frame}

func material_step() -> float:
	return _kit.data.cell

func heating_change(coverage: Dictionary) -> Dictionary:
	return Thermal.changes(_work.heat,coverage)

func operation(cut: Dictionary, request: Dictionary) -> Dictionary:
	if _closed: return {}
	return drive.issue(cut,request,_work.drives)

func accepts(action: Dictionary) -> bool:
	if action.has("heating"): return action.heating is Dictionary
	return Fracture.accepts(action)

func time() -> int:
	return _world.cursor().at

func changed_sensors(sensed: Dictionary, seeds: Dictionary) -> void:
	for id in drive.regions():
		var record: Dictionary = _work.drives.get(id,{})
		var group: Array = drive.installations[id].members
		if record.get("sensed",false)!=group.any(func(k):return sensed.has(k)): seeds[id] = true

func reconsider(patch: Dictionary) -> void:
	for id in drive.installations:
		var h: Dictionary = drive.installations[id]
		var supply: Dictionary = patch.get(h.supply,{})
		if ["placement","functions","stock","present","service"].any(func(k):return supply.has(k)): _initial[id] = true
		var team: Array = _work.drives.get(id,{}).get("control",{}).get("team",[])
		if team.any(func(actor):return patch.get(actor,{}).keys().any(func(k):return k in ["body_limits","stress_limits","present"])): _initial[id] = true

func due(at: int) -> bool:
	return not _initial.is_empty() or (at>_work.at and (not _work.air.is_empty() or _work.drives.values().any(func(s):return s.has("leg")))) or (_deadline>=0 and at>=_deadline)

func affected(at: int) -> Dictionary:
	var selected = _initial.duplicate()
	if _deadline >= 0 and at >= _deadline:
		for id in _deadlines:
			if at >= _deadlines[id]:
				selected[id] = true
	return selected

func support_candidates(changed: Dictionary) -> Dictionary:
	var selected := {}
	for id in _work.held:
		for surface in _work.held[id]:
			if changed.has(surface):
				selected[id] = true
	return selected

func affected_root(id: String) -> bool:
	return _work.loads.has(id)

# A stationary body's measured supports stay valid until its pose changes.
# G3 still computes the current mass of the entire attachment tree.
func contacts(id: String) -> Dictionary:
	var prior: Dictionary = _work.loads.get(id,{})
	if prior.is_empty():
		return {}
	return {"shares":prior.shares.duplicate(),"footprint":prior.footprint.duplicate(true)}

func include_loads(now: Dictionary, seeds: Dictionary, changed: Dictionary, sampled: Dictionary) -> void:
	for id in now.keys()+_work.loads.keys():
		var old: Dictionary = _work.loads.get(id,{})
		var current: Dictionary = now.get(id,{})
		if old.get("mass") == current.get("mass") and old.get("shares") == current.get("shares"):
			# A new footprint on the same supports is needed for later
			# fracture, but does not start a new wear interval.
			if changed.has(id) or old.get("members") != current.get("members"):
				for key in current.get("shares",{}):
					sampled[key] = true
			continue
		for row in [current,old]:
			for key in row.get("shares",{}):
				seeds[key] = true

func forecast(cut: Dictionary, through: int) -> Dictionary:
	var stop = mini(through,_deadline) if _deadline>=0 else through
	for leg in _work.air.values():
		stop = mini(stop,leg.due)
	return drive.extend(Dynamics.predict(_work.air,cut.at,stop),_work.drives)

# The same legs used by travel, restricted to the caller's common cut.
func moving_members(cut: Dictionary, through: int) -> Dictionary:
	if through<cut.at or _work.at>cut.at: return {"error":"stale_structure_motion"}
	var segment := forecast(cut,through)
	if segment.at<cut.at: return {"error":"overdue_structure_motion"}
	return {"at":segment.at,"paths":segment.get("paths",{}),"revision":_work.revision}

func travel(at: int) -> Dictionary:
	return drive.extend(Dynamics.predict(_work.air,_work.at,at),_work.drives)

# Use the load paths before cutting. An opening can need other fragments of
# the same source for its projection without sharing any of their wear.
func _age(parts: Dictionary, affected_ids: Dictionary, at: int, out, loads: Dictionary) -> void:
	if affected_ids.is_empty() or not parts.keys().any(func(id): return _work.rates.has(id) or _work.heat.has(id)):
		return
	var links := {}
	for joint in Frame.connections(parts,_kit.data).joints:
		links.get_or_add(joint.a,[]).append(joint.b)
		links.get_or_add(joint.b,[]).append(joint.a)
	for load in _work.loads.values()+loads.values():
		var supports: Array = load.shares.keys()
		if supports.size() < 2 or not parts.has(supports.front()):
			continue
		for other in supports.slice(1):
			links.get_or_add(supports.front(),[]).append(other)
			links.get_or_add(other,[]).append(supports.front())
	var queue := affected_ids.keys()
	while not queue.is_empty():
		for other in links.get(queue.pop_back(),[]):
			if not affected_ids.has(other):
				affected_ids[other] = true
				queue.append(other)
	for id in _work.rates:
		if not affected_ids.has(id) or not parts.has(id):
			continue
		var elapsed: int = at - _work.since[id]
		if elapsed<=0:
			continue
		var p = parts[id]
		var rate = _work.rates[id]
		var left = ceili((1-p.wear)*Dynamics.US/rate)
		p.wear = 1.0 if elapsed>=left else minf(1.0,p.wear+elapsed*rate/Dynamics.US)
		if p.wear>=1.0:
			Dynamics.release(p,Vector3.ZERO)
			out.stimulus(p,"break",p.frame*Solid.extent(p.pieces).get_center(),at)

func _cut(inputs: Array, parts: Dictionary, incident: Dictionary, cutter, out, affected_ids: Dictionary, loads: Dictionary, heat: Dictionary) -> String:
	var at: int = out.result.record.at
	var updates := {}
	var requests = incident.impacts.duplicate(true)
	var impulses = {}
	for packet in inputs:
		if not parts.has(packet.target):
			return "missing_contact"
		out.result.record.sources.append(packet.source)
		if packet.action.has("control"): continue
		if packet.action.has("heating"):
			updates[packet.target] = packet.action.heating
			if heat.has(packet.target) and heat[packet.target].get("since",at)<at:
				affected_ids[packet.target] = true
			continue
		if packet.action.has("impulse"):
			var piece = parts[packet.target]
			var local: Vector3 = piece.frame.affine_inverse()*packet.action.point
			if not piece.get("loose",false) or not piece.pieces.any(func(p): return p.box.grow(_kit.data.precision).has_point(local)):
				out.result.responses.get_or_add(packet.source.event,[]).append({"id":packet.id,"status":"not_displaced"})
				continue
			impulses[packet.target] = impulses.get(packet.target,Vector3.ZERO)+packet.action.impulse
			out.result.responses.get_or_add(packet.source.event,[]).append({"id":packet.id,"status":"contact"})
		else:
			requests.get_or_add(packet.target,[]).append(packet)
	# Resolve the old connected load path before considering new support.
	# A material change, including one below a whole step, may remove it.
	var samples := {}
	for id in requests:
		var prepared: Dictionary = cutter.prepare(parts[id],requests[id])
		if prepared.has("error"): return prepared.error
		samples[id] = prepared.samples
		if prepared.touched: affected_ids[id] = true
	affected_ids.merge(incident.contacts)
	for id in impulses: affected_ids[id] = true
	_age(parts,affected_ids,at,out,loads)
	var pools := {}
	for id in heat.keys():
		if not parts.has(id) or not affected_ids.has(id) or heat[id].has("ended"): continue
		var accrued := Thermal.accrue(parts[id],heat[id],at,_kit.data,cutter.original)
		if accrued.has("error"): return accrued.error
		if accrued.pool.is_empty(): continue
		pools[id] = accrued.pool
		out.result.record.get_or_add("thermal",{})[id] = accrued.record
		requests.get_or_add(id,[])
		heat.erase(id)
	for id in updates:
		if updates[id].is_empty():
			heat.erase(id)
		else:
			var segment := {"since":at,"lines":updates[id]}
			if Thermal.deadline(parts[id],segment,_kit.data)<=at: return "invalid_material_segment"
			heat[id] = segment
	var cuts := {}
	for id in requests:
		var p = parts[id]
		var cut = cutter.apply(p,requests[id],samples.get(id,{}),pools.get(id,{}))
		if cut.has("error"):
			return cut.error
		for key in cut.receipts:
			var receipt = cut.receipts[key]
			out.result.record.intervals[key] = receipt
			if receipt.source.has("event"):
				out.result.responses.get_or_add(receipt.source.event,[]).append({"id":key,
					"remaining":receipt.remaining,"exit":receipt.get("exit"),"spent":receipt.spent,"lost":receipt.lost,
					"reached":receipt.get("reached")})
		if cut.changed:
			cuts[id] = cut
			affected_ids[id] = true
	for id in impulses:
		var p = parts[id]
		var mass = Frame.describe(p,_kit.data).mass
		Dynamics.release(p,p.get("velocity",Vector3.ZERO)+impulses[id]/mass)
	for id in cuts:
		# The next face, including each detached island, must earn its
		# own coverage from the new geometry at this same instant.
		if heat.get(id,{}).has("lines"): heat.erase(id)
		var p = parts[id]
		var cut = cuts[id]
		out.result.record.removed_mass[id] = cut.lost_mass
		var islands = cutter.split(p,cut.pieces,out.stamp)
		if not islands.has(id):
			p.pieces = []
			p.inactive = true
			p.moving = false
			p.erase("resting")
		parts.merge(islands,true)
		out.stimulus(p,"cut",cut.locations.front(),out.result.record.at)
	return ""

func evaluate(cut: Dictionary, rows: Dictionary, packets: Array, contacts: Array, fresh: Dictionary, flight: Dictionary, proof: Dictionary, origins: Array, releases: Dictionary, departed: Dictionary, affected_ids: Dictionary, sensors: Dictionary) -> Dictionary:
	if _closed or cut!=_world.cursor() or rows.is_empty():
		return {"error":"obsolete_structure"}
	var out = Outcome.new(_kit,rows,cut,_generation)
	var parts = {}
	var sources = {}
	for id in rows:
		var p = rows[id].structure
		if p.has("pieces"):
			parts[id] = p.duplicate(true)
			sources[p.source] = true
	if parts.is_empty():
		return {"error":"unbound_structure"}
	for key in releases:
		for support in releases[key]:
			parts[key].resting.erase(support)
	var query = _permit.call(cut,sources.keys())
	var solver = Stability.new(_kit.data,_fixed)
	var cutter = Fracture.new(_kit,query)
	var next = _work.duplicate(true)
	drive.reach(parts,next.drives,flight,proof,out)
	for id in flight.paths:
		if drive.installations.has(id): affected_ids[id] = true
	var incident = Dynamics.apply_flight(parts,flight,proof,_kit.data)
	for key in incident.signals:
		var p = parts[key]
		out.stimulus(p,incident.signals[key],p.frame*Solid.extent(p.pieces).get_center(),cut.at)
	for id in incident.strikes:
		for hit in incident.strikes[id]:
			out.lost(id,hit.kind,"impact",hit)
	var loads: Dictionary = contacts.front().loads
	var issue = _cut(packets,parts,incident,cutter,out,affected_ids,loads,next.heat)
	if issue!="":
		return {"error":issue}
	var previous = {}
	var arrivals = {}
	for root in loads:
		var load = solver.contact(loads[root],parts)
		if load.is_empty():
			out.lost(root,loads[root].kind,"lost_support",{"from":_work.at,"to":cut.at})
		elif fresh.has(root) or not _work.loads.has(root):
			arrivals[root] = load
		else:
			previous[root] = load
	# Independent loss precedes new acquisition. Only real contact may
	# add a load. The resulting fracture survives a failed acquisition.
	var stage = solver.settle(parts,previous)
	if stage.has("error"):
		return stage
	var broken = stage.drops.duplicate()
	var combined = stage.loads.duplicate()
	for root in arrivals:
		var landed = solver.contact(arrivals[root],parts)
		if landed.is_empty():
			out.lost(root,arrivals[root].kind,"acquisition_lost",{"supports":arrivals[root].shares.keys()})
		else:
			combined[root] = landed
	var final = solver.settle(parts,combined)
	if final.has("error"):
		return final
	broken.merge(final.drops)
	# The first landing can fracture a support even if the transfer fails.
	# Redistribute the retained loads on those same, already broken parts.
	# No second impact, aging interval or elapsed time is introduced.
	var landings := []
	for index in range(1,contacts.size()):
		landings.append({"loads":loads,"applied":combined,"failures":final.drops.keys()})
		for root in loads:
			if not final.loads.has(root) and not out.result.interrupt.has(root):
				out.lost(root,loads[root].kind,"support_failed",{"contact":loads[root].footprint})
		loads = contacts[index].loads
		combined = {}
		for root in loads:
			var retained := solver.contact(loads[root],parts)
			if not retained.is_empty(): combined[root] = retained
		final = solver.settle(parts,combined)
		if final.has("error"): return final
		broken.merge(final.drops)
	if not landings.is_empty(): out.result.record.landings = landings
	for root in loads:
		if not parts.has(root):
			continue
		var host = parts[root]
		for child in loads[root].members:
			var mount = loads[root].get("mounts",{}).get(child)
			if not host.get("moving",false) and host.pieces.any(func(p):return mount==null or p.box.grow(0.000001).has_point(mount)): continue
			out.lost(child,"device","mount_lost",{"mount":root,"at":cut.at})
	for id in broken:
		var member = parts[id]
		if member.has("crushed_mass"):
			out.result.record.removed_mass[id] = member.crushed_mass
		out.stimulus(member,"break",member.frame*member.bounds.get_center(),cut.at)
	for root in loads:
		if not final.loads.has(root) and not out.result.interrupt.has(root):
			out.lost(root,loads[root].kind,"support_failed",{"contact":loads[root].footprint})
	for root in _work.loads:
		if loads.has(root) or root in departed or out.result.interrupt.has(root):
			continue
		var prior: Dictionary = _work.loads[root]
		if prior.shares.keys().any(func(k): return broken.has(k) or parts.get(k,{}).get('moving',false)) and _world.subject_present(root):
			out.lost(root,prior.kind,"support_failed",{"from":_work.at,"to":cut.at})
	out.result.record.measures = {"from":_work.at,"to":cut.at,"loads":loads,"applied":combined,
		"remaining":final.graph.balance.remaining,"allocation":final.graph.balance.allocation,
		"excess":final.graph.balance.excess,"failures":broken.keys(),"contributors":origins}
	var sampled := {}
	next.at = cut.at
	for id in parts:
		var part = parts[id]
		if part.pieces.is_empty() and next.heat.get(id,{}).has("lines"): next.heat.erase(id)
		next.held.erase(id)
		next.air.erase(id)
		if affected_ids.has(id) or not _work.rates.has(id):
			next.rates.erase(id)
			next.since.erase(id)
			if final.rates.has(id):
				next.rates[id] = final.rates[id]
				next.since[id] = cut.at
				if not _work.rates.has(id):
					out.stimulus(part,"strain",part.frame*Solid.extent(part.pieces).get_center(),cut.at)
		if part.get("moving",false):
			var prior: Dictionary = _work.air.get(id,{})
			var before: Dictionary = rows.get(id,{}).get("structure",{})
			var expected: Dictionary = flight.final.get(id,before)
			var ongoing: bool = not prior.is_empty() and cut.at < prior.due and not incident.contacts.has(id)
			var unchanged: bool = part.pieces == before.get("pieces") and part.get("pivot") == before.get("pivot")
			if ongoing and unchanged and part.frame == expected.get("frame") and part.velocity == expected.get("velocity"):
				next.air[id] = prior
				sampled[id] = true
			else:
				next.air[id] = Dynamics.interval(part,cut.at,_kit.data)
				if not incident.signals.has(id):
					out.stimulus(part,"travel",part.frame*Solid.extent(part.pieces).get_center(),cut.at)
		preload("pressure.gd").redistribute(id,part,_work.held.get(id,{}),next.held,cut.at,_kit.data,out)
	for root in next.loads.keys():
		if next.loads[root].shares.keys().any(func(k): return parts.has(k)):
			next.loads.erase(root)
	next.loads.merge(final.loads,true)
	Thermal.retire(_work.heat,next.heat,out.result.record)
	drive.resolve(parts,packets,next,cut,sensors,out)
	out.publish(parts,final.graph,query,sampled)
	out.result.next = next
	return out.result

func _valid_interval(id: String, leg, at: int) -> bool:
	return _matches_interval(_world.row_at(id,_world.cursor()).get("structure",{}),leg,at)

func _matches_interval(member: Dictionary, leg, at: int) -> bool:
	if not leg is Dictionary or not leg.get("start") is int or not leg.get("due") is int or leg.start > at or leg.due <= at:
		return false
	if not leg.get("frame") is Transform3D or not leg.get("velocity") is Vector3 or not leg.frame.is_finite() or not leg.velocity.is_finite():
		return false
	var p: Dictionary = member.duplicate()
	if not p.get("moving",false):
		return false
	var current: Dictionary = Dynamics.sample(leg,at) if leg.get("finish") is Transform3D and leg.get("speed") is Vector3 else {}
	if p.frame != current.get("frame") or p.velocity != current.get("velocity"):
		return false
	p.frame = leg.frame
	p.velocity = leg.velocity
	return Dynamics.interval(p,leg.start,_kit.data) == leg

func _bind() -> bool:
	_deadline = -1
	_deadlines.clear()
	for id in _work.drives:
		var edge: int = drive.next(_work.drives[id])
		if edge>=0:
			_deadlines[id] = edge
			_deadline = edge if _deadline<0 else mini(_deadline,edge)
	var involved: Dictionary = _work.heat.duplicate()
	involved.merge(_work.air)
	involved.merge(_work.rates)
	for id in involved:
		var row = _world.row_at(id,_world.cursor())
		if not row.get("present",false) or not row.has("structure"):
			return false
		var p = row.structure
		if _work.heat.has(id) and not (_work.heat[id] is Dictionary and _work.heat[id].has("ended")):
			var segment = _work.heat[id]
			if not segment is Dictionary: return false
			var heat_at := Thermal.deadline(p,segment,_kit.data)
			if heat_at<_work.at or heat_at<0 or segment.since<0 or segment.since>_work.at: return false
			_deadlines[id] = mini(_deadlines.get(id,heat_at),heat_at)
			_deadline = heat_at if _deadline<0 else mini(_deadline,heat_at)
		if _work.air.has(id):
			if not p.get("moving",false):
				return false
			if _work.air[id].due <= _work.at:
				return false
		if _work.rates.has(id):
			var rate = _work.rates[id]
			if not (rate is float or rate is int) or not is_finite(rate) or rate<=0 or not _work.since.get(id) is int or _work.since[id]<0 or _work.since[id]>_work.at:
				return false
			var due_at = _work.since[id]+maxi(1,ceili((1-p.wear)*Dynamics.US/rate))
			_deadlines[id] = mini(_deadlines.get(id,due_at),due_at)
			_deadline = due_at if _deadline<0 else mini(_deadline,due_at)
	return true

func adopt(candidate: Dictionary, reply: Dictionary) -> void:
	drive.clear()
	_work = candidate.next
	_work.last = reply.effect.duplicate()
	for id in candidate.record.get("thermal_ends",{}): _work.heat[id].proof = reply.effect.duplicate()
	_initial.clear()
	if not _bind():
		_world.stop("lost_confirmed_support")

# Inspect the member immediately before the actual physical commit.
# No cutting, support recomputation, or publication during recovery.
func heat_closed(cut: Dictionary,id: String,segment: Dictionary,record: Dictionary) -> bool:
	if not _world.valid_point(cut): return false
	var member: Dictionary = _world.row_at(id,cut).get("structure",{})
	if member.is_empty(): return false
	var original: Callable = _permit.call(cut,[member.source])
	if segment.since==cut.at:
		return record.is_empty() and not Thermal.material_cells(member,segment.lines,_kit.data,original).has("error")
	var charged := Thermal.accrue(member,segment,cut.at,_kit.data,original)
	return charged.has("record") and charged.record==record

func heat_settled(at: int) -> bool:
	for id in _work.heat:
		if _work.heat[id].has("ended") or _deadlines.get(id,-1)<=at: return false
		var cut: Dictionary = _world.cursor()
		var member: Dictionary = _world.row_at(id,cut).get("structure",{})
		if member.is_empty(): return false
		var original: Callable = _permit.call(cut,[member.source])
		if Thermal.material_cells(member,_work.heat[id].lines,_kit.data,original).has("error"): return false
	return true

func capture() -> Dictionary:
	return {"format":6,"kit":_kit.revision,"work":_work.duplicate(true),"initial":_initial.duplicate()}

func _matches_contact(part: Dictionary, held: Dictionary) -> bool:
	if not part.get("pieces") is Array or not part.get("resting",{}) is Dictionary: return false
	for contact in part.get("resting",{}).values():
		if not contact is Dictionary or not contact.get("normal") is Vector3 or not contact.get("point") is Vector3 or not contact.has("kind"): return false
	return preload("pressure.gd").contacts_for(part,held,_world.cursor().at,_kit.data)==held

func restore(saved: Dictionary) -> bool:
	if saved.get("format")==6 and not saved.get("work",{}).get("drives") is Dictionary: return false
	if saved.get("format") not in [1,2,3,4,5,6] or saved.get("kit")!=_kit.revision or not saved.get("work") is Dictionary:
		return false
	if not saved.get("initial") is Dictionary or not saved.work.get("at") is int or not saved.work.get("revision") is int:
		return false
	for key in ["loads","air","rates","held"]:
		if not saved.work.get(key) is Dictionary:
			return false
	if not _world.supports_at(saved.work.get("last",[]),saved.work.at): return false
	for root in saved.work.loads:
		if not _world.subject_present(root): return false
		for id in saved.work.loads[root].members:
			if not _world.subject_present(id): return false
	if not saved.work.air.is_empty() and (saved.format < 4 or saved.work.at != _world.cursor().at):
		return false
	for id in saved.work.air:
		if not id is String or not _valid_interval(id,saved.work.air[id],saved.work.at):
			return false
	if saved.format < 3 and not saved.work.held.is_empty():
		return false
	for supports in saved.work.held.values():
		if not supports is Dictionary:
			return false
		for contact in supports.values():
			if not contact is Dictionary or not contact.get("since") is int or contact.since < 0 or contact.since > saved.work.at or contact.get("load",0)<=0:
				return false
	if not _world.matches(saved.work.air,saved.work.held,_matches_contact): return false
	if saved.format>=5 and not saved.work.get("heat") is Dictionary: return false
	if saved.format<5 and saved.work.has("heat"): return false
	_work = saved.work.duplicate(true)
	_work.get_or_add("drives",{})
	if saved.format<5: _work.heat = {}
	for segment in _work.heat.values():
		if not segment is Dictionary or segment.has("ended"): return false
	if _work.at < 0:
		return false
	if saved.format == 1:
		_work.since = {}
		for id in _work.rates:
			_work.since[id] = _work.at
	if not _work.get("since") is Dictionary or _work.since.size() != _work.rates.size():
		return false
	_initial = saved.initial.duplicate()
	return _work.revision==_generation and _work.at<=_world.cursor().at and _bind() and (_deadline < 0 or _deadline >= _world.cursor().at)

# The closing interval is historical material use, not a new E2 event.
func material_history() -> Dictionary:
	var cut: Dictionary = _world.cursor()
	var at: int = cut.at
	if due(at): return {"error":"unsettled_structure"}
	var revisions := {}
	for id in _work.heat:
		var segment: Dictionary = _work.heat[id]
		if segment.has("ended"): return {"error":"unsettled_heat/"+id}
		var row: Dictionary = _world.row_at(id,cut)
		var member: Dictionary = row.structure
		var original: Callable = _permit.call(cut,[member.source])
		var accrued := Thermal.accrue(member,segment,at,_kit.data,original)
		if accrued.has("error"): return accrued
		if accrued.pool.is_empty(): continue
		var result := Fracture.new(_kit,original).apply(member,[],{},accrued.pool)
		if result.has("error"): return result
		if result.lost_mass>0.0: return {"error":"unsettled_fracture/"+id}
		if not result.changed: continue
		var updated := member.duplicate()
		updated.pieces = result.pieces.duplicate(true)
		updated.revision += 1
		revisions[id] = {"heat":accrued.record,"owner":row.origin,"source":member.source,"prior":member.revision,
			"revision":updated.revision,"pieces":updated.pieces,"geometry":_kit.geometry(id,updated.pieces,updated.revision,updated).duplicate(true)}
	return {"format":1,"point":preload("../world/point.gd").saved(cut),"kit":_kit.revision,"revisions":revisions}

func constraints(id: String) -> Array:
	var normals = []
	for row in _work.held.values():
		if row.has(id):
			normals.append(row[id].normal)
	return normals

func close() -> void:
	_closed = true
	_permit = null
	_originals = {}
	_world = null
