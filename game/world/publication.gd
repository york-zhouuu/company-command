extends RefCounted
## Stage every independent group against the same committed input. A collision
## refuses the contending groups, never a winner chosen by iteration order.
const Track = preload("trajectory.gd")
const Releases = preload("releases.gd")
const Data = preload("contract.gd")
var _log
var _rules
var _world
var _claims := {}
var _conflicts := {}
var _changes := {}
var _answers := {}
var _physical = null
var _joint = {}
var _flights := []

func _reached(prediction: Dictionary) -> Dictionary:
	var paths := {}
	var final := {}
	for group in _changes:
		if _conflicts.has(group): continue
		var batch: Dictionary = _changes[group]
		paths.merge(batch.paths)
		var effective: Dictionary = preload("physical_cut.gd").earned(batch) if prediction.get("interruptions",{}).has(group) else batch.patch
		for id in effective:
			var state: Dictionary = _world.project_space(effective[id])
			if state.has("placement") and effective[id].get("service",{}).has("epoch"):
				state.installation_epoch = effective[id].service.epoch
			if not state.is_empty(): final.get_or_add(id,{}).merge(state,true)
	if prediction.has("draft"):
		var local = prediction.draft
		paths.merge(local.transit)
		# H2 edits, fractures and births are consequences of this same
		# joint cut. They become contact candidates after publication.
	return {"paths":paths,"final":final}

# Movement is settled on the material that preceded the incoming contact.
# The response can stop a transfer, never erase the reached prefix.
func _flight_cut() -> String:
	if _world.flight==null or not _world.flight.active(): return ""
	var preview: Dictionary = _world.collective.compose(_world.cursor(),_changes,_conflicts)
	if preview.has("error"): return preview.error
	var reached := _reached(preview)
	var resolved: Dictionary = _world.flight.resolve(_world.cursor(),reached)
	if resolved.has("error"): return resolved.error
	_flights = resolved.groups
	for group in _flights:
		var issue := _prepare(group)
		if issue!="" or not _changes.has(group) or _conflicts.has(group):
			return issue if issue!="" else "conflicting_flight"
	return ""

func _cohere() -> String:
	if _world.collective==null:
		return ""
	_joint = _world.collective.compose(_world.cursor(),_changes,_conflicts)
	if _joint.has("error"):
		return _joint.error
	if _world.fields!=null and _world.fields.approaching(_world.cursor()):
		var coverage: String = _world.fields.confirm_reached(_reached(_joint).paths)
		if coverage!="": return coverage
	if _world.flight!=null:
		var response: String = _world.flight.materialize(_changes,_joint)
		if response!="": return response
	if _joint.has("draft"):
		_physical = _joint.draft
		var issue = _prepare(_physical)
		if not issue.is_empty(): return issue
		if _conflicts.has(_physical) or not _changes.has(_physical): return "conflicting_physical_authority"
		_changes[_physical].spatial = {_physical.key:_joint.proof}
	for group in _joint.get("interruptions",{}):
		# Keep the portion already travelled. A reservation redemption and
		# the final host transition require a successful landing.
		var batch: Dictionary = _changes[group]
		var reached := preload("physical_cut.gd").earned(batch)
		batch.patch = reached
		batch.entries.clear()
		if _joint.get("cancellations",{}).has(group):
			# Retain real prior effort and contact even if the requested control failed.
			batch.pulses = batch.pulses.filter(func(p):return preload("physical_cut.gd").retained_signal(_joint.cancellations[group],p,_world.now))
		else: batch.pulses.clear()
		# No acceptance or contextual report for an unachieved transfer.
		batch.mail.clear()
		batch.ack.clear()
		batch.links.clear()
		for id in reached:
			batch.links[id] = true
	# Interruption can remove a host transition after the original batches
	# passed the relation check. Resolve that joint dependency before commit.
	var preview := {}
	var links := {}
	for group in _changes:
		if _conflicts.has(group):
			continue
		var staged: Dictionary = _changes[group]
		links.merge(staged.links)
		for id in staged.patch:
			preview.get_or_add(id,{}).merge(staged.patch[id])
	return _world.relations.apply(_log.entities,preview,links)

func _init(world, history, rules) -> void:
	_world = world
	_log = history
	_rules = rules

func _claim(group, resource: Array) -> void:
	var name := JSON.stringify(resource)
	if _claims.has(name) and _claims[name] != group:
		_conflicts[group] = true
		_conflicts[_claims[name]] = true
	else:
		_claims[name] = group

func _owned(group, part, id: String) -> bool:
	return part.port.permits(_world, id, part.point) and part.port.permits(_world, id, _world.cursor()) and _log.entities.get(id, {}).get("present", false)

func _edit(group, staged: Dictionary, id: String, field: String, value) -> String:
	if not staged.patch.has(id):
		staged.patch[id] = {}
	if staged.patch[id].has(field):
		return "duplicate_write"
	staged.patch[id][field] = value
	staged.touches.append([id, field])
	return ""

static func envelope(group: String,role: String,subject: String,part: int,portion: int,letter: Dictionary,seq: int,at: int) -> Dictionary:
	var id := JSON.stringify([group,role,letter.recipient,portion])
	return {"id":id,"subject":subject,"from":role,"recipient":letter.recipient,
		"part":part,"portion":portion,"data":letter.data,"seq":seq,"at":at}

func _prepare_part(group, part, staged: Dictionary) -> String:
	var role: String = part.port.owner()
	if not part.port.permits_message(group,part,_world.cursor()): return "expired_delivery"
	if not _world.issued(part.port) or not part.port.permits(_world, part.subject, part.point) or not part.port.permits(_world, part.subject, _world.cursor()):
		return "obsolete"
	if not part.contacts.is_empty() or not part.footprint.is_empty():
		if not _world.physical_source(role):
			return "forbidden_contact"
		for packet in part.contacts:
			if not _owned(group,part,packet.target) or not _log.entities[packet.target].get("structure",{}).has("pieces"):
				return "missing_material"
			if packet.action.has("heating") and (role!="H5" or _world.fields==null or not _world.fields.owns(part)):
				return "invalid_heating_issuer"
			if packet.action.has("projectile") and (role!="H5" or not _world.partitioned(part.port)): return "invalid_material_issuer"
			if not _world.collective.accepts(packet,role,part.key,part.subject,_world.cursor()):
				return "invalid_contact"
			if _log.version(packet.target,"structure")>part.point.seq:
				return "stale_contact"
		for sample in part.footprint:
			if not part.transit.has(part.subject) or sample.at!=_world.now or not _owned(group,part,sample.part):
				return "invalid_footprint"
	if _world.collective_owner(role) and group!=_physical:
		return "unbound_physical_authority"
	if not part.error.is_empty():
		return part.error
	if part.valid_until >= 0 and part.valid_until < _world.now:
		return "expired"
	var transient: bool = not part.pulses.is_empty() and not part.sources.is_empty() and part.edits.is_empty() and part.entries.is_empty() and part.letters.is_empty()
	if not transient and not _owned(group, part, part.subject) and not part.births.has(part.subject) and not (group==_physical and group.births.has(part.subject)) and part.acks.is_empty() and not _world.independent_origin(part):
		return "missing_subject"
	if part.record.has("issues") and not _world.partitioned(part.port) and role not in ["E5","H4"]:
		return "unissued_quantity"
	if not part.correction.is_empty():
		var original: Dictionary = _log.lookup(part.correction)
		if original.is_empty() or not original.result.owners.has(role) or not part.sources.has(original.seq):
			return "invalid_correction"
	for seq in part.sources:
		if seq < 1 or seq > part.point.seq:
			return "invalid_cause"
	var source: Array = part.origin
	if source.is_empty() and part.inherited and not part.pulses.is_empty():
		var prior: Dictionary = _log.record(part.sources.front())
		if prior.is_empty():
			return "missing_basis"
		if part.sources.size() != 1 or prior.effects.size() > 1:
			return "ambiguous_cause"
		if prior.effects.size() == 1:
			source = prior.effects.values().front().ref
	if not source.is_empty():
		var parent: Dictionary = _log.effect(source)
		if parent.is_empty() or not part.sources.has(source[0]):
			return "missing_basis" if _world.missing() else "invalid_cause"
		if staged.has("root") and staged.root != parent.root:
			return "conflicting_origins"
		staged.root = parent.root
	for id in part.dependencies:
		if not _owned(group, part, id):
			return "obsolete"
		for field in part.dependencies[id]:
			if not _rules.readers[role].has(field):
				return "forbidden"
			if _log.version(id, field) > part.point.seq:
				return "stale_condition"
	for item in part.watched:
		if not _owned(group, part, item[0]) or not _rules.readers[role].has(item[1]):
			return "forbidden"
		if _log.entry_version(item[0], item[1], item[2]) > part.point.seq:
			return "stale_condition"
	for id in part.births:
		if not part.port.permits(_world, id, part.point) or _log.entities.has(id) or staged.patch.has(id):
			return "identity_conflict"
		var data: Dictionary = part.births[id]
		var failure: String = _world.validate_birth(role, id, data, false)
		if not failure.is_empty():
			return failure
		staged.patch[id] = data.duplicate(true)
		staged.patch[id].present = true
		staged.patch[id].origin = role
		staged.touches.append([id, "present"])
	for id in part.retired:
		if not _owned(group, part, id) or not _world.permits_exit(role, _log.entities[id]):
			return "forbidden"
		for field in _log.entities[id]:
			if _log.version(id, field) > part.point.seq:
				return "stale_target"
		if not _edit(group, staged, id, "present", false).is_empty():
			return "duplicate_retirement"
	for id in part.edits:
		if not _owned(group, part, id):
			return "missing_target"
		for name in part.edits[id]:
			var rule: Dictionary = _rules.fields.get(name, {})
			if rule.get("indexed", false) or not rule.get("writers", []).has(role):
				return "forbidden"
			var value = part.edits[id][name]
			var current: Dictionary = _log.entities[id]
			if not _rules.accepts(name, value, current.kind):
				return "invalid_value"
			if rule.has("authorize") and not rule.authorize.call(role, current, value, staged.owners):
				return "not_authorized"
			if _log.version(id, name) > part.point.seq:
				return "stale_target"
			var failure := _edit(group, staged, id, name, value)
			if not failure.is_empty():
				return failure
	for id in part.entries:
		if not _owned(group, part, id):
			return "missing_target"
		for field in part.entries[id]:
			var descriptor: Dictionary = _rules.fields.get(field, {})
			if not descriptor.get("indexed", false) or not descriptor.writers.has(role):
				return "forbidden"
			if not staged.entries.has(id):
				staged.entries[id] = {}
			if not staged.entries[id].has(field):
				staged.entries[id][field] = {}
			for name in part.entries[id][field]:
				if _log.entry_version(id, field, name) > part.point.seq:
					return "stale_target"
				if staged.entries[id][field].has(name):
					return "duplicate_write"
				staged.entries[id][field][name] = part.entries[id][field][name]
				staged.touches.append([id, field, name])
	for id in part.transit:
		var path: Array = part.transit[id]
		if (path.front().at < part.point.at and group!=_physical) or path.back().at != _world.now or not part.edits.get(id, {}).has("placement"):
			return "invalid_interval"
		staged.paths[id] = path
	for i in part.pulses.size():
		var pulse: Dictionary = part.pulses[i].duplicate(true)
		if pulse.id.is_empty() or (pulse.has("recipient") and not _owned(group, part, pulse.recipient)):
			return "invalid_stimulus"
		if pulse.has("touch"):
			var touch: Dictionary = part.record.get("touches",{}).get(pulse.get("recipient"),{})
			if role!="E3" or pulse.kind!="body" or touch.is_empty() or touch!=pulse.touch or touch.actor!=pulse.recipient or touch.get("at")!=part.point.at or touch.get("seq")!=part.point.seq or not touch.relative is Vector3:
				return "unconfirmed_contact"
		if pulse.has("collision") and (role!="H5" or not _world.partitioned(part.port) or not part.record.has("meetings")): return "unmeasured_collision"
		var passage: bool = group in _flights and part==group and part.record.has("passage")
		if (pulse.has("motion") or pulse.has("flow")) and not passage: return "unmeasured_signal"
		if not _world.can_stimulate(role, pulse) or (pulse.start < part.point.at and group!=_physical and not passage) or pulse.end < pulse.start or pulse.end > _world.now or pulse.radius < 0.0:
			return "invalid_stimulus"
		if pulse.has("anchor"):
			if pulse.anchor != part.subject or pulse.end != _world.now or not _log.entities.get(part.subject, {}).has("placement"):
				return "missing_basis"
		elif not pulse.get("point") is Vector3:
			return "missing_basis"
		if pulse.has("site") and (part.origin.is_empty() or pulse.site != part.origin[0] or _log.record(pulse.site).at > pulse.start):
			return "invalid_cause"
		var claim := ["stimulus", pulse.id]
		if claim in staged.touches:
			return "duplicate_stimulus"
		staged.touches.append(claim)
		if pulse.has("stream"):
			var first: Dictionary = _log.effect(pulse.stream)
			if first.is_empty() or first.root != staged.get("root") or not first.owners.has(role):
				return "invalid_cause"
		pulse.branch = [staged.part, i]
		staged.pulses.append(pulse)
	for letter in part.letters:
		if letter.data.get("type")=="impact" and (letter.data.has("parent") or letter.data.has("coverage") or role in ["H3","H5","E5"]):
			if not _world.partitioned(part.port):
				return "missing_allocation"
		if not _rules.routes[role].has(letter.recipient):
			return "forbidden_delivery"
		staged.mail.append(envelope(group.key,role,part.subject,staged.part,staged.mail.size(),letter,_log.head+1,_world.now))
	for id in part.acks:
		if _log.pending.get(id, {}).get("recipient") != role or _log.pending[id].subject != part.subject:
			return "unknown_delivery"
		staged.ack.append(id)
		staged.touches.append(["delivery", id])
	return ""

func _prepare(group) -> String:
	var participants: Array = [group] + group.others
	var bundle := []
	var owners := []
	for part in participants:
		if not _world.issued(part.port) or not part.port.valid(_world) or not _world.valid_point(part.point) or not part.port.permits(_world, part.subject, part.point):
			return "obsolete"
		if part != group and not part.others.is_empty():
			return "nested_group"
		if not owners.has(part.port.owner()):
			owners.append(part.port.owner())
		bundle.append(part.identity())
	if not Data.plain(bundle):
		return "invalid_data"
	var prior: Dictionary = _log.lookup(group.key)
	if _world.missing():
		return "missing_basis"
	if not prior.is_empty():
		if prior.result.intent != bundle:
			return "effect_conflict"
		_answers[group] = {"status": "already_applied", "seq": prior.seq, "at": prior.at,
			"effect": prior.result.ref.duplicate(), "root": prior.result.root.duplicate()}
		if prior.result.has("releases"):
			_answers[group].releases = prior.result.releases.duplicate(true)
		if prior.result.has("physical"):
			_answers[group].physical = prior.result.physical.duplicate(true)
		return ""
	var effect_keys := {}
	for part in participants:
		if effect_keys.has(part.key) or not _log.lookup(part.key).is_empty():
			return "effect_conflict"
		effect_keys[part.key] = true
	if _world.missing():
		return "missing_basis"
	var staged := {"owners": owners, "intent": bundle, "patch": {}, "paths": {},
		"pulses": [], "ack": [], "mail": [], "touches": [], "links": {}, "entries": {}}
	for part in participants:
		for contributor in part.required:
			if not owners.has(contributor):
				return "incomplete_group"
		staged.part = participants.find(part)
		var issue := _prepare_part(group, part, staged)
		if not issue.is_empty():
			return issue
	var withdrawal := preload("departure.gd").read(bundle,_log.head+1,_world.now,_log,_world)
	if withdrawal.has("error"): return withdrawal.error
	if not withdrawal.is_empty():
		if not _world.publishing_exit(group): return "unauthorized_extraction"
		if not _world.exit_slots(bundle): return "unconfirmed_transit"
		staged.departing = withdrawal.ids
	var field_change: bool = _world.fields!=null and _world.fields.owns(group)
	if not field_change and not (_world.partitioned(group.port) and (group.record.has("sampling") or group.record.get("stopped",0)>0 or not group.record.get("issues",{}).is_empty())) and staged.entries.is_empty() and staged.patch.is_empty() and staged.pulses.is_empty() and staged.mail.is_empty() and staged.ack.is_empty() and group!=_physical and not bundle.any(func(item): return not item.contacts.is_empty()):
		return "empty_effect"
	for id in staged.patch:
		for field in staged.patch[id]:
			var constraint: Callable = _rules.fields.get(field,{}).get("consistent",Callable())
			if constraint.is_valid():
				var projected: Dictionary = _log.entities.get(id,{}).duplicate()
				projected.merge(staged.patch[id],true)
				if not constraint.call(projected):
					return "inconsistent_quantity"
	var release_error := Releases.authorize(staged,_log.entities,_world.now,_world)
	if release_error!="": return release_error
	var relation_error: String = _world.relations.stage(staged, _log.entities)
	if not relation_error.is_empty():
		return relation_error
	for resource in staged.touches:
		_claim(group, resource)
	for key in effect_keys:
		_claim(group, ["effect", key])
	_changes[group] = staged
	return ""

# A failed material draft has no claims. Keep every contribution linked to
# the unresolved bodies together, including indirect readers of their work.
func _defer_cut(reason: String, prior: Dictionary) -> void:
	var affected: Dictionary = _world.collective.defer_cut(reason)
	_changes.erase(_physical)
	_answers.erase(_physical)
	_physical = null
	_joint = {}
	var linked := {}
	var held := {}
	for group in _changes:
		if prior.has(group):
			continue
		var batch: Dictionary = _changes[group]
		var ids := {}
		for id in batch.patch:
			ids[id] = true
		# Anchored stimuli resolve in the final world frame. A reparenting
		# anywhere along this chain also writes one of these placements.
		for pulse in batch.pulses:
			var anchor: String = pulse.get("anchor","")
			while not anchor.is_empty():
				ids[anchor] = true
				anchor = _log.entities.get(anchor,{}).get("placement",{}).get("host","")
		for part in batch.intent:
			ids[part.subject] = true
			for id in part.dependencies.keys() + part.entries.keys():
				ids[id] = true
			for request in part.acquisitions:
				ids[request.subject] = true
			for watch in part.watched:
				ids[watch[0]] = true
			for packet in part.contacts:
				ids[packet.target] = true
		linked[group] = ids
		if _conflicts.has(group) or _world.collective.depends_on_cut(batch):
			held[group] = true
			affected.merge(ids)
	_conflicts = prior
	var count := -1
	while count != held.size():
		count = held.size()
		for group in linked:
			if not held.has(group) and linked[group].keys().any(func(id): return affected.has(id)):
				held[group] = true
				affected.merge(linked[group])
	for group in held:
		_changes.erase(group)
		_answers[group] = {"status":"unsettled","deferred":true}

# An exit is published on a successor round after paid work. Never
# drop it after the physical owner has already computed the new loads.
func _defer_departures() -> void:
	var paid: bool = (_world.flight!=null and _world.flight.active()) or (_world.collective!=null and _world.collective.due(_world.now))
	for group in _changes:
		if not _changes[group].has("departing"): continue
		if paid or _changes.keys().any(func(other): return not _changes[other].has("departing")):
			_conflicts[group] = true

func settle(groups: Array) -> Dictionary:
	var equal := {}
	var unique := {}
	for group in groups:
		if unique.has(group.key):
			var earlier = unique[group.key]
			if _same(group, earlier):
				equal[group] = earlier
			else:
				_conflicts[earlier] = true
				_answers[group] = {"status": "effect_conflict"}
			continue
		unique[group.key] = group
		var issue := _prepare(group)
		if not issue.is_empty():
			_answers[group] = {"status": issue}
	_defer_departures()
	# Rejecting a coupled move may leave its original volume occupied.
	# Only a smaller set of contenders can require another spatial cut.
	while not _changes.is_empty():
		_partition_links()
		var candidates := _changes.size()
		if _world.collective!=null:
			var physical_basis: Dictionary = _world.collective.compose(_world.cursor(),_changes,_conflicts)
			if physical_basis.has("error"): break
		_review()
		if _changes.size() == candidates:
			_acquisitions()
		if _changes.size() == candidates:
			break
	var prior_conflicts := _conflicts.duplicate()
	var flying: bool = _world.flight!=null and _world.flight.active()
	var domain_error := _flight_cut()
	if domain_error=="": domain_error = _cohere()
	# A single immediate reservation set can be retried only as a whole.
	var immediate: bool = _world.flight!=null and _world.flight.immediate_batch(groups)
	if immediate and domain_error=="" and groups.any(func(group):return not _changes.has(group) or _conflicts.has(group)):
		domain_error = "incomplete_arrivals"
	if not domain_error.is_empty():
		if flying or immediate or (_world.fields!=null and _world.fields.approaching(_world.cursor())):
			_world.collective.defer_cut(domain_error)
			for group in groups:
				if _changes.has(group): _answers[group] = {"status":"unsettled","deferred":true}
			return _answers
		_defer_cut(domain_error,prior_conflicts)
	var before_publication: int = _log.head
	var entry := {"at": _world.now, "patch": {}, "paths": {}, "effects": {}, "mail": [], "ack": [], "pulses": []}
	var edges := {}
	for group in _changes:
		if _conflicts.has(group):
			_answers[group] = {"status": "conflict"}
			continue
		var staged: Dictionary = _changes[group]
		for id in staged.patch:
			if not entry.patch.has(id):
				entry.patch[id] = {}
			entry.patch[id].merge(staged.patch[id])
		for id in staged.entries:
			if not entry.patch.has(id):
				entry.patch[id] = {}
			for field in staged.entries[id]:
				if not entry.patch[id].has(field):
					entry.patch[id][field] = _log.entities[id].get(field, {}).duplicate(true)
				for name in staged.entries[id][field]:
					var value = staged.entries[id][field][name]
					if value == null:
						entry.patch[id][field].erase(name)
					else:
						entry.patch[id][field][name] = value
		edges.merge(staged.links)
		entry.paths.merge(staged.paths)
		var reference := [_log.head + 1, entry.effects.size()]
		var root: Array = staged.get("root", reference)
		entry.effects[group.key] = {"intent": staged.intent, "owners": staged.owners,
			"spatial": staged.get("spatial", {}), "ref": reference, "root": root}
		for pulse in staged.pulses:
			pulse.effect = reference
			pulse.root = root
			pulse.branch = pulse.get("stream", reference) + pulse.branch
		for letter in staged.mail:
			letter.effect = reference.duplicate()
			letter.root = root.duplicate()
			letter.branch = [letter.part, letter.portion]
		entry.mail.append_array(staged.mail)
		entry.ack.append_array(staged.ack)
		entry.pulses.append_array(staged.pulses)
		_answers[group] = {"status": "applied", "at": _world.now, "seq": _log.head + 1,
			"effect": reference.duplicate(), "root": root.duplicate()}
	if _physical!=null:
		var authority = entry.effects[_physical.key]
		authority.causes = []
		for key in _joint.sources:
			var source = _joint.sources[key]
			if not entry.effects.has(key):
				continue
			authority.causes.append(entry.effects[key].ref)
			var consequence = {"effect":authority.ref,"remaining":_joint.responses.get(key,[])}
			for response in consequence.remaining:
				var interval = _physical.record.intervals.get(response.id,{})
				response.intervals = interval.get("intervals",[])
				if interval.has("intervals"):
					response.status = "no_contact" if response.intervals.is_empty() else "absorbed" if response.remaining<=0 else "through"
			if _joint.interruptions.has(source):
				consequence.stopped = _joint.interruptions[source]
			entry.effects[key].physical = consequence
			_answers[source].physical = consequence.duplicate(true)
	for group in _joint.get("cancellations",{}):
		if not _answers.has(group) or _answers[group].status!="applied" or _answers[group].has("physical"): continue
		var stopped := {"stopped":_joint.cancellations[group],"remaining":[]}
		_answers[group].physical = stopped
		entry.effects[group.key].physical = stopped
	if not entry.effects.is_empty():
		Releases.seal(entry,_log.entities)
		var issue: String = _world.relations.apply(_log.entities, entry.patch, edges)
		if issue.is_empty():
			for pulse in entry.pulses:
				if pulse.has("anchor"):
					pulse.point = _at_publication(pulse.anchor, entry.patch)
			for group in _answers:
				if _answers[group].status!="applied" or not entry.effects.has(group.key): continue
				var result: Dictionary = entry.effects[group.key]
				if result.has("releases"):
					_answers[group].releases = result.releases.duplicate(true)
			_log.append(entry.duplicate(true))
			for group in entry.effects.values():
				if group.intent.front().record.has("extraction"):
					_world.fields.withdraw(group.intent,entry.at)
		else:
			for group in _changes:
				if _answers[group].status == "applied":
					_answers[group] = {"status": issue}
	if flying:
		if _flights.any(func(item): return _answers[item].status!="applied"):
			_world.collective.defer_cut("unconfirmed_flight")
			for group in groups:
				if _changes.has(group): _answers[group] = {"status":"unsettled","deferred":true}
			return _answers
		_world.flight.accept(_flights,_answers)
		for group in _flights: _answers.erase(group)
	if _physical!=null:
		_world.collective.accept(_answers[_physical])
		_answers.erase(_physical)
	if _world.collective!=null and not entry.effects.is_empty() and _log.head>before_publication:
		_world.collective.changed(entry.patch)
	for group in equal:
		var reply: Dictionary = _answers[equal[group]].duplicate()
		if reply.status == "applied":
			reply.status = "already_applied"
		_answers[group] = reply
	return _answers

# Relations were resolved as one group above. For a concurrent retirement
# the last physical placement remains the site of the instantaneous effect.
func _at_publication(id: String, patch: Dictionary) -> Vector3:
	return Releases.pose(_log.entities,patch,id).origin

func _same(a, b) -> bool:
	if a.others.size() != b.others.size() or not _world.issued(a.port) or a.identity() != b.identity():
		return false
	for i in range(a.others.size()):
		if not _world.issued(a.others[i].port) or a.others[i].identity() != b.others[i].identity():
			return false
	return true

func _acquisitions() -> void:
	var incoming := {}
	for group in _changes:
		if _conflicts.has(group):
			continue
		for id in _changes[group].patch:
			incoming.get_or_add(id, {}).merge(_changes[group].patch[id])
	for group in _changes.keys():
		if _conflicts.has(group):
			continue
		for part in [group] + group.others:
			for request in part.acquisitions:
				var id: String = request.subject
				var rule: Dictionary = _rules.fields.get(request.field, {})
				var accept: Callable = rule.get("acquire", {}).get(part.port.owner(), Callable())
				var current: Dictionary = _log.entities.get(id, {})
				var delta: Dictionary = incoming.get(id, {})
				var value = delta.get(request.field, current.get(request.field))
				if request.at != _world.now or not accept.is_valid() or not delta.get("present", current.get("present", false)) or value == null or not accept.call(value, request.conditions):
					_answers[group] = {"status": "acquisition_lost"}
					_changes.erase(group)
					break

func _review() -> void:
	var candidates := _changes.size()
	var queries := []
	var proposals := []
	var dependent := {}
	for group in _changes.keys():
		var staged: Dictionary = _changes[group]
		if _conflicts.has(group):
			continue
		var facts := {}
		for id in staged.patch:
			var projected: Dictionary = _world.project_space(staged.patch[id])
			if not projected.is_empty():
				facts[id] = projected
		if not facts.is_empty():
			# Only a signed loss of support can release a body in place.
			# A client-supplied spatial request cannot claim this exemption.
			var released := {}
			for part in [group]+group.others:
				if not facts.has(part.subject): continue
				if staged.paths.has(part.subject) and part.port.owner()=="E3" and part.origin.size()==2:
					for letter in _world.entry(part.origin[0]).get("mail",[]):
						if letter.effect!=part.origin or letter.recipient!="E3" or letter.subject!=part.subject or letter.from!="H3": continue
						if letter.data.type in ["mount_lost","seat_loss"] and letter.id==part.record.get("release"):
							released[part.subject] = letter.data.basis.mount
				if part.acks.is_empty(): continue
				var prior: Dictionary = _log.entities.get(part.subject,{}).get("placement",{})
				if not prior.has("host") or staged.paths.has(part.subject): continue
				if facts[part.subject].get("placement")!=_world.location(part.subject,_world.cursor()): continue
				for letter in _world.mail(part.port.owner()):
					if letter.id not in part.acks or letter.subject!=part.subject or letter.from!="H3": continue
					if letter.data.type in ["mount_lost","seat_loss"] and letter.data.basis.mount==prior.host:
						released[part.subject] = prior.host
			proposals.append({"key": group.key, "patch": facts, "paths": staged.paths.duplicate(true),"released":released})
		for part in [group] + group.others:
			if part.spatial.is_empty() and part.transit.is_empty() and not _world.requires_review(part.port.owner(), part.edits):
				continue
			if part.spatial.is_empty():
				_answers[group] = {"status": "missing_geometry"}
				_changes.erase(group)
				break
			queries.append({"key": part.key, "group": group.key, "request": part.spatial.duplicate(true)})
			dependent[part.key] = group
	# Removing a contribution also removes its proposed movement.
	if _changes.size() != candidates:
		return
	var replies: Dictionary = _world.spatial_decisions(queries, proposals)
	for key in dependent:
		var proof: Dictionary = replies.get(key, {})
		var group = dependent[key]
		if proof.get("point") != _world.cursor() or proof.get("key") != key or not proof.has("coverage") or proof.get("status") != "clear" or not proof.has("version") or not Data.plain(proof):
			_answers[group] = {"status": proof.get("status", "missing_geometry") if proof.get("status") != "clear" else "obsolete_geometry"}
			_changes.erase(group)
		elif _changes.has(group):
			_changes[group].get_or_add("spatial", {})[key] = proof.duplicate(true)

# A cycle, overfilled host or removal of a still-referenced parent may only
# invalidate a connected set of proposed links. No global rollback of damage.
func _partition_links() -> void:
	var neighbors := {}
	var ids := {}
	for group in _changes:
		if _conflicts.has(group) or _changes[group].links.is_empty():
			continue
		var targets := {}
		for id in _changes[group].links:
			targets[id] = true
			for row in [_log.entities.get(id, {}), _changes[group].patch[id]]:
				if row.get("placement", {}).has("host"):
					targets[row.placement.host] = true
		ids[group] = targets
		for target in targets:
			if not neighbors.has(target):
				neighbors[target] = []
			neighbors[target].append(group)
	var seen := {}
	for first in ids:
		if seen.has(first):
			continue
		var stack := [first]
		var group_set := []
		var combined := {}
		var links := {}
		while not stack.is_empty():
			var item = stack.pop_back()
			if seen.has(item):
				continue
			seen[item] = true
			group_set.append(item)
			links.merge(_changes[item].links)
			for id in _changes[item].patch:
				if not combined.has(id):
					combined[id] = {}
				combined[id].merge(_changes[item].patch[id])
			for target in ids[item]:
				stack.append_array(neighbors[target])
		var reason: String = _world.relations.apply(_log.entities, combined, links)
		if not reason.is_empty():
			for item in group_set:
				_answers[item] = {"status": reason}
				_changes.erase(item)
