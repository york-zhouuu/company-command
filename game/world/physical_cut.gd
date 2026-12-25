extends RefCounted

static func retained_signal(reason, pulse: Dictionary, at: int) -> bool:
	return pulse.start<at or (reason in ["blocked","stopped","unpowered"] and pulse.has("touch"))
## H2 binds this resolver to E2 for the lifetime of a candidate. Scope
## consists of affected physical components, never personal information.
const Track = preload("trajectory.gd")
const Sweep = preload("../spatial/structure_sweep.gd")
const Data = preload("contract.gd")
var _catalog
var _solver
var _history
var _issuer
var _role: String
var fault = ""
var _retryable := false
var _candidate = {}
var _moving := {}
var _tolerance: float

func _init(log, catalog, role: String, solver, issue: Callable, precision: float) -> void:
	_history = log
	_catalog = catalog
	_role = role
	_solver = solver
	_issuer = issue
	_tolerance = precision

func original_opening(gate: Dictionary) -> Dictionary:
	return _solver.original_opening(gate) if _solver!=null else {}

func initialize(cut: Dictionary) -> String:
	if not due(cut.at):
		return ""
	var opening = compose(cut,{},{})
	_candidate = {}
	return opening.get("error","")

# At a checkpoint every moving structure must have a continuation.
func moving_members(cut: Dictionary, through: int) -> Dictionary:
	if _solver==null or fault!="": return {"error":"unresolved_motion"}
	return _solver.moving_members(cut,through)

# Only E2's material survey asks the registered owner for the common
# lattice and the delta from its last committed reception.
func material_step() -> float:
	return _solver.material_step() if _solver.occupied_domain else 0.0

func heating_change(coverage: Dictionary) -> Dictionary:
	return _solver.heating_change(coverage)

func heat_closed(cut: Dictionary,id: String,segment: Dictionary,record: Dictionary) -> bool:
	return _solver.heat_closed(cut,id,segment,record)

func matches_structure(air: Dictionary, held: Dictionary, matches_contact: Callable) -> bool:
	var count := 0
	var moving := 0
	for id in _history.entities:
		var row: Dictionary = _history.entities[id]
		if not row.get("present",false) or not row.has("structure"): continue
		var part: Dictionary = row.structure
		if not part.has("pieces") and (part.has("space") or part.has("opening")): continue
		if part.get("moving",false)!=air.has(id): return false
		if air.has(id): moving += 1
		if held.has(id): count += 1
		if not matches_contact.call(part,held.get(id,{})): return false
	return count==held.size() and moving==air.size()

func accepts_material(action: Dictionary) -> bool:
	return not action.has("control") and _solver.accepts(action)

func accepts(packet: Dictionary, owner: String, key: String, actor: String, cut: Dictionary) -> bool:
	if packet.action.has("control"):
		return owner=="E3" and _solver.drive.valid(packet,key,actor,cut)
	return _solver.accepts(packet.action)

func changed(patch: Dictionary) -> void:
	_solver.reconsider(patch)

var _actual := {}

func reached() -> Dictionary:
	return _actual.duplicate(true)

func due(at: int) -> bool:
	return _solver.due(at)

func _moving_surfaces(changed: Dictionary) -> Dictionary:
	var active := changed.duplicate()
	var todo := active.keys()
	while not todo.is_empty():
		var key = todo.pop_back()
		for child in _history.entities.get(key,{}).get("members",[]):
			if not active.has(child):
				active[child] = true
				todo.append(child)
	return active

func limit(cut: Dictionary, end: int, paths: Dictionary) -> int:
	if not _solver.occupied_domain: return end
	for path in paths.values():
		for sample in path:
			if sample.at>cut.at:
				end = mini(end,sample.at)
				break
	if not paths.is_empty():
		var moving := _moving_surfaces(paths)
		var surfaces := Sweep.new(_catalog,cut,_history.entities,{},_tolerance)
		for key in _solver.support_candidates(moving):
			var resting: Dictionary = _history.entities[key].structure.resting
			for surface in resting:
				if not moving.has(surface) or resting[surface].kind!="component": continue
				var stop := surfaces.rest_limit(surface,resting[surface].point,paths,cut.at,end)
				if stop>=0: end = mini(end,maxi(cut.at+1,stop))
	var forecast = _solver.forecast(cut,end)
	var sweep = Sweep.new(_catalog,cut,_history.entities,forecast.paths,_tolerance)
	var curves = paths.duplicate()
	curves.merge(forecast.paths,true)
	var observation: Dictionary = sweep.senses(_solver.drive.regions(),paths,cut.at,forecast.at)
	if forecast.paths.is_empty(): return observation.at
	var result = sweep.measure(curves,forecast.paths.keys(),cut.at,forecast.at,{},forecast.paths if not paths.is_empty() else {})
	if result.has("error"):
		defer_cut(result.error)
		return cut.at
	return mini(result.at,observation.at)

func _expand(rows: Dictionary, seeds: Dictionary, bounds: Dictionary, loads: Dictionary) -> Dictionary:
	var queue = seeds.keys()
	var allowed = {}
	var peers = {}
	for id in bounds:
		var row: Dictionary = rows[id]
		var source: String = row.structure.source
		peers.get_or_add(source,[]).append(id)
		var h: Dictionary = row.structure.get("hinge",{})
		if h.has("model"):
			peers.get_or_add(h.host,[]).append(id)
			peers.get_or_add(id,[]).append(h.host)
			peers[id].append_array(h.members)
	for key in loads:
		var load: Dictionary = loads[key]
		var share_ids = load.shares.keys()
		for id in share_ids:
			peers.get_or_add(id,[]).append_array(share_ids)
	while not queue.is_empty():
		var id = queue.pop_back()
		if allowed.has(id):
			continue
		allowed[id] = true
		queue.append_array(peers.get(id,[]))
		if not bounds.has(id):
			continue
		var box: AABB = bounds[id]
		queue.append(rows[id].structure.source)
		for other in bounds:
			if not allowed.has(other) and box.grow(_tolerance).intersects(bounds[other]):
				queue.append(other)
	return allowed

func _view(rows: Dictionary, scope: Dictionary) -> Dictionary:
	var out = {}
	for id in rows:
		var row: Dictionary = rows[id]
		if not row.get("present",false) or not row.has("structure"):
			continue
		var parent = row.get("parent_source",row.get("passage",{}).get("leaf",""))
		if scope.has(id) or scope.has(parent):
			out[id] = {}
			for field in ["kind","placement","structure","geometry","passage","support","parent_source","capacity"]:
				if row.has(field):
					out[id][field] = Data.copy(row[field])
	return out

# Self-propelled structural motion has no originating action group.
func defer_cut(reason: String) -> Dictionary:
	var unresolved := _moving
	_moving = {}
	for id in _candidate.get("edits",{}):
		if _candidate.edits[id].has("placement"):
			unresolved[id] = true
	_candidate = {}
	fault = reason
	_retryable = true
	return unresolved

func retry() -> bool:
	if not _retryable:
		return false
	fault = ""
	_retryable = false
	return true

func _affects_body(id: String, patch: Dictionary) -> bool:
	if patch.has("carriers") or patch.has("placement") or patch.has("geometry") or patch.has("present") or patch.has("pose"):
		return true
	if not patch.has("stock"):
		return false
	var row: Dictionary = _history.entities.get(id,{})
	return row.get("mobility",{}).get("stock_mass",0.0) != 0 and row.get("stock") != patch.stock

func depends_on_cut(batch: Dictionary) -> bool:
	if not batch.paths.is_empty():
		return true
	for id in batch.patch:
		if _affects_body(id,batch.patch[id]):
			return true
	for part in batch.intent:
		if not part.contacts.is_empty() or not part.footprint.is_empty() or not part.spatial.is_empty():
			return true
		for request in part.acquisitions:
			if request.field in ["support","passage","capacity"]:
				return true
		for id in part.dependencies:
			if _history.entities.get(id,{}).has("structure"):
				return true
	return false

# E5 marks only elapsed, already consumed inputs. A proposed pickup or
# completion payment may not survive the refusal of the controlling action.
static func earned(batch: Dictionary) -> Dictionary:
	var paid := Track.reached(batch.paths)
	for part in batch.intent:
		if part.owner!="E5" or not part.record.get("elapsed_use",false): continue
		var edits: Dictionary = part.edits.get(part.subject,{})
		for field in ["stock","service"]:
			if edits.has(field): paid.get_or_add(part.subject,{})[field] = edits[field]
	return paid

func compose(cut: Dictionary, batches: Dictionary, conflicts: Dictionary) -> Dictionary:
	if not _solver.occupied_domain: return {}
	# Recalculate bearing from exactly the patch publication will keep.
	# Reached motion remains, handoff and stock changes do not.
	var stopped := {}
	var cancelled := {}
	var effective := batches.duplicate()
	var contacts := []
	while true:
		var outcome := _compose(cut,effective,conflicts,contacts)
		if not outcome.has("interruptions"):
			if not cancelled.is_empty() and not outcome.has("error"):
				outcome.cancellations = cancelled
				outcome.interruptions = stopped
			return outcome
		var revised := false
		for group in outcome.interruptions:
			if stopped.has(group): continue
			stopped[group] = outcome.interruptions[group]
			var retained := earned(batches[group])
			var controlled: bool = batches[group].intent.any(func(i):return i.contacts.any(func(c):return c.action.has("control")))
			if not controlled and retained==batches[group].patch: continue
			if controlled: cancelled[group] = stopped[group]
			effective[group] = batches[group].duplicate()
			effective[group].patch = retained
			if controlled:
				effective[group].intent = batches[group].intent.duplicate(true)
				for part in effective[group].intent:
					part.contacts = part.contacts.filter(func(c):return not c.action.has("control"))
			revised = true
		if not revised:
			outcome.interruptions = stopped
			outcome.cancellations = cancelled
			return outcome
	return {}

func _compose(cut: Dictionary, batches: Dictionary, conflicts: Dictionary, contacts: Array) -> Dictionary:
	_moving = {}
	_actual = {}
	_candidate = {}
	var valid = {}
	var rows = _history.entities.duplicate()
	var paths = {}
	var inputs = []
	var feet = {}
	var fresh = {}
	var changed = {}
	var active = due(cut.at)
	for group in batches:
		if conflicts.has(group):
			continue
		var batch: Dictionary = batches[group]
		var involved = false
		for id in batch.patch:
			var patch: Dictionary = batch.patch[id]
			if not _affects_body(id,patch):
				continue
			involved = true
			if not rows.has(id) or ["placement","geometry","pose","present","carriers"].any(func(field): return patch.has(field) and patch[field] != rows[id].get(field)):
				changed[id] = true
			rows[id] = rows.get(id,{}).duplicate()
			rows[id].merge(patch,true)
		paths.merge(batch.paths)
		for part in batch.intent:
			if not part.contacts.is_empty() or not part.footprint.is_empty():
				involved = true
			for index in part.contacts.size():
				var packet: Dictionary = part.contacts[index].duplicate(true)
				packet.id = JSON.stringify([part.key,index])
				packet.source = {"event":group.key,"key":part.key,"actor":part.subject,"owner":part.owner,
					"basis":part.basis,"at":cut.at,"origin":part.origin,"correction":part.correction}
				inputs.append(packet)
			if not part.footprint.is_empty():
				feet[part.subject] = part.footprint
				changed[part.subject] = true
			for request in part.acquisitions:
				if request.field=="support" and rows.get(request.subject,{}).get("support",{}).get("structural",false):
					fresh.get_or_add(request.get("actor",part.subject),[]).append(request.subject)
		if involved:
			valid[group.key] = group
			active = true
	if not active:
		return {}
	var members = {}
	var bounds = {}
	for id in rows:
		var item: Dictionary = rows[id]
		if item.get("present",false) and item.get("structure",{}).has("pieces") and not item.structure.pieces.is_empty():
			members[id] = item.structure
			bounds[id] = item.structure.frame*item.structure.bounds
	var changed_surfaces := _moving_surfaces(changed)
	var sampled: Dictionary = _solver.support_candidates(changed_surfaces)
	var seeds: Dictionary = _solver.affected(cut.at)
	# A potential impact needs material queries, not a new wear interval.
	for packet in inputs:
		sampled[packet.target] = true
	var flight = _solver.travel(cut.at)
	for id in flight.paths:
		_moving[id] = true
		sampled[id] = true
	var sweep = Sweep.new(_catalog,cut,_history.entities,sampled,_tolerance)
	var census = Sweep.new(_catalog,cut,rows,{},_tolerance)
	var sensed: Dictionary = census.senses(_solver.drive.regions(),{},cut.at,cut.at).inside
	_solver.changed_sensors(sensed,seeds)
	var bearing = sweep.loads(rows,members,feet,changed,_solver.contacts)
	if bearing.has("error"):
		return {"error":bearing.error}
	_solver.include_loads(bearing.loads,seeds,changed,sampled)
	# A failed transfer can remove the last final load on a support. Keep
	# that surface and the first contact in scope until this cut closes.
	for phase in contacts:
		seeds.merge(phase.seeds)
		sampled.merge(phase.surfaces)
	var proof = {}
	if not flight.paths.is_empty():
		paths.merge(flight.paths)
		proof = sweep.measure(paths,flight.paths.keys(),flight.start,cut.at)
		if proof.has("error"):
			return proof
		if proof.at < cut.at:
			return {"error":"missed_structure_contact"}
		for hit in proof.contacts:
			sampled[hit.a] = true
			sampled[hit.b] = true
			hit.kind = rows[hit.b].kind
	if seeds.is_empty() and sampled.is_empty():
		return {}
	var releases = {}
	sampled.merge(seeds)
	for key in sampled:
		if not members.has(key) or not members[key].has("resting"):
			continue
		for surface in members[key].resting:
			if surface=="" or members.has(surface):
				continue
			var contact: Dictionary = members[key].resting[surface]
			if contact.get("kind")=="component" and changed_surfaces.has(surface):
				if sweep.rest_limit(surface,contact.point,{},cut.at,cut.at,rows)>=0:
					releases.get_or_add(key,[]).append(surface)
			elif not rows.get(surface,{}).get("present",false) or rows[surface].placement!=_history.entities[surface].placement or rows[surface].geometry!=_history.entities[surface].geometry:
				releases.get_or_add(key,[]).append(surface)
	seeds.merge(releases)
	var scope := _expand(rows,sampled,bounds,bearing.loads)
	# Pressure changes can affect a person outside the structure graph.
	for id in scope.keys():
		for surface in members.get(id,{}).get("resting",{}):
			if surface != "":
				scope[surface] = true
	var restricted = {}
	for id in bearing.loads:
		if bearing.loads[id].shares.keys().any(func(k): return scope.has(k)):
			restricted[id] = bearing.loads[id]
	var data = _view(rows,scope)
	var departed = {}
	for id in rows:
		if _solver.affected_root(id) and (not rows[id].get("present",false) or rows[id].placement!=_history.entities.get(id,{}).get("placement")):
			departed[id] = true
	contacts.append({"loads":restricted,"seeds":seeds,"surfaces":sampled})
	var result: Dictionary = _solver.evaluate(cut,data,inputs,contacts,fresh,flight,proof,valid.keys(),releases,departed,seeds,sensed)
	_actual = flight.paths
	if result.has("error") or result.is_empty():
		return result
	var ids = data.keys()
	for key in result.births:
		var child: Dictionary = result.births[key]
		if child.kind!="fixture" or not scope.has(child.parent_source) or rows.has(key):
			return {"error":"unapproved_derivation"}
		ids.append(key)
	# The solver still removes support and redistributes the old loads. A
	# pressure release for an absent surface has no on-map recipient.
	for subject in result.messages.keys():
		if rows.has(subject) and not rows[subject].present:
			result.messages.erase(subject)
			continue
		if result.births.has(subject):
			continue
		if not rows.has(subject):
			return {"error":"unbound_consequence"}
		var contacted = proof.get("contacts",[]).any(func(hit): return hit.a==subject or hit.b==subject)
		var attached: bool = contacts.any(func(phase): return phase.loads.values().any(func(load): return load.members.has(subject)))
		if not (scope.has(subject) or restricted.has(subject) or _solver.affected_root(subject) or (result.impacted.has(subject) and (contacted or attached))):
			return {"error":"outside_consequence"}
		ids.append(subject)
	var preview = {}
	for id in result.births:
		preview[id] = result.births[id]
	for id in result.edits:
		preview[id] = rows[id].duplicate()
		preview[id].merge(result.edits[id],true)
	for id in preview:
		var row = preview[id]
		var geometry = _catalog.resolve(row.geometry,row.get("pose",""))
		if geometry.status!="ok":
			return {"error":"unavailable_surface/"+id}
		if row.get("structure",{}).has("frame") and row.structure.frame!=Transform3D(row.placement.get("basis",Basis.IDENTITY),row.placement.point):
			return {"error":"inconsistent_material_frame/"+id}
	var new_shapes = []
	for key in result.births:
		if preview[key].geometry.physical:
			new_shapes.append(key)
	if not new_shapes.is_empty():
		var local = Sweep.new(_catalog,cut,rows,scope,_tolerance)
		var measured = local.measure({},new_shapes,cut.at,cut.at,preview)
		if measured.has("error"):
			return measured
		proof.spawn = measured
	var port = _issuer.call(_role,{"ids":ids})
	var event = JSON.stringify([_role,cut.seq+1,cut.at])
	var draft = port.begin(event,result.anchor,"physical",cut,"0")
	draft.record = result.record
	if not result.get("feeds",{}).is_empty():
		# An independent change to the same equipment is committed first.
		# Its publication wakes H2 at this instant, before a new paid span.
		for group in batches:
			if conflicts.has(group): continue
			for id in batches[group].patch:
				if batches[group].patch[id].has("service"): result.feeds.erase(id)
		var work: Dictionary = _solver.drive.power.call("contribute",cut,{"feeds":result.feeds,"event":event})
		if not work.has("parts"): return {"error":"unconfirmed_drive_load"}
		for part in work.parts: draft.include(part)
	draft.cause(cut.seq)
	for id in result.edits:
		if not data.has(id):
			return {"error":"outside_component"}
		for field in result.edits[id]:
			draft.set_fact(id,field,result.edits[id][field])
	for id in result.births:
		draft.create(id,result.births[id])
	for id in flight.paths:
		if result.edits.get(id,{}).has("placement"):
			draft.transit[id] = flight.paths[id]
	for stimulus in result.signals:
		draft.stimulate(event+"/"+str(draft.pulses.size()),stimulus.kind,stimulus.point,stimulus.radius,stimulus.data,stimulus.start,cut.at)
	for id in result.messages:
		var notice = port.begin(event,id,"consequence",cut,str(draft.others.size()+1))
		for message in result.messages[id]:
			notice.deliver(message.role,message.data)
		draft.include(notice)
	_candidate = result
	var interruptions = {}
	for key in valid:
		var root = valid[key]
		if result.get("rejected",{}).has(key): interruptions[root] = result.rejected[key]
		for subject in result.interrupt:
			var mover: String = subject
			var row: Dictionary = rows.get(subject,{})
			if row.get("kind")=="component" and row.placement.get("relation")=="component":
				mover = row.placement.host
			if batches[root].paths.has(mover):
				interruptions[root] = result.interrupt[subject]
	return {"draft":draft,"interruptions":interruptions,"sources":valid,"responses":result.responses,"proof":proof}

func accept(reply: Dictionary) -> void:
	_moving.clear()
	_actual.clear()
	if reply.status=="applied":
		_solver.adopt(_candidate,reply)
	else:
		fault = reply.status
	_candidate = {}

func close() -> void:
	_issuer = Callable()
	_solver = null
	_history = null
	_candidate = {}
