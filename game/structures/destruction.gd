extends RefCounted
## A candidate only lives inside the E2 publication that requested it.
## The live state contains clocks and work, never an alternative world.
const Stability = preload("stability.gd")
const Dynamics = preload("dynamics.gd")
const Fracture = preload("fracture.gd")
const Frame = preload("frame.gd")
const Outcome = preload("consequences.gd")
const Solid = preload("solids.gd")
var _kit
var _permit
var _fixed = {}
var _work = {"at":0,"rates":{},"since":{},"air":{},"loads":{},"held":{},"revision":0,"last":[]}
var _initial = {}
var _world
var _generation = 0
var _closed = false
var _deadline = -1
var _deadlines := {}

# P6 returns only the patches resolved at observation, never the whole component.
func surface(grant: Dictionary) -> Dictionary:
	var basis := {"run":_world.run,"seq":grant.seq,"at":grant.at}
	if not _world.valid_point(basis): return {}
	var row: Dictionary = _world.row_at(grant.entity,basis)
	if not row.has("structure") or row.geometry.version!=grant.version: return {}
	return {"samples":grant.samples.duplicate(),"error":grant.error,"at":grant.at}

func install(world, sites, catalog, restoring: bool) -> String:
	_kit = sites.kit
	_world = world
	_permit = sites.permit
	var root: Dictionary = sites.origin
	_fixed = root.loads
	_generation = sites.revision
	if root.revision!=_kit.revision:
		return "incompatible_materials"
	if root.origins.is_empty():
		return ""
	for id in root.origins:
		var adopted = world.row_at(id,world.cursor())
		if not adopted.get("structure",{}).get("pieces") is Array or adopted.structure.source!=id:
			return "missing_adopted_structure/"+id
		if not root.graph.nodes.has(id):
			return "missing_initial_support/"+id
		_initial[id] = true
	if not restoring:
		for row in sites.previous.get("H2",{}).values():
			if not root.origins.has(row.get("parent_source","")):
				return "missing_fragment_source"
	var prior = sites.prior
	if not restoring and not sites.previous.is_empty():
		if prior.get("format") not in [1,2] or prior.get("kit")!=_kit.revision or prior.get("revision")!=_generation-1:
			return "incompatible_campaign_structure"
		_work.revision = prior.revision
		if not prior.get("air") is Dictionary or (prior.format == 1 and not prior.air.is_empty()):
			return "missing_campaign_flight"
		_work.air = prior.air.duplicate(true)
		for id in _work.air:
			if not _valid_interval(id,_work.air[id],0):
				return "inconsistent_campaign_flight"
		_work.rates = prior.rates.duplicate(true)
		for id in _work.rates:
			_work.since[id] = 0
		# New personnel and attachments are brought in by their sources. Re-establish
		# all current support before the first clock interval.
	_work.revision = _generation
	world.register_physics(self,catalog,_kit.data.precision)
	if not restoring and not sites.previous.is_empty() and not world.matches(_work.air):
		return "inconsistent_campaign_flight"
	return ""

func accepts(action: Dictionary) -> bool:
	return Fracture.accepts(action)

func due(at: int) -> bool:
	return not _initial.is_empty() or (not _work.air.is_empty() and at>_work.at) or (_deadline>=0 and at>=_deadline)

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
	if _work.air.is_empty():
		return {"at":stop}
	for leg in _work.air.values():
		stop = mini(stop,leg.due)
	return Dynamics.predict(_work.air,cut.at,stop)

func travel(at: int) -> Dictionary:
	return Dynamics.predict(_work.air,_work.at,at)

# Use the load paths before cutting. An opening can need other fragments of
# the same source for its projection without sharing any of their wear.
func _age(parts: Dictionary, affected_ids: Dictionary, at: int, out) -> void:
	if affected_ids.is_empty() or not parts.keys().any(func(id): return _work.rates.has(id)):
		return
	var links := {}
	for joint in Frame.connections(parts,_kit.data).joints:
		links.get_or_add(joint.a,[]).append(joint.b)
		links.get_or_add(joint.b,[]).append(joint.a)
	for load in _work.loads.values():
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

func _cut(inputs: Array, parts: Dictionary, incident: Dictionary, cutter, out, affected_ids: Dictionary) -> String:
	var requests = incident.impacts.duplicate(true)
	var impulses = {}
	for packet in inputs:
		if not parts.has(packet.target):
			return "missing_contact"
		out.result.record.sources.append(packet.source)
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
	var cuts := {}
	for id in requests:
		var p = parts[id]
		var cut = cutter.apply(p,requests[id])
		if cut.has("error"):
			return cut.error
		for key in cut.receipts:
			var receipt = cut.receipts[key]
			out.result.record.intervals[key] = receipt
			if receipt.source.has("event"):
				out.result.responses.get_or_add(receipt.source.event,[]).append({"id":key,
					"remaining":receipt.remaining,"exit":receipt.get("exit"),"spent":receipt.spent,"lost":receipt.lost})
		if cut.changed:
			cuts[id] = cut
			affected_ids[id] = true
	affected_ids.merge(incident.contacts)
	for id in impulses:
		affected_ids[id] = true
	_age(parts,affected_ids,out.result.record.at,out)
	for id in impulses:
		var p = parts[id]
		var mass = Frame.describe(p,_kit.data).mass
		Dynamics.release(p,p.get("velocity",Vector3.ZERO)+impulses[id]/mass)
	for id in cuts:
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

func evaluate(cut: Dictionary, rows: Dictionary, packets: Array, loads: Dictionary, fresh: Dictionary, flight: Dictionary, proof: Dictionary, origins: Array, releases: Dictionary, departed: Dictionary, affected_ids: Dictionary) -> Dictionary:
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
	var query = _permit.material_use(cut,sources.keys())
	var solver = Stability.new(_kit.data,_fixed)
	var cutter = Fracture.new(_kit,query)
	var incident = Dynamics.apply_flight(parts,flight,proof,_kit.data)
	for key in incident.signals:
		var p = parts[key]
		out.stimulus(p,incident.signals[key],p.frame*Solid.extent(p.pieces).get_center(),cut.at)
	for id in incident.strikes:
		for hit in incident.strikes[id]:
			out.lost(id,hit.kind,"impact",hit)
	var issue = _cut(packets,parts,incident,cutter,out,affected_ids)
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
	for root in loads:
		if not parts.has(root):
			continue
		var host = parts[root]
		if not host.pieces.is_empty() and not host.get("moving",false):
			continue
		for child in loads[root].members:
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
		if loads.has(root) or root in departed:
			continue
		var prior: Dictionary = _work.loads[root]
		if prior.shares.keys().any(func(k): return broken.has(k) or parts.get(k,{}).get('moving',false)) and _world.subject_present(root):
			out.lost(root,prior.kind,"support_failed",{"from":_work.at,"to":cut.at})
	out.result.record.measures = {"from":_work.at,"to":cut.at,"loads":loads,"applied":combined,
		"remaining":final.graph.balance.remaining,"allocation":final.graph.balance.allocation,
		"excess":final.graph.balance.excess,"failures":broken.keys(),"contributors":origins}
	var next = _work.duplicate(true)
	var sampled := {}
	next.at = cut.at
	for id in parts:
		var part = parts[id]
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
	out.publish(parts,final.graph,query,sampled)
	out.result.next = next
	return out.result

func _valid_interval(id: String, leg, at: int) -> bool:
	if not leg is Dictionary or not leg.get("start") is int or not leg.get("due") is int or leg.start > at or leg.due <= at:
		return false
	if not leg.get("frame") is Transform3D or not leg.get("velocity") is Vector3 or not leg.frame.is_finite() or not leg.velocity.is_finite():
		return false
	var p: Dictionary = _world.row_at(id,_world.cursor()).get("structure",{}).duplicate()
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
	for id in _work.air.keys()+_work.rates.keys():
		var row = _world.row_at(id,_world.cursor())
		if not row.get("present",false) or not row.has("structure"):
			return false
		var p = row.structure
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
			_deadlines[id] = due_at
			_deadline = due_at if _deadline<0 else mini(_deadline,due_at)
	return true

func adopt(candidate: Dictionary, reply: Dictionary) -> void:
	_work = candidate.next
	_work.last = reply.effect.duplicate()
	_initial.clear()
	if not _bind():
		_world.stop("lost_confirmed_support")

func capture() -> Dictionary:
	return {"format":4,"kit":_kit.revision,"work":_work.duplicate(true),"initial":_initial.duplicate()}

func restore(saved: Dictionary) -> bool:
	if saved.get("format") not in [1,2,3,4] or saved.get("kit")!=_kit.revision or not saved.get("work") is Dictionary:
		return false
	if not saved.get("initial") is Dictionary or not saved.work.get("at") is int or not saved.work.get("revision") is int:
		return false
	for key in ["loads","air","rates","held"]:
		if not saved.work.get(key) is Dictionary:
			return false
	if not _world.matches(saved.work.air):
		return false
	if not saved.work.air.is_empty() and (saved.format < 4 or saved.work.at != _world.now):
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
	_work = saved.work.duplicate(true)
	if _work.at < 0:
		return false
	if saved.format == 1:
		_work.since = {}
		for id in _work.rates:
			_work.since[id] = _work.at
	if not _work.get("since") is Dictionary or _work.since.size() != _work.rates.size():
		return false
	_initial = saved.initial.duplicate()
	return _work.revision==_generation and _work.at<=_world.now and _bind() and (_deadline < 0 or _deadline >= _world.now)

func campaign() -> Dictionary:
	# Settle time accrued after the last event, even on a quiet boundary.
	var pending = {}
	for id in _work.rates:
		pending[id] = (_world.now-_work.since[id])*_work.rates[id]/Dynamics.US
	var air: Dictionary = _work.air.duplicate(true)
	for leg in air.values():
		leg.start -= _world.now
		leg.due -= _world.now
	return {"format":2,"kit":_kit.revision,"revision":_generation,"air":air,"rates":_work.rates.duplicate(),"accrued":pending}

func constraints(id: String) -> Array:
	var normals = []
	for row in _work.held.values():
		if row.has(id):
			normals.append(row[id].normal)
	return normals

func close() -> void:
	_closed = true
	_permit = null
	_world = null
