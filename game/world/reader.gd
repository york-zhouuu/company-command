extends RefCounted
## A grant is issued by the composition root, not by the caller. Gameplay
## receives copies. The projection scope expires on revocation or run change.
const Contribution = preload("proposal.gd")
const Value = preload("contract.gd")
var _origin: WeakRef
var _name: String
var _grant: Dictionary
var _revoked := false

func _init(world, name: String, scope: Dictionary) -> void:
	_origin = weakref(world)
	_name = name
	_grant = scope.duplicate(true)

func owner() -> String:
	return _name

func revoke() -> void:
	_revoked = true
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

func stimuli(after: Dictionary, through: Dictionary, radius: float, senses: Array, limit: int = 128) -> Dictionary:
	var world = _origin.get_ref()
	if not valid(world) or not _grant.has("senses") or radius < 0 or radius > _grant.range or limit < 1:
		return {"status": "forbidden"}
	if not world.interval(after, through) or after.at < _grant.get("since", 0):
		return {"status": "invalid_interval"}
	for sense in senses:
		if not _grant.senses.has(sense):
			return {"status": "forbidden"}
	return world.local_events(_grant.observer, radius, senses, after, through, limit, _grant.get("precision", 0.0))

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
	return {"status": "applied", "seq": item.seq, "at": item.at}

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
			if related.has(part.subject):
				causes.append({"source": part.owner, "subject": part.subject, "references": part.sources.duplicate(),
					"correction": part.correction, "basis": part.basis.duplicate()})
	return {"status": "ok", "point": cut, "facts": related, "causes": causes, "version": _grant.version}

func position(id: String, point: Dictionary) -> Dictionary:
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
