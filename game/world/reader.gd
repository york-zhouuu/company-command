extends RefCounted
## A grant is issued by the composition root, not by the caller. Gameplay
## receives copies. The projection scope expires on revocation or run change.
const Contribution = preload("proposal.gd")
const Value = preload("contract.gd")
var _origin: WeakRef
var _name: String
var _grant: Dictionary
var _revoked := false
var _exposures := {}

func _init(world, name: String, scope: Dictionary) -> void:
	_origin = weakref(world)
	_name = name
	_grant = scope.duplicate(true)

func owner() -> String:
	return _name

func revoke() -> void:
	_revoked = true
	_exposures.clear()
	var world = _origin.get_ref()
	if world != null:
		world.release(get_instance_id())

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _origin != null:
		revoke()

func valid(world) -> bool:
	return not _revoked and world != null and _origin.get_ref() == world and world.live \
		and world.now <= _grant.get("until", world.now) \
		and (not _grant.has("observer") or world.subject_present(_grant.observer))

func cursor() -> Dictionary:
	var world = _origin.get_ref()
	return world.cursor() if valid(world) else {"status": "obsolete"}

func at_time(at: int) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world) or at < _grant.get("since", 0):
		return {"status": "forbidden"}
	return world.point_at(at)

func _visible(world, id: String, at: Dictionary) -> bool:
	if at.at < _grant.get("since", 0):
		return false
	if _grant.has("ids") and not _grant.ids.has(id):
		return false
	if _grant.has("observer"):
		if _grant.observer == id:
			return not _grant.has("filter") or _grant.filter.call(id, at.duplicate())
		if _grant.get("self_only", false) or not _grant.has("range"):
			return false
		var a: Dictionary = world.location(_grant.observer, at)
		var b: Dictionary = world.location(id, at)
		if a.is_empty() or b.is_empty() or a.point.distance_to(b.point) > _grant.range:
			return false
	if _grant.has("filter") and not _grant.filter.call(id, at.duplicate()):
		return false
	return true

func permits_message(group,part,cut: Dictionary) -> bool:
	if not _grant.has("message"): return true
	var m: Dictionary = _grant.message
	return group.key==m.group and part.point==m.point and cut==m.point and part.letters==m.letters and part.edits.is_empty() and part.entries.is_empty() and part.pulses.is_empty() and part.acks.is_empty() and part.births.is_empty() and part.contacts.is_empty()

func permits(world, id: String, at: Dictionary) -> bool:
	return valid(world) and world.valid_point(at) and _visible(world, id, at)

func read(id: String, fields: Array, point: Dictionary = {}) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world):
		return {"status": "obsolete"}
	var cut: Dictionary = world.cursor() if point.is_empty() else point
	if not world.valid_point(cut):
		return {"status": "obsolete"}
	if not _visible(world, id, cut):
		return {"status": "forbidden"}
	for name in fields:
		if not _grant.fields.has(name):
			return {"status": "forbidden"}
	var data: Dictionary = world.row_at(id, cut)
	if world.missing():
		return {"status": "missing_basis"}
	if not data.get("present", false):
		return {"status": "absent" if data.is_empty() else "retired", "point": cut}
	var projection: Dictionary = world.project(_name, data)
	var out := {}
	for name in fields:
		if projection.has(name):
			out[name] = projection[name]
	if _name=="E4" and out.has("passage"): out.passage = world.passage_view(out.passage)
	var accuracy: float = _grant.get("precision", 0.0)
	if accuracy > 0 and out.get("placement", {}).has("point"):
		out.placement.point = out.placement.point.snapped(Vector3.ONE * accuracy)
	return {"status": "present", "point": cut.duplicate(), "facts": out,
		"version": _grant.version, "precision": accuracy}

func changes(id: String, fields: Array, after: Dictionary, through: Dictionary = {}, limit: int = 256) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world):
		return {"status": "obsolete"}
	var end: Dictionary = world.cursor() if through.is_empty() else through
	if not world.interval(after, end) or limit < 1:
		return {"status": "invalid_interval"}
	if not _visible(world, id, after) or not _visible(world, id, end):
		return {"status": "forbidden"}
	for field in fields:
		if not _grant.fields.has(field):
			return {"status": "forbidden"}
	var items := []
	for index in world.changes(id, after.seq, end.seq):
		var event: Dictionary = world.entry(index)
		if event.is_empty():
			return {"status": "missing_basis"}
		if not event.patch.has(id):
			continue
		var cut := {"run": end.run, "at": event.at, "seq": index}
		if not _visible(world, id, cut):
			return {"status": "forbidden"}
		var changed := []
		for field in fields:
			if event.patch[id].has(field):
				changed.append(field)
		if changed.is_empty():
			continue
		var view := read(id, changed, cut)
		items.append({"point": cut, "status": view.status, "facts": view.get("facts", {})})
		if items.size() == limit and index < end.seq:
			return {"status": "partial", "point": cut, "through": end, "changes": items}
	return {"status": "ok", "point": end, "changes": items}

func spatial_snapshot(point: Dictionary = {}) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world) or not _grant.get("spatial", false):
		return {"status": "forbidden"}
	return world.space(_name, point)

func spatial_changes(after: Dictionary, through: Dictionary = {}, limit: int = 0) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world) or not _grant.get("spatial", false):
		return {"status": "forbidden"}
	return world.space_delta(_name, after, through, limit)

## after/through pin the publication page. The observer's grant limits the
## original exposure time even when the producer publishes later.
func stimuli(after: Dictionary, through: Dictionary, radius: float, senses: Array, limit: int = 128) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world):
		return {"status": "obsolete"}
	if not _grant.has("senses") or not is_finite(radius) or radius < 0 or radius > _grant.range:
		return {"status": "forbidden"}
	for sense in senses:
		if not _grant.senses.has(sense):
			return {"status": "forbidden"}
	if not world.interval(after, through) or limit < 1:
		return {"status": "invalid_interval"}
	var since: int = _grant.get("since", 0)
	if through.at < since or not _visible(world, _grant.observer, through):
		return {"status": "forbidden"}
	var page: Dictionary = world.local_events(_grant.observer, since, radius, senses, after, through, limit, _grant.precision,_grant.eyes)
	for item in page.get("items", []):
		if item.kind != "body":
			_exposures.get_or_add(item.ref[0], {})[item.ref[1]] = item.contacts.duplicate(true)
	return page

func eye(world,pose):
	return _grant.eyes.get(pose) if _origin.get_ref()==world else null

func release_stimuli(through_seq: int) -> void:
	for seq in _exposures.keys():
		if seq <= through_seq:
			_exposures.erase(seq)

func exposed(reference: Array, basis: Dictionary) -> bool:
	if reference.size() != 2:
		return false
	for span in _exposures.get(reference[0], {}).get(reference[1], []):
		if span.seq == basis.seq and span.from <= basis.at and basis.at <= span.to:
			return true
	return false

## Only the issuing world can resolve a source. This reader never hands an
## unrounded source coordinate to the owner of the perception port.
func allows_signal(world, observer: String, sense: String, at: Dictionary, distance: float) -> bool:
	return _grant.get("observer") == observer and sense in _grant.get("senses", []) \
		and permits(world, observer, at) and distance <= _grant.range

func request_exit(lead) -> bool:
	var world = _origin.get_ref()
	return valid(world) and world.request_exit(self,lead)

func deposit_exit(key: String, parts: Array) -> bool:
	var world = _origin.get_ref()
	return valid(world) and world.deposit_exit(self,key,parts)

func discard_exit(lead) -> void:
	var world = _origin.get_ref()
	if valid(world): world.discard_exit(self,lead)

func begin(event: String, subject: String, effect: String, basis: Dictionary, step := ""):
	if not valid(_origin.get_ref()) or not _grant.get("propose", false):
		return null
	return Contribution.new(self, event, subject, effect, step, basis)

func receipt(key: String) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world):
		return {"status": "obsolete"}
	var item: Dictionary = world.result(key)
	if item.is_empty() or not item.result.owners.has(_name):
		return {"status": "unknown"}
	return {"status": "applied", "seq": item.seq, "at": item.at,
		"physical":item.result.get("physical",{}).duplicate(true), "effect": item.result.ref.duplicate(), "root": item.result.root.duplicate()}

func inbox() -> Array:
	var world = _origin.get_ref()
	if not valid(world) or not _grant.get("receive", false):
		return []
	var available := []
	for item in world.mail(_name):
		if _visible(world, item.subject, world.cursor()):
			available.append(item)
	return available

func cause_at(seq: int) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world) or not _grant.get("evidence", false):
		return {"status": "forbidden"}
	var entry: Dictionary = world.entry(seq)
	if entry.is_empty():
		return {"status": "missing_basis"}
	var cut := {"run": world.run, "seq": seq, "at": entry.at}
	if cut.at < _grant.get("since", 0):
		return {"status": "forbidden"}
	var related := {}
	for id in entry.patch:
		if _visible(world, id, cut):
			var data: Dictionary = world.project(_name, entry.patch[id])
			if not data.is_empty():
				related[id] = data
	var causes := []
	for record in entry.effects.values():
		for part in record.intent:
			if _visible(world, part.subject, cut) and (related.has(part.subject) or not part.pulses.is_empty()):
				causes.append({"source": part.owner, "subject": part.subject, "references": part.sources.duplicate(), "causes":record.get("causes",[]).duplicate(true),
					"correction": part.correction, "basis": part.basis.duplicate(),
					"effect": record.ref.duplicate(), "root": record.root.duplicate(), "origin": part.origin.duplicate()})
	return {"status": "ok", "point": cut, "facts": related, "causes": causes, "version": _grant.version}

func accepting_input() -> bool:
	var world = _origin.get_ref()
	return valid(world) and world.accepting_receipts()

# Only E5 can recover its own measured inputs, never another owner's record.
func measurement(item: String, effect: Array, key: String) -> Dictionary:
	var world = _origin.get_ref()
	if _name != "E5" or not valid(world) or not _visible(world,item,world.cursor()):
		return {}
	return world.measurement(item,effect,key)

func confirmed(actor: String, item: Dictionary) -> bool:
	var world = _origin.get_ref()
	return valid(world) and _grant.get("motion_receipts", false) and world.confirms_motion(actor, item)

func position(id: String, point: Dictionary) -> Dictionary:
	if _grant.has("message"): return {"status":"forbidden"}
	var world = _origin.get_ref()
	if not _grant.fields.has("placement") or not permits(world, id, point):
		return {"status": "forbidden"}
	var pose: Dictionary = world.location(id, point)
	if pose.is_empty() or world.missing():
		return {"status": "missing_basis"}
	var accuracy: float = _grant.get("precision", 0.0)
	if accuracy > 0:
		pose.point = pose.point.snapped(Vector3.ONE * accuracy)
	return {"status": "ok", "pose": pose, "point": point.duplicate(), "precision": accuracy}

# W14. The recipient supplies only a pending id. Source and subject come
# from E2's publication. A new role or a different subject gets no lookup.
func delivered(id: String) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world) or not _grant.get("receive",false) or not _grant.get("evidence",false):
		return {}
	for item in world.mail(_name):
		if item.id != id or not item.has("branch") or not item.has("effect"):
			continue
		var cut := {"run":world.run,"seq":item.seq,"at":item.at}
		if item.from in ["H3","H5"] and item.data.get("type")=="impact" and item.data.has("allocation"):
			cut.seq = item.data.get("original",item.seq)
			if cut.seq>item.seq: return {}
		if not permits(world,item.subject,cut):
			return {}
		return {"cut":cut,"letter":item.duplicate(true)}
	return {}

# Historical access is restricted to the caller's existing projection and
# the last active point for a named, retired attendance.
func reserved_slots() -> Array:
	var world = _origin.get_ref()
	return world.reserved_slots(self) if valid(world) and "reservation" in _grant.fields else []

# Only E5 may close the stock ledger at the retirement commit. Keep
# containment and custody from the final instant of attendance.
func departing_equipment(id: String, fields: Array) -> Dictionary:
	if _name!="E5": return {"status":"forbidden"}
	var prior := last_present(id,fields)
	if not prior.has("departure"): return prior
	var world = _origin.get_ref()
	var at: Dictionary = prior.departure
	var final: Dictionary = world.row_at(id,{"run":world.run,"seq":at.seq,"at":at.at})
	for field in ["stock","service","lots"]:
		if field in fields and final.has(field): prior.facts[field] = final[field]
	return prior

func last_present(id: String, fields: Array) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world) or not _grant.get("evidence",false) or not permits(world,id,world.cursor()):
		return {"status":"forbidden"}
	var current := read(id,fields)
	if current.status!="retired":
		return current
	var receipt: Dictionary = world.departure(id,world.cursor())
	if not receipt.get("ids",{}).has(id): return {"status":"missing_basis"}
	var result := read(id,fields,{"seq":receipt.seq-1,"at":receipt.at,"run":world.run})
	if result.status=="present":
		result.departure = {"at":receipt.at,"seq":receipt.seq,"effect":receipt.effect}
	return result

# Presence changes only, bounded by the current grant. A recipient need
# not rescan every person's body on an unrelated publication.
func attendance_changes(after: int) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world) or "present" not in _grant.fields or not _grant.has("ids"):
		return {"error":"forbidden"}
	var changes := {}
	var end: Dictionary = world.cursor()
	for seq in range(after+1,end.seq+1):
		var event: Dictionary = world.entry(seq)
		if event.is_empty():
			return {"error":"missing_basis"}
		for id in event.patch:
			if event.patch[id].has("present") and _visible(world,id,end):
				changes[id] = event.patch[id].present
	return {"seq":end.seq,"changes":changes}
