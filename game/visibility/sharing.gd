extends RefCounted
## Contact is necessary for live sharing, never for a message already sent.
const Vault = preload("../runtime/vault.gd")
var _waiting := {}
var _latest := {}
var _observed := {}
var _exposure := {}
var _withheld := {}
var _segments := {}
var _transmitted := {}
var _ids := {}
var due := -1

func _wake(at: int, now: int) -> void:
	if at>now and (due<0 or at<due): due = at

func _restriction(phases: Dictionary, events: Array) -> void:
	var open := {}
	for event in events:
		for phase in phases.get(event.subject,{}):
			if event.at>=phases[event.subject][phase]:
				var phases_seen: Dictionary = open.get_or_add(event.subject,{})
				phases_seen[phase] = mini(phases_seen.get(phase,event.at),event.at)
	_exposure = open

func _blocked(source: Dictionary, phases: Dictionary) -> bool:
	var subject: String = source.subject
	for phase in phases.get(subject,{}):
		if not _exposure.get(subject,{}).has(phase) or source.data.at<_exposure[subject][phase]: return true
	return false

func _enqueue(id: String, link: Dictionary, field: Dictionary, stamp: int, now: int) -> void:
	if _observed.get(id)==[link.segment,stamp,field]: return
	_observed[id] = [link.segment,stamp,field.duplicate(true)]
	var release := maxi(link.ready,now+link.delay)
	_waiting.get_or_add(id,[]).append({"open":release,"segment":link.segment,"field":field.duplicate(true)})

func _close(id: String, now: int, retain: int, loss: bool) -> void:
	if not _segments.has(id) or loss:
		_waiting.erase(id)
		_observed.erase(id)
	if not _latest.has(id): return
	var item: Dictionary = _latest[id]
	if item.get("last",false): return
	_ids.erase(id)
	if item.get("sense")=="sound" or item.get("location",{}).is_empty():
		_latest.erase(id)
		return
	item.last = true
	item.lost_contact = loss
	item.until = mini(now+retain,item.at+retain)
	for field in ["action","actions","surface","facing","signs","pose","track"]: item.erase(field)

func merge(context: Dictionary, automatic: Dictionary, observed: Dictionary, policy: Dictionary, now: int) -> Dictionary:
	due = -1
	_restriction(context.phases,context.encounters)
	_transmitted = context.transmissions
	var live := {}
	var links: Dictionary = context.links
	# Retire the previous segment before admitting the first sample of its successor.
	for prior in _segments.keys():
		if _segments[prior] not in context.active:
			_close(prior,now,policy.retain,true)
			_segments.erase(prior)
	for ref in automatic:
		var row: Dictionary = automatic[ref]
		if not links.has(row.observer): continue
		var link: Dictionary = links[row.observer]
		var field: Dictionary = row.data.duplicate(true)
		var id: String = "unit/"+ref
		if context.known.has(row.observer): field.person = row.observer
		field.at = now
		field.source = "friendly"
		field.until = now+policy.stale
		live[id] = link.segment
		if _segments.get(id)!=link.segment or _sample_changed(id,field) or now>=_observed[id][1]+policy.refresh:
			_enqueue(id,link,field,now,now)
		_wake(_observed[id][1]+policy.refresh,now)
	for ref in _withheld.keys():
		if not observed.has(ref) or observed[ref].id!=_withheld[ref]: _withheld.erase(ref)
	for ref in observed:
		var item: Dictionary = observed[ref]
		if not links.has(item.observer): continue
		if _blocked(item,context.phases): _withheld[ref] = item.id
		# Ending a covert phase cannot replay a sound or flash withheld earlier.
		if _withheld.has(ref): continue
		var link: Dictionary = links[item.observer]
		if item.data.at<link.since or item.data.until<=now: continue
		var id: String = "seen/"+ref
		var field: Dictionary = item.data.duplicate(true)
		field.source = "observation"
		if context.known.has(item.observer): field.witness = item.observer
		live[id] = link.segment
		_enqueue(id,link,field,field.at,now)
	for id in _segments:
		if not live.has(id):
			_close(id,now,policy.retain,false)
			_waiting.erase(id)
			_observed.erase(id)
	_segments = live
	for id in _waiting.keys():
		var pending := []
		for row in _waiting[id]:
			if row.segment!=live.get(id) or row.field.until<=now: continue
			if row.open>now:
				_wake(row.open,now)
				pending.append(row)
				continue
			if row.field.at<_latest.get(id,{}).get("at",-1): continue
			var item: Dictionary = row.field.duplicate(true)
			item.opened = now
			if not _ids.has(id): _ids[id] = Vault.identity()
			item.track = _ids[id]
			_latest[id] = item
		if pending.is_empty(): _waiting.erase(id)
		else: _waiting[id] = pending
	for id in _latest.keys():
		var item: Dictionary = _latest[id]
		if item.has("actions"):
			var visible := []
			for act in item.actions:
				var deadline: int = act.to+policy.observation
				if deadline<=now: continue
				_wake(deadline,now)
				visible.append(act)
			if visible.is_empty():
				item.erase("actions")
				item.erase("action")
			else:
				item.actions = visible
				item.action = visible.back()
		if item.until<=now and not item.get("last",false):
			_close(id,now,policy.retain,false)
		if _latest.has(id):
			if _latest[id].until<=now: _latest.erase(id)
			else: _wake(_latest[id].until,now)
	return _latest.duplicate(true)

func _sample_changed(id: String, data: Dictionary) -> bool:
	if not _observed.has(id): return true
	var previous: Dictionary = _observed[id][2].duplicate()
	previous.at = data.at
	previous.until = data.until
	return previous!=data

func delivered(fields: Dictionary) -> Dictionary:
	var visible := {}
	for key in fields:
		var sample: Dictionary = fields[key].duplicate(true)
		if sample.has("delivery"):
			if not _transmitted.has(sample.delivery): continue
			sample.arrived = _transmitted[sample.delivery].at
			sample.erase("delivery")
		visible[key] = sample
	return visible

func capture() -> Dictionary:
	return {"waiting":_waiting,"latest":_latest,"received":_observed,"exposure":_exposure,"withheld":_withheld,
		"segments":_segments,"transmitted":_transmitted,"ids":_ids}

func restore(data: Dictionary) -> bool:
	for key in capture():
		if not data.get(key) is Dictionary: return false
	_waiting = data.waiting
	_latest = data.latest
	_observed = data.received
	_exposure = data.exposure
	_withheld = data.withheld
	_segments = data.segments
	_transmitted = data.transmitted
	_ids = data.ids
	return true
