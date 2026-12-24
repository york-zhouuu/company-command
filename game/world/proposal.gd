extends RefCounted
## One participant's contribution. The E2 publisher validates each contributor's
## own grant even when several contributions must become visible together.
const Values = preload("contract.gd")
const Track = preload("trajectory.gd")
var port
var point: Dictionary
var key: String
var subject: String
var error := ""
var dependencies := {}
var watched := []
var acquisitions := []
var record := {}
var contacts := []
var footprint := []

# Only physical owners may attest a delivered action at the publication edge.
func act_on(target: String, action: Dictionary) -> void:
	contacts.append({"target":target,"action":action.duplicate(true)})

func support_at(sample: Dictionary) -> void:
	footprint.append(sample.duplicate(true))
var edits := {}
var entries := {}
var births := {}
var retired := []
var sources := []
var origin := []
var inherited := false
var required := []
var others := []
var transit := {}
var pulses := []
var letters := []
var acks := []
var valid_until := -1
var spatial := {}
var beneficiary := ""
var correction := ""

static func identifier(event: String, target: String, effect: String, step: String) -> String:
	return JSON.stringify([event,target,effect,step])

func _init(access, event: String, target: String, effect: String, step: String, base: Dictionary) -> void:
	port = access
	subject = target
	point = base.duplicate()
	key = identifier(event,target,effect,step)
	if event.is_empty() or target.is_empty() or effect.is_empty():
		error = "missing_source"

func read(id: String, fields: Array) -> Dictionary:
	var view: Dictionary = port.read(id, fields, point)
	if view.status != "present":
		error = view.status
		return {}
	if not dependencies.has(id):
		dependencies[id] = []
	for field in fields:
		if not dependencies[id].has(field):
			dependencies[id].append(field)
	return view.facts

func read_entry(id: String, field: String, name: String):
	var view: Dictionary = port.read(id, [field], point)
	if view.status != "present":
		error = view.status
		return null
	watched.append([id, field, name])
	return view.facts.get(field, {}).get(name)

# A new dependency is needed at the instant of acquisition. Existing
# effects do not depend on this new right and cannot be rolled back by it.
func acquire(condition: Dictionary) -> void:
	acquisitions.append(condition.duplicate(true))

func set_fact(id: String, name: String, value) -> void:
	if not edits.has(id):
		edits[id] = {}
	edits[id][name] = Values.copy(value)

func set_entry(id: String, field: String, name: String, value) -> void:
	if not entries.has(id):
		entries[id] = {}
	if not entries[id].has(field):
		entries[id][field] = {}
	entries[id][field][name] = Values.copy(value)

func create(id: String, facts: Dictionary) -> void:
	if births.has(id):
		error = "duplicate_entity"
	births[id] = facts.duplicate(true)

func retire(id: String) -> void:
	retired.append(id)

func cause(sequence: int) -> void:
	sources.append(sequence)

# Use an exact effect when several independent outcomes share a publication.
func derive(reference: Array) -> void:
	if reference.size() != 2 or not reference[0] is int or not reference[1] is int:
		error = "invalid_cause"
		return
	origin = reference.duplicate()
	if not sources.has(reference[0]):
		cause(reference[0])

func consequence(sequence: int, reference: Array) -> void:
	inherited = true
	if reference.is_empty():
		cause(sequence)
	elif reference.front() != sequence:
		error = "invalid_cause"
	else:
		derive(reference)

func require(owner: String) -> void:
	required.append(owner)

func include(part) -> void:
	others.append(part)

func movement(id: String, samples: Array) -> void:
	if not Track.valid(samples):
		error = "invalid_motion"
		return
	transit[id] = samples.duplicate(true)
	set_fact(id, "placement", Track.placement(samples.back()))
	if samples.back().has("pose"):
		set_fact(id, "pose", samples.back().pose)

func stimulate(id: String, kind: String, position: Vector3, reach: float, detail: Dictionary, start: int, finish: int) -> void:
	pulses.append({"id": id, "kind": kind, "point": position, "radius": reach,
		"data": detail.duplicate(true), "start": start, "end": finish})

# An attached pulse is located only after all accepted host motions are known.
func emit_interval(id: String, kind: String, reach: float, detail: Dictionary, start: int, finish: int) -> void:
	pulses.append({"id":id,"kind":kind,"anchor":subject,"radius":reach,
		"data":detail.duplicate(true),"start":start,"end":finish})

func emit_here(profiles: Dictionary, at: int, detail_id := "") -> void:
	for kind in profiles:
		var profile = profiles[kind]
		if not kind is String or not profile is Dictionary or not profile.get("data") is Dictionary \
				or not (profile.get("radius") is float or profile.get("radius") is int):
			error = "invalid_stimulus"
			return
		emit_interval(JSON.stringify([key,kind] if detail_id=="" else [key,kind,detail_id]),kind,profile.radius,profile.data,at,at)

func feedback(data: Dictionary, at: int, detail_id := "") -> void:
	emit_here({"body": {"radius": 0.0, "data": data}}, at, detail_id)
	pulses.back().recipient = subject

func deliver(recipient: String, data: Dictionary) -> void:
	letters.append({"recipient": recipient, "data": data.duplicate(true)})

func acknowledge(id: String) -> void:
	acks.append(id)

func identity() -> Dictionary:
	return {"key": key, "owner": port.owner(), "subject": subject, "edits": edits, "entries": entries,
		"created": births, "retired": retired, "sources": sources, "origin": origin, "inherited": inherited, "paths": transit,
		"pulses": pulses, "letters": letters, "ack": acks, "dependencies": dependencies, "watched": watched, "acquisitions": acquisitions, "record":record, "contacts": contacts, "footprint":footprint,
		"beneficiary": beneficiary, "correction": correction, "spatial": spatial, "basis": [point.get("seq"), point.get("at")], "until": valid_until, "required": required}
