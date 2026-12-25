extends RefCounted
const Chronicle = preload("chronicle.gd")
const Publication = preload("publication.gd")
const Attachments = preload("attachments.gd")
const Reader = preload("reader.gd")
const Data = preload("contract.gd")
const Track = preload("trajectory.gd")
const Contacts = preload("stimulus_contacts.gd")
var run: String
var now := 0
var live := false
var running := false
var relations
var _log
var _rules
var _policy: Dictionary
var _partition: WeakRef
var _split_ports := {}

func bind_partition(owner) -> void:
	if not running and _partition==null:
		_partition = weakref(owner)

func partition_access(owner, role: String, targets: Array, at: int):
	if _partition==null or _partition.get_ref()!=owner:
		return null
	var port = access(role,{"ids":targets,"until":at})
	if port!=null:
		_split_ports[port.get_instance_id()] = true
	return port

# A committed source is not a live actor. Only E2's partition issuer can
# attest a non-material process, never the submitter of a free-form draft.
func independent_origin(part) -> bool:
	if not partitioned(part.port) or not _policy[part.port.owner()].get("process_origin",false): return false
	if not part.edits.is_empty() or not part.entries.is_empty() or not part.letters.is_empty() or not part.births.is_empty() or not part.retired.is_empty(): return false
	if fields!=null and fields.owns(part): return true
	var parent: Array = part.record.get("parent",[])
	if parent.size()!=2 or not part.sources.has(parent[0]): return false
	var lot := entitlement(parent,part.record.get("slot",""),part.port.owner())
	return lot.get("subject")==part.subject and now<=lot.until and (part.record.has("sampling") or part.record.get("stopped",0)>0 or not part.record.get("issues",{}).is_empty() or not part.others.is_empty() or not part.pulses.is_empty() or not part.contacts.is_empty() or not part.record.get("shares",[]).is_empty())

func notify_bound(group,id: String,kind: String,cut: Dictionary,ref: String,letters: Array) -> bool:
	if not issued(group.port) or group.port.owner()!="H3": return false
	var port = Reader.new(self,"H3",{"ids":[id],"fields":[],"since":cut.at,"until":cut.at,
		"message":{"letters":letters.duplicate(true),"group":group.key,"point":cut.duplicate()}})
	_issued[port.get_instance_id()] = weakref(port)
	var note = preload("proposal.gd").new(port,group.key,id,kind,ref,cut)
	note.letters = letters
	group.include(note)
	return true

func partitioned(port) -> bool:
	return _split_ports.has(port.get_instance_id()) and issued(port)

var _issued := {}
var _open := false
var _spatial_review: Callable
var collective
var flight
var fields

func structural_history(seq: int, ids: Array, exact: bool, playback: bool) -> Dictionary:
	if not live or (running and playback) or seq<=0 or seq>_log.head:
		return {"status":"unavailable"}
	return preload("structure_history.gd").project(_log,now,seq,ids,exact,playback)

func register_physics(role: String, solver, catalog, precision: float) -> void:
	if not running and collective==null and _policy.get(role,{}).get("collective",false):
		collective = preload("physical_cut.gd").new(_log,catalog,role,solver,access,precision)

func measured(item: String,reference: Array) -> Dictionary:
	for part in _log.effect(reference).get("intent",[]):
		if part.owner=="E5" and part.subject==item and part.record.has("observations"):
			return {"read":part.record.observations.duplicate(true),"at":entry(reference[0]).at,"activation":part.record.authorization}
	return {}

func owned_effect(role: String, actor: String, reference: Array) -> bool:
	var group: Dictionary = _log.effect(reference)
	for part in group.get("intent",[]):
		if part.owner==role and part.subject==actor:
			return true
	return false

func physical_source(role: String) -> bool:
	return collective!=null and _policy.get(role,{}).get("contact_source",false)

func collective_owner(role: String) -> bool:
	return _policy.get(role,{}).get("collective",false)

func _init(instance: String, battle: String, catalog, grants: Dictionary, vault) -> void:
	run = instance

	_rules = catalog
	_policy = grants.duplicate(true)
	_log = Chronicle.new(vault, battle)
	relations = Attachments.new(catalog.edges)

func validate_birth(role: String, id: String, data: Dictionary, initial: bool) -> String:
	var grant: Dictionary = _rules.founders.get(role, {})
	var kind = data.get("kind")
	if not grant.has(kind) or id.is_empty() or not persistable(data):
		return "unknown_origin"
	var spec: Dictionary = grant[kind]
	if not initial and not spec.get("dynamic", false):
		return "initial_only"
	for field in spec.get("required", []):
		if not data.has(field):
			return "missing_field/" + field
	for field in data:
		if field == "kind":
			continue
		if not spec.fields.has(field) or not _rules.accepts(field, data[field], kind):
			return "invalid_definition/" + str(field)
	return ""

func establish(sources: Dictionary) -> String:
	if live or sources.is_empty():
		return "missing_sources"
	var rows := {}
	for owner in sources:
		if not _rules.founders.has(owner) or not sources[owner] is Dictionary:
			return "invalid_origin"
		for id in sources[owner]:
			if not id is String or rows.has(id) or not sources[owner][id] is Dictionary:
				return "invalid_identity"
			var facts: Dictionary = sources[owner][id].duplicate(true)
			var problem := validate_birth(owner, id, facts, true)
			if not problem.is_empty():
				return problem
			facts.present = true
			facts.origin = owner
			rows[id] = facts
	if rows.is_empty():
		return "empty_world"
	var issue: String = relations.apply({}, rows, rows.duplicate())
	if not issue.is_empty():
		return issue
	_log.append({"at": 0, "patch": rows, "effects": {}, "mail": [], "ack": [], "paths": {}, "pulses": []})
	live = true
	return ""

func access(role: String, scope: Dictionary = {}):
	if not live or not _policy.has(role):
		return null
	var grant: Dictionary = _policy[role]
	if grant.get("personal", false) and not scope.has("observer"):
		return null
	if grant.get("bounded", false) and not scope.has("ids"):
		return null
	if scope.get("version", _rules.versions[role]) != _rules.versions[role]:
		return null
	var rights := {"version": _rules.versions[role], "self_only": grant.get("personal", false), "fields": _rules.readers[role], "propose": grant.get("propose", false),
		"spatial": grant.get("spatial", false), "receive": grant.get("receive", false),
		"evidence": grant.get("evidence", false), "motion_receipts": grant.get("motion_receipts", false)}
	for field in ["since", "until", "ids", "observer", "filter"]:
		if scope.has(field):
			rights[field] = scope[field]
	if rights.has("observer") and not _log.entities.get(rights.observer, {}).get("present", false):
		return null
	if grant.has("senses"):
		# A point predicate cannot authorize a continuous exposure. Use a
		# separate, time-bounded grant for each permitted observation window.
		if not scope.has("observer") or not scope.get("senses") is Array or scope.has("filter"):
			return null
		if not scope.get("since", 0) is int or not scope.get("until", now) is int:
			return null
		for key in ["range", "precision"]:
			var value = scope.get(key, -1)
			if not (value is float or value is int) or not is_finite(value) or value < 0:
				return null
		for sense in scope.senses:
			if not grant.senses.has(sense):
				return null
		rights.senses = scope.senses
		rights.range = scope.range
		rights.precision = scope.precision
		rights.eyes = scope.get("eyes",{}).duplicate()
	var port = Reader.new(self, role, rights)
	_issued[port.get_instance_id()] = weakref(port)
	return port

func subject_present(id: String) -> bool:
	return _log.entities.get(id, {}).get("present", false)

func release(id: int) -> void:
	_issued.erase(id)
	_split_ports.erase(id)

func issued(port) -> bool:
	var binding = _issued.get(port.get_instance_id())
	return binding != null and binding.get_ref() == port and port.valid(self)

func can_stimulate(role: String, pulse: Dictionary) -> bool:
	var policy: Dictionary = _policy[role]
	return policy.get("emit", []).has(pulse.kind) and (not policy.get("personal_signals", []).has(pulse.kind) or pulse.has("recipient"))

func open_boundary(at: int) -> void:
	if running and live and at >= now:
		now = at
		_open = true

func finish_boundary() -> void:
	_open = false

func bind_review(review: Callable) -> void:
	_spatial_review = review

func accepting_receipts() -> bool:
	return live and running and not _open

# Private bundles keep the other contributor's write port and medical
# state out of each participant. Only the publisher unpacks the handle.
var _protection := {}

# An issued handle has no access to the world. Only the publisher knows
# its assigned reference. Keep this binding no longer than the caller.
var _issued_protection := {}

func protection_receipt(handle, cut: Dictionary, ref: Array, members: Dictionary) -> String:
	if not running or not handle is RefCounted or not valid_point(cut): return "obsolete"
	var issued: Dictionary = _issued_protection.get(handle.get_instance_id(),{})
	if issued.is_empty() or issued.port.get_ref()!=handle or issued.ref!=ref: return "obsolete"
	var effect: Dictionary = _log.effect(ref)
	if effect.is_empty() or ref[0]<=cut.seq or effect.intent.is_empty(): return "missing_basis"
	var root: Dictionary = effect.intent.front()
	if root.owner!="E5" or root.basis!=[cut.seq,cut.at]: return "missing_basis"
	var keys := {}
	for contribution in effect.intent:
		if contribution.owner!="H4": continue
		if contribution.basis!=[cut.seq,cut.at] or keys.has(contribution.subject): return "missing_basis"
		if not contribution.record.has("protection"): return "missing_basis"
		keys[contribution.subject] = contribution.key
	return "matched" if not keys.is_empty() and keys==members else "missing_basis"

func reserve_protection(cut: Dictionary, ref, draft, role: String):
	if draft==null:
		if role=="E5": _protection.erase(ref)
		return null
	if not issued(draft.port) or draft.port.owner()!=role or draft.point!=cut: return null
	if role=="E5":
		for id in _issued_protection.keys():
			if _issued_protection[id].port.get_ref()==null: _issued_protection.erase(id)
		var handle := RefCounted.new()
		_protection[handle] = {"root":draft,"actors":{},"cut":cut.duplicate()}
		return handle
	if role!="H4" or not _protection.has(ref): return null
	var batch: Dictionary = _protection[ref]
	if batch.cut!=cut or batch.actors.has(draft.subject): return null
	batch.actors[draft.subject] = draft
	return ref

func _publish_protection(groups: Array, publication) -> Dictionary:
	var ordered := []
	var issued_groups := {}
	var sizes := {}
	for ref in groups:
		if not _protection.has(ref):
			ordered.append(ref)
			continue
		var batch: Dictionary = _protection[ref]
		if batch.cut!=cursor() or batch.actors.is_empty():
			var rejected := {}
			for key in groups: rejected[key] = {"status":"incomplete_protection"}
			return rejected
		var root = batch.root
		ordered.append(root)
		issued_groups[root] = ref
	for root in issued_groups:
		sizes[root] = root.others.size()
		for part in _protection[issued_groups[root]].actors.values(): root.include(part)
	var result: Dictionary = publication.settle(ordered)
	for root in issued_groups:
		root.others.resize(sizes[root])
		var ref = issued_groups[root]
		result[ref] = result[root]
		if result[ref].status in ["applied","already_applied"]:
			_issued_protection[ref.get_instance_id()] = {"port":weakref(ref),"ref":result[ref].effect.duplicate()}
		result.erase(root)
		_protection.erase(ref)
	return result

# E3 can submit one lead. The actual contributions stay with E2 through
# deferral and publication, including the readers used to create them.
var exit_zones := {}
var _withdrawal := {}

func request_exit(port, lead) -> bool:
	if not issued(port) or port.owner()!="E3" or lead.port!=port or lead.point!=cursor(): return false
	if not _withdrawal.is_empty() or not lead.others.is_empty(): return false
	_withdrawal = {"lead":lead,"identity":lead.identity().duplicate(true),"by_owner":{}}
	return true

func deposit_exit(port, key: String, parts: Array) -> bool:
	if not issued(port) or _withdrawal.is_empty() or _withdrawal.identity.key!=key: return false
	var role: String = port.owner()
	if _withdrawal.lead.point!=cursor() or _withdrawal.by_owner.has(role): return false
	if role not in ["C2","E5","H3","D2","B1"]: return false
	for part in parts:
		if not issued(part.port) or part.port.owner()!=role: return false
	_withdrawal.by_owner[role] = parts
	return true

func discard_exit(port, lead) -> void:
	if _withdrawal.get("lead")==lead and lead.port==port: _withdrawal.clear()

func exit_slots(parts: Array) -> bool:
	if _partition==null or _partition.get_ref()==null: return false
	return _partition.get_ref().terminals_match(parts,_log.head+1,now)

func publishing_exit(lead) -> bool:
	return _withdrawal.get("lead")==lead and _withdrawal.identity==lead.identity() and _withdrawal.by_owner.has_all(["B1","D2"])

func publish(groups: Array) -> Dictionary:
	if not _open or not running:
		var denied := {}
		for group in groups:
			denied[group] = {"status": "closed"}
		return denied
	var publication := Publication.new(self,_log,_rules)
	if not _withdrawal.is_empty() and _withdrawal.lead in groups:
		var lead = _withdrawal.lead
		for parts in _withdrawal.by_owner.values():
			for part in parts: lead.include(part)
		var replies: Dictionary = publication.settle(groups)
		lead.others.clear()
		return replies
	if fields!=null and fields.publishing(groups): return fields.publish(groups,publication)
	if flight!=null and flight.publishing(groups): return flight.publish(groups,publication)
	if groups.any(func(ref):return _protection.has(ref)): return _publish_protection(groups,publication)
	return publication.settle(groups)

func spatial_decisions(requests: Array, changes: Array) -> Dictionary:
	if requests.is_empty() or not _spatial_review.is_valid():
		return {}
	return _spatial_review.call(cursor(), requests, changes)

func persistable(value) -> bool:
	return Data.plain(value)

func missing() -> bool:
	return _log.fault == "missing_history"

func cursor() -> Dictionary:
	return preload("point.gd").make(run,now,_log.head)

func entry(seq: int) -> Dictionary:
	return _log.record(seq)

func point_at(at: int) -> Dictionary:
	if at < 0 or at > now:
		return {"status": "outside_time"}
	var seq: int = _log.at_time(at)
	if seq < 1:
		return {"status": "missing_basis"}
	return {"run": run, "seq": seq, "at": at}

func valid_point(cut: Dictionary) -> bool:
	if not live or cut.get("run") != run or not cut.get("at") is int or not cut.get("seq") is int:
		return false
	if cut.seq < 1 or cut.seq > _log.head or cut.at > now or cut.at < 0:
		return false
	return entry(cut.seq).get("at", now + 1) <= cut.at and (cut.seq == _log.head or entry(cut.seq + 1).get("at", -1) >= cut.at)

func interval(start: Dictionary, end: Dictionary) -> bool:
	return valid_point(start) and valid_point(end) and start.seq <= end.seq and start.at <= end.at

func row_at(id: String, cut: Dictionary) -> Dictionary:
	var row: Dictionary = _log.row(id, cut.seq)
	if cut.seq == _log.head:
		return row
	var path: Array = entry(cut.seq + 1).get("paths", {}).get(id, [])
	if not path.is_empty() and path.front().at < cut.at and cut.at < path.back().at:
		var sample := Track.interpolate(path, cut.at)
		row = row.duplicate()
		row.placement = Track.placement(sample)
		if sample.has("pose"):
			row.pose = sample.pose
	return row

func departure(id: String, cut: Dictionary) -> Dictionary:
	var seq: int = _log.version(id,"present")
	if seq<2 or seq>cut.seq: return {"error":"invalid_departure_version"}
	var event := entry(seq)
	if event.is_empty(): return {"error":"missing_history"}
	if event.patch.get(id,{}).get("present")!=false: return {"error":"invalid_departure_version"}
	for group in event.effects.values():
		if not group.get("intent") is Array: return {"error":"missing_departure_source"}
		if not group.intent.any(func(part): return id in part.get("retired",[])): continue
		var receipt := preload("departure.gd").read(group.intent,seq,event.at,_log,self)
		if not receipt.is_empty(): receipt.effect = group.ref.duplicate()
		return receipt
	return {"error":"missing_retirement"}

func moving_load(id: String,cut: Dictionary) -> Dictionary:
	if not valid_point(cut) or row_at(id,cut).get("kind")!="vehicle": return {"error":"expired_vehicle_basis"}
	var masses := preload("../spatial/structure_sweep.gd").moving_mass(_log.snapshot(cut.seq))
	if masses.has("error"): return masses
	var result: Dictionary = masses.roots.get(id,{})
	if result.is_empty() or null in result.members.values(): return {"error":"missing_carried_mass"}
	return {"mass":result.mass,"seq":cut.seq}

func location(id: String, cut: Dictionary) -> Dictionary:
	var frame := Transform3D.IDENTITY
	while not id.is_empty():
		var row := row_at(id, cut)
		if not row.get("present", false) or not row.has("placement"):
			return {}
		var link: Dictionary = row.placement
		frame = Transform3D(link.get("basis", Basis.IDENTITY), link.point) * frame
		id = link.get("host", "")
	return {"point": frame.origin, "basis": frame.basis}

# Old H1 seams carry a named axis. A breach lives in its original
# local frame and carries the span of the two non-normal dimensions.
func passage_view(source: Dictionary) -> Dictionary:
	if source.has("axis") or source.get("vehicle",false) or not source.has("region"): return source
	var gate := source.duplicate()
	var id: String = gate.get("key","")
	if id.ends_with("/x"): gate.axis = 2
	elif id.ends_with("/z"): gate.axis = 0
	elif collective!=null:
		var basis: Dictionary = collective.original_opening(gate)
		if not basis.is_empty():
			gate.axis = basis.axis
			gate.local = basis.local
			gate.original_frame = basis.frame
	return gate

func project(role: String, row: Dictionary) -> Dictionary:
	return _rules.projected(role, row)

func space(role: String, point: Dictionary) -> Dictionary:
	var cut := cursor() if point.is_empty() else point
	if not valid_point(cut):
		return {"status": "obsolete"}
	var out := {}
	for id in _log.snapshot(cut.seq):
		var row := row_at(id, cut)
		if row.present and row.has("placement"):
			out[id] = project(role, row)
	if missing():
		return {"status": "missing_basis"}
	return {"status": "ok", "point": cut.duplicate(), "version": _rules.versions[role], "entities": out}

func space_delta(role: String, after: Dictionary, through: Dictionary, limit: int) -> Dictionary:
	var end := cursor() if through.is_empty() else through
	if not interval(after, end) or limit < 0:
		return {"status": "invalid_interval"}
	var changes := []
	for seq in range(after.seq + 1, end.seq + 1):
		var event := entry(seq)
		if event.is_empty():
			return {"status": "missing_basis"}
		var cut := {"run": run, "seq": seq, "at": event.at}
		var entities := {}
		for id in event.patch:
			if project(role, event.patch[id]).is_empty() and not event.patch[id].has("passage"):
				continue
			var row := row_at(id, cut)
			if row.has("placement"):
				entities[id] = project(role, row) if row.present else {"present": false}
		if missing():
			return {"status": "missing_basis"}
		if not entities.is_empty():
			var paths := {}
			for id in event.paths:
				var path: Array = event.paths[id]
				paths[id] = Track.section(path, after.at, cut.at) if path.front().at < after.at else path.duplicate(true)
			changes.append({"point": cut, "entities": entities, "paths": paths})
			if limit > 0 and changes.size() >= limit and seq < end.seq:
				return {"status": "partial", "point": cut, "through": end, "changes": changes}
	if end.seq < _log.head and end.at > entry(end.seq).at:
		var following := entry(end.seq + 1)
		var partial_paths := {}
		var partial_entities := {}
		for id in following.get("paths", {}):
			var path: Array = following.paths[id]
			var begin_at: int = maxi(after.at, path.front().at)
			if begin_at < end.at and end.at < path.back().at:
				partial_paths[id] = Track.section(path, begin_at, end.at)
				partial_entities[id] = project(role, row_at(id, end))
		if not partial_entities.is_empty():
			changes.append({"point": end.duplicate(), "entities": partial_entities, "paths": partial_paths})
	if missing():
		return {"status": "missing_basis"}
	return {"status": "ok", "point": end.duplicate(), "through": end.duplicate(), "changes": changes}

func mail(role: String) -> Array:
	var items := []
	for delivery in _log.pending.values():
		if delivery.recipient == role:
			items.append(delivery.duplicate(true))
	return items

func matches_recovery(root: String, recovery: Dictionary) -> bool:
	var seq: int = _log.version(root,"hull")
	if seq<=0 or seq>_log.head: return false
	return entry(seq).get("patch",{}).get(root,{}).get("hull",{}).get("recovery")==recovery

func latest_placement(id: String) -> int:
	return _log.version(id,"placement")

func result(key: String) -> Dictionary:
	return _log.lookup(key)

func checkpoint() -> Dictionary:
	return {} if _open or not live else _log.checkpoint()

func reopen_sources() -> String:
	return _log.reopen_sources(self,now)

func recover(state: Dictionary, at: int, historical := false) -> String:
	var issue: String = _log.resume(state, at)
	if issue.is_empty() and not historical:
		for actor in _log.entities:
			var row: Dictionary = _log.entities[actor]
			for field in row:
				if not _rules.fields.get(field,{}).get("retired",false):
					continue
				if row[field]!=[] or _log.version(actor,field)>_log.version(actor,"origin"):
					return "unresolved_retired_fact/"+field
	if issue.is_empty():
		now = at
		live = true
	return issue

func close() -> void:
	_protection.clear()
	_issued_protection.clear()
	_withdrawal.clear()
	if fields!=null: fields.close()
	if flight!=null: flight.close()
	if collective!=null:
		collective.close()
	live = false
	running = false
	_issued.clear()
	_spatial_review = Callable()

func restore_facts(groups: Array) -> Dictionary:
	# Admission has already checked the source checkpoint. Record the
	# accepting owner's new facts without advancing the simulation clock.
	if not live or running or _open or groups.is_empty():
		return {}
	var patch := {}
	var receipts := {}
	var cut := cursor()
	for group in groups:
		var role: String = group.port.owner()
		if group.point!=cut or not issued(group.port) or not group.port.permits(self,group.subject,cut):
			return {}
		if group.edits.size()!=1 or not group.edits.has(group.subject) or patch.has(group.subject):
			return {}
		var row: Dictionary = row_at(group.subject,cut)
		if not row.get("present",false):
			return {}
		for field in group.edits[group.subject]:
			var descriptor: Dictionary = _rules.fields.get(field,{})
			var value = group.edits[group.subject][field]
			if not descriptor.get("restore_initial",false) or descriptor.owner!=role or row.has(field):
				return {}
			if not _rules.accepts(field,value,row.kind):
				return {}
		patch[group.subject] = group.edits[group.subject].duplicate(true)
		receipts[group] = {"status":"applied"}
	_log.append({"at":now,"patch":patch,"effects":{},"mail":[],"ack":[],"paths":{},"pulses":[]})
	return receipts

func changes(id: String, after: int, through: int) -> Array:
	return _log.changes(id, after, through)

func local_events(observer: String, since: int, radius: float, senses: Array, after: Dictionary, through: Dictionary, limit: int, precision: float, eyes: Dictionary) -> Dictionary:
	var query = Contacts.new(_log, run, observer, since,eyes)
	return query.page(after, through, senses, radius, precision, limit)

## E2 resolves an E2 exposure for a G3 source grant. Use the original pulse
## even after the emitting object has retired. No by-ID entity lookup.
func stimulus_source(port, observer: String, reference: Array, basis: Dictionary) -> Dictionary:
	if not issued(port) or not valid_point(basis):
		return {"status": "obsolete"}
	if reference.size() != 2 or not reference[0] is int or not reference[1] is int:
		return {"status": "invalid_reference"}
	if not port.exposed(reference, basis):
		return {"status": "forbidden"}
	var seq: int = reference[0]
	var index: int = reference[1]
	var event := entry(seq)
	if missing():
		return {"status": "missing_basis"}
	if event.is_empty() or index < 0 or index >= event.pulses.size():
		return {"status": "forbidden"}
	var pulse: Dictionary = event.pulses[index]
	# An addressed screen or earpiece can participate in this observer's
	# geometry query only. Somatic feedback never has an optical path.
	if pulse.kind == "body" or pulse.get("recipient",observer) != observer or basis.at < pulse.start or basis.at > pulse.end:
		return {"status": "forbidden"}
	var original: int = seq if basis.at == event.at else _log.at_time(basis.at)
	if pulse.has("site") and entry(pulse.site).get("at") == basis.at:
		original = pulse.site
	if missing():
		return {"status": "missing_basis"}
	if original != basis.seq or not port.allows_signal(self, observer, pulse.kind, basis, 0.0):
		return {"status": "forbidden"}
	var here := location(observer, basis)
	if missing() or here.is_empty():
		return {"status": "missing_basis"}
	var position := preload("../spatial/signal_path.gd").source(pulse,basis.at)
	var origin: Vector3 = here.point
	if (pulse.has("motion") or pulse.has("collision")) and pulse.kind=="light":
		var eye = port.eye(self,row_at(observer,basis).get("pose"))
		if eye==null: return {"status":"missing_basis"}
		origin += here.basis*eye
	var distance: float = origin.distance_to(position)
	if distance > pulse.radius or not port.allows_signal(self, observer, pulse.kind, basis, distance):
		return {"status": "forbidden"}
	return {"status": "ok", "source": {"basis": basis.duplicate(), "sense": pulse.kind, "position": position}}

# E5 can retrieve just its recorded measurement at the supplied effect.
func measurement(item: String, effect: Array, key: String) -> Dictionary:
	var group: Dictionary = _log.effect(effect)
	for part in group.get("intent",[]):
		if part.owner == "E5" and part.subject == item:
			for sample in part.record.get("measurements",[]):
				if sample.key == key and sample.has("value"):
					return sample.duplicate(true)
	return {}

# Owner checkpoint validation. No historical record or scene query leaves E2.
func confirms_motion(actor: String, item: Dictionary) -> bool:
	if not item.get("effect") is Array or not item.get("root") is Array:
		return false
	var cut := {"run": run, "seq": item.get("seq"), "at": item.get("to")}
	if not valid_point(cut):
		return false
	var group: Dictionary = _log.effect(item.effect)
	if group.is_empty() or group.root != item.root or item.effect[0] > cut.seq or _log.effect(item.root).is_empty():
		return false
	for part in group.intent:
		if part.paths.has(actor):
			return true
		if part.owner!="E3": continue
		var work: String = item.get("trace",{}).get("action","")
		var record: Dictionary = part.record
		if record.get("outward")=="interaction" and record.get("work")==work and item.to==record.to:
			if record.phase in ["start","exchange"] and group.get("physical",{}).get("stopped","") not in ["","blocked","stopped","unpowered"]: continue
			if actor in record.team or actor in record.get("replaced",[]): return true
		var closed: Dictionary = record.get("released_controls",{}).get(work,{})
		if closed.get("to")==item.to and actor in closed.get("team",[]): return true
	return false

func requires_review(role: String, patches: Dictionary) -> bool:
	if not _policy[role].get("spatial_writes", false):
		return false
	for id in patches:
		var row: Dictionary = _log.entities.get(id, {})
		if patches[id].has("geometry") and row.get("kind")=="component": return true
		if patches[id].has("placement") and row.get("geometry", {}).get("physical", false):
			return true
	return false

func project_space(row: Dictionary) -> Dictionary:
	for role in _policy:
		if _policy[role].get("spatial", false):
			return project(role, row)
	return {}

# Each source carries only committed founder fields across battles. Reverse links,
# reservations, leases, permissions and messages never cross this boundary.
func reserved_slots(port) -> Array:
	if not issued(port) or port.owner()!="D2": return []
	var result := []
	for id in _log.entities:
		var row: Dictionary = _log.entities[id]
		if row.present and not row.get("reservation",{}).is_empty() and port.permits(self,id,cursor()):
			result.append(id)
	return result

func origin_ids(owner: String) -> Array:
	var ids := []
	for id in _log.entities:
		if _log.entities[id].origin==owner: ids.append(id)
	return ids

func export_origins(owners: Array) -> Dictionary:
	if _open or not live:
		return {}
	var out := {}
	for owner in owners:
		if _rules.founders.has(owner):
			out[owner] = {}
	for id in _log.entities:
		var row: Dictionary = _log.entities[id]
		if not row.present or not out.has(row.origin):
			continue
		var target := {"kind":row.kind}
		for field in _rules.founders[row.origin][row.kind].fields:
			if row.has(field):
				target[field] = Data.copy(row[field])
		out[row.origin][id] = target
	return out

func derived_from(source: String, cut: Dictionary) -> Array:
	var out := []
	if not valid_point(cut):
		return out
	var snapshot: Dictionary = _log.snapshot(cut.seq)
	for id in snapshot:
		var row: Dictionary = snapshot[id]
		if row.present and row.get("parent_source","")==source:
			out.append(id)
	return out
# W15. Read an immutable offer from exactly one issuer in the confirmed
# group. Caller-declared branches, amounts or processed layers confer no rights.
func vehicle_models(cut := {}) -> Dictionary:
	var vehicles := {}
	for id in _log.entities:
		var row: Dictionary = _log.entities[id]
		if row.get("kind")!="vehicle": continue
		if not cut.is_empty(): row = row_at(id,cut)
		if row.get("present",false): vehicles[id] = row.hull.model
	return vehicles

func flight_basis(cut: Dictionary, through: int) -> Dictionary:
	if not running or cut!=cursor() or collective==null: return {"error":"expired_flight_basis"}
	var motion: Dictionary = collective.moving_members(cut,through)
	if motion.has("error"): return motion
	return _populate_scene(motion,cut)

# Private, at the evidence boundary only. Never grants future motion.
func field_snapshot(cut: Dictionary) -> Dictionary:
	if not live or cut!=cursor() or collective==null: return {"error":"missing_field_cut"}
	return _populate_scene({"at":cut.at,"paths":{}},cut)

func _populate_scene(motion: Dictionary,cut: Dictionary) -> Dictionary:
	var live_ids := {}
	for id in _log.entities:
		var entity: Dictionary = _log.entities[id]
		if entity.get("present",false) and entity.has("placement") and entity.has("geometry"):
			live_ids[id] = entity.kind
	motion.vehicles = vehicle_models()
	motion.entities = live_ids
	motion.cut = cut.duplicate()
	return motion

func confirmed_release(reference: Array, slot: String) -> Dictionary:
	var entry: Dictionary = _log.effect(reference)
	return entry.get("releases",{}).get(slot,{}).duplicate(true)

func entitlement(reference: Array, slot: String, role: String) -> Dictionary:
	return _issued_portion(reference,slot,role,false)

# A closed H3 contribution can attest a receipt from before layer tracking.
# Never return this form to the live entitlement operation.
func prior_contact(reference: Array,slot: String) -> Dictionary:
	if running: return {}
	return _issued_portion(reference,slot,"H3",true)

func _issued_portion(reference: Array,slot: String,role: String,prior: bool) -> Dictionary:
	var result := {}
	var entry: Dictionary = _log.effect(reference)
	if entry.get("physical",{}).has("stopped"): return {}
	var issued_output: Dictionary = entry.get("releases",{}).get(slot,{})
	if not issued_output.is_empty():
		return issued_output.duplicate(true) if role==issued_output.delegate else {}
	for part in entry.get("intent",[]):
		var offer: Dictionary = part.get("record",{}).get("issues",{}).get(slot,{})
		if offer.is_empty():
			continue
		if not result.is_empty() or not _policy.get(part.owner,{}).get("issue",false) or offer.get("delegate")!=role:
			return {}
		if offer.get("amount",0)<=0 or offer.get("unit","")=="" or offer.get("kind","")=="" or not offer.get("until") is int:
			return {}
		if offer.has("coverage") and part.owner!="E5" and not part.record.has("parent"):
			return {}
		result = offer.duplicate(true)
		result.subject = part.subject
		if part.owner in ["H4","E5"] and result.has("residual"):
			result = _returned(part,result,slot,role,entry.intent,prior,reference[0])
			if result.is_empty(): return {}
	return result

# A continuation carries only exclusions proven by the exact delivery the
# recipient acknowledged. An arbitrary contact record cannot mint one.
func _returned(part: Dictionary, result: Dictionary, slot: String, role: String, contributions: Array, prior: bool, published: int) -> Dictionary:
	var original: Dictionary = result.get("residual",{})
	if slot!=JSON.stringify([part.subject,original.get("key"),original.get("share")]): return {}
	for seq in part.sources:
		for letter in entry(seq).get("mail",[]):
			if letter.id not in part.ack or letter.from!=role or letter.subject!=part.subject or letter.recipient!=part.owner: continue
			var data: Dictionary = letter.data
			if data.get("allocation")!=original.key or data.get("share")!=original.share: continue
			if seq>=published or entry(published).ack.count(letter.id)!=1: return {}
			if result.exit!=data.basis.get("exit") or result.amount>data.basis.work or result.until!=data.until: return {}
			if result.unit!=data.unit or result.kind!=data.kind: return {}
			if prior:
				if data.has("incident") or data.has("continuous") or data.has("fragment"): return {}
				return result
			if not data.has_all(["incident","continuous","coverage"]): return {}
			if role=="H5":
				if preload("measure.gd").units(result.amount,data.quantum)<=0: return {}
				result.quantum = data.quantum
				result.profile = data.profile
			if data.has("fragment"): result.fragment = data.fragment
			result.incident = data.incident.duplicate(true)
			result.continuous = data.continuous.duplicate()
			result.layers = data.coverage.duplicate(true)
			if part.owner=="H4":
				for device in contributions:
					if device.owner!="E5": continue
					var stamp: Dictionary = device.record.get("protection",{}).get("processed",{}).get(slot,{})
					if stamp.is_empty(): continue
					if stamp.item!=device.subject or stamp.at!=letter.at or stamp.subject!=part.subject or data.zone not in stamp.zones: return {}
					var layer := stamp.duplicate(true)
					layer.face = JSON.stringify([part.subject,data.zone])
					if layer.face not in result.continuous: return {}
					layer.parent = data.parent
					layer.portion = data.share
					result.layers[JSON.stringify([layer.face,layer.item])] = layer
			if result.has("coverage"):
				var proof: Dictionary = result.coverage
				if proof.item!=part.subject or proof.parent!=data.parent or proof.portion!=data.share or proof.at!=letter.at: return {}
				if proof.face!=data.basis.face or proof.face!=JSON.stringify([part.subject,data.zone,proof.epoch]): return {}
				if proof.point!=result.exit or proof.zones.any(func(zone):return zone not in data.basis.worn): return {}
				result.layers[proof.face] = proof
				result.erase("coverage")
			return result
	return {}

func permits_exit(role: String, row: Dictionary) -> bool:
	return row.get("origin") == role and row.kind in _policy.get(role,{}).get("exit",[])

func practice_record(reference: Array, cut: Dictionary) -> Dictionary:
	if reference.size()!=2 or not reference[0] is int or reference[0]<=1 or reference[0]>cut.seq:
		return {}
	var group: Dictionary = _log.effect(reference)
	if group.is_empty() or group.get("physical",{}).has("stopped"):
		return {}
	var entry_at: int = entry(reference[0]).at
	for part in group.intent:
		if part.owner!="E3" or not part.record.has("practice_work"):
			continue
		var work: Dictionary = part.record.practice_work
		if not work.get("branch") is String or work.branch.is_empty() or not work.get("method") is Dictionary or not work.get("context") is Dictionary or not work.get("us") is int or work.us<=0:
			return {}
		if not group.intent.any(func(item): return item.owner==("H3" if work.method.family=="vehicle" else "E5")):
			continue
		var prior := {"run":cut.run,"seq":reference[0]-1,"at":entry_at}
		var actor_row := row_at(part.subject,prior)
		if actor_row.get("kind")!="person" or not actor_row.get("present",false):
			return {}
		return {"actor":part.subject,"person":actor_row.identity,"at":entry_at,"method":work.method.duplicate(true),
			"branch":work.branch,"step":work.get("step",-1),"context":work.context.duplicate(),"work_us":work.us}
	return {}

func action_receipt(caller: String, query: Dictionary) -> bool:
	var ref: Array = query.get("effect",[])
	var group: Dictionary = _log.effect(ref)
	if group.is_empty(): return false
	if caller=="B2":
		for pulse in entry(ref[0]).pulses:
			if pulse.effect!=ref or pulse.get("recipient",query.actor)!=query.actor: continue
			if pulse.data.get(query.field)==query.link: return true
			if query.field!="action_trace" or not query.link.has("unresponsive"): continue
			var original: Dictionary = query.link.duplicate(true)
			original.erase("unresponsive")
			if pulse.data.get("action_trace")!=original or not pulse.data.has("examined"): continue
			var sign: Dictionary = pulse.data.get("examination",{}).get("unresponsive",{})
			if sign.get("value") is String and query.link.unresponsive=={"subject":pulse.data.examined,"finding":sign.value}: return true
		return false
	var interrupted: bool = group.get("physical",{}).has("stopped")
	for part in group.intent:
		var fact: Dictionary = part.get("record",{})
		if caller=="D2" and part.owner=="D2" and part.subject==query.slot:
			return fact.get("issued_seat")==query.grant
		if caller=="D1" and part.owner=="E5" and fact.has("authorization") and fact.has("stage") and fact.get("expense")==query.attempt:
			return not interrupted and fact.get("cost")==query.charge and fact.stage.get("cost")==query.charge
		if part.owner!="E3": continue
		if caller=="D1":
			if fact.get("expense")!=query.attempt: continue
			if query.has("exchange"):
				if interrupted: continue
				var exchange: Dictionary = query.exchange
				if part.subject!=exchange.patient or part.edits.get(exchange.patient,{}).get("carriers")!=exchange.new:
					return false
				var prior: Dictionary = _log.row(exchange.patient,ref[0]-1)
				if prior.get("carriers")!=exchange.old or entry(ref[0]).get("at")!=exchange.to:
					return false
				for key in exchange:
					if fact.get(key)!=exchange[key]: return false
			if query.charge>0 and (interrupted or fact.get("debit",0)!=query.charge): return false
			return true
		if caller!="E3" or fact.get("work")!=query.work: continue
		if query.has("stopped"): return interrupted or fact.get("stopped",false)
		if interrupted: return false
		if query.has("step") and fact.get("index",fact.get("step"))!=query.step: continue
		if query.has("charge") and fact.get("debit")!=query.charge: continue
		if query.has("practice") and fact.has("practice_work")!=query.practice: continue
		if query.has("preparation") and fact.get("preparation",{})!=query.preparation: continue
		if query.has("preparation_payments") and (fact.get("preparation_payments",[])!=query.preparation_payments or fact.get("to")!=query.finished): continue
		if query.has("team") and fact.get("participants")!=query.team: continue
		if query.has("purpose"):
			if fact.get("method")!=query.method or fact.get("phase")!=query.phase: continue
			var drawn := 0
			for supply in group.intent:
				if supply.owner!="E5" or supply.record.get("purpose")!=query.purpose: continue
				for amount in supply.record.get("lots",{}).values(): drawn += amount
			if drawn!=query.charge: return false
		var required: String = query.get("owner","")
		if required!="" and not group.intent.any(func(p): return p.owner==required): return false
		return true
	return false

func paid_step(effect: Array,watch: Dictionary,stage: Dictionary,expense: String,lease: int,historical := false) -> bool:
	if historical:
		if effect.size()!=2 or entry(effect[0]).get("at")!=stage.due or stage.due>now: return false
	elif not running or now!=stage.due: return false
	for item in _log.effect(effect).get("intent",[]):
		if item.owner!="E5" or item.subject!=watch.item: continue
		var proof: Dictionary = item.record
		if proof.get("authorization")!=watch.activation or proof.get("stage")!=stage: continue
		return proof.get("expense")==expense and proof.get("lease")==lease and proof.get("cost")==stage.cost
	return false

func emission(ref: Array, cut: Dictionary) -> Dictionary:
	if ref.size()!=2 or not ref[0] is int or ref[0]<=1 or ref[0]>cut.seq: return {}
	var effect: Dictionary = _log.effect(ref)
	var outputs: Dictionary = effect.get("releases",{})
	if outputs.size()!=1 or effect.get("physical",{}).has("stopped"): return {}
	var issued: Dictionary = outputs.values().front()
	if issued.delegate!="H5": return {}
	return {"effect":ref.duplicate(),"action":issued.action.duplicate(),"step":issued.ordinal,"method":issued.method,"at":issued.at}
