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

func structural_history(seq: int, ids: Array, exact: bool, playback: bool) -> Dictionary:
	if not live or (running and playback) or seq<=0 or seq>_log.head:
		return {"status":"unavailable"}
	return preload("structure_history.gd").project(_log,now,seq,ids,exact,playback)

func register_physics(role: String, solver, catalog, precision: float) -> void:
	if not running and collective==null and _policy.get(role,{}).get("collective",false):
		collective = preload("physical_cut.gd").new(_log,catalog,role,solver,access,precision)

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

func publish(groups: Array) -> Dictionary:
	if not _open or not running:
		var denied := {}
		for group in groups:
			denied[group] = {"status": "closed"}
		return denied
	return Publication.new(self, _log, _rules).settle(groups)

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
			if project(role, event.patch[id]).is_empty():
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

func latest_placement(id: String) -> int:
	return _log.version(id,"placement")

func result(key: String) -> Dictionary:
	return _log.lookup(key)

func checkpoint() -> Dictionary:
	return {} if _open or not live else _log.checkpoint()

func recover(state: Dictionary, at: int) -> String:
	var issue: String = _log.resume(state, at)
	if issue.is_empty():
		now = at
		live = true
	return issue

func close() -> void:
	if collective!=null:
		collective.close()
	live = false
	running = false
	_issued.clear()
	_spatial_review = Callable()

func changes(id: String, after: int, through: int) -> Array:
	return _log.changes(id, after, through)

func local_events(observer: String, since: int, radius: float, senses: Array, after: Dictionary, through: Dictionary, limit: int, precision: float) -> Dictionary:
	var query = Contacts.new(_log, run, observer, since)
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
	var distance: float = here.point.distance_to(pulse.point)
	if distance > pulse.radius or not port.allows_signal(self, observer, pulse.kind, basis, distance):
		return {"status": "forbidden"}
	return {"status": "ok", "source": {"basis": basis.duplicate(), "sense": pulse.kind, "position": pulse.point}}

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
func entitlement(reference: Array, slot: String, role: String) -> Dictionary:
	var result := {}
	var entry: Dictionary = _log.effect(reference)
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
	return result

func permits_exit(role: String, row: Dictionary) -> bool:
	return row.get("origin") == role and row.kind in _policy.get(role,{}).get("exit",[])

func action_receipt(caller: String, query: Dictionary) -> bool:
	var ref: Array = query.get("effect",[])
	var group: Dictionary = _log.effect(ref)
	if group.is_empty(): return false
	if caller=="B2":
		for pulse in entry(ref[0]).pulses:
			if pulse.effect!=ref or pulse.get("recipient",query.actor)!=query.actor: continue
			if pulse.data.get(query.field)==query.link: return true
		return false
	var interrupted: bool = group.get("physical",{}).has("stopped")
	for part in group.intent:
		var fact: Dictionary = part.get("record",{})
		if caller=="D2" and part.owner=="D2" and part.subject==query.slot:
			return fact.get("issued_seat")==query.grant
		if part.owner!="E3": continue
		if caller=="D1":
			if fact.get("expense")!=query.attempt: continue
			if query.charge>0 and (interrupted or fact.get("debit",0)!=query.charge): return false
			return true
		if caller!="E3" or fact.get("work")!=query.work: continue
		if query.has("stopped"): return interrupted or fact.get("stopped",false)
		if interrupted: return false
		if query.has("step") and fact.get("index",fact.get("step"))!=query.step: continue
		if query.has("charge") and fact.get("debit")!=query.charge: continue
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
