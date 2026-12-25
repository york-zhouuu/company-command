extends RefCounted
## Evaluate measurements without consulting the map. Failures compete by time,
## not by the order in which sections, gaps or contacts arrived.
const Rules = preload("rules.gd")
var outcome := {}
var _profile: Dictionary
var _party: Dictionary
var _motion: Dictionary
var _rows: Dictionary
var _epsilon: float
var _previous := {}
var _initial := {}
var _first := {}
var _lane: Dictionary

func _init(motion: Dictionary, profile: Dictionary, party: Dictionary, rows: Dictionary) -> void:
	_motion = motion
	_profile = profile
	_party = party
	_rows = rows
	var connection: Dictionary = rows.get(motion.resource, {}).get("passage", {})
	_lane = {}
	if not connection.get("vehicle",false): _lane = _rules(connection)
	outcome = {"status": "clear", "at": motion.to, "acquire": [], "holds": [],
		"capacity": {}, "boundaries": [], "reason": [], "coverage": []}

static func _rules(connection: Dictionary) -> Dictionary:
	var lane := {}
	for field in ["directions", "methods", "open", "requires", "turn", "capacity"]:
		if connection.has(field):
			if field in ["directions","methods"] and connection[field].is_empty() and connection.get("unrestricted",false):
				continue
			lane[field] = connection[field]
	return lane

func _opening(crossing: Dictionary) -> void:
	var gate: Dictionary = _rows.get(crossing.id,{}).get("passage",{})
	if not gate.get("vehicle",false) and (not gate.has("region") or not gate.has("axis")):
		_limit(crossing.from,"missing_basis","aperture")
		return
	var lane := _rules(gate)
	var check := {"blocked":[],"unknown":[]}
	# A turning leaf is measured by its actual moving surfaces. A fully
	# closed stationary opening has no clearance even for a point mover.
	if not gate.has("mechanism") or not crossing.get("moving",false): Rules.need(check,"opening",gate.open)
	if lane.has("methods"): Rules.need(check,"method",_party.method in lane.methods)
	if gate.get("one_way",false): Rules.need(check,"direction",crossing.delta[gate.axis]>0.0)
	if lane.has("directions") and lane.directions.is_empty():
		check.blocked.append("direction")
	elif lane.has("directions"):
		var distance: float = crossing.delta[gate.axis]
		if is_zero_approx(distance):
			_limit(crossing.from,"missing_basis","gate_orientation")
		else:
			var direction: String = (gate.positive if distance>0 else gate.negative) if gate.get("vehicle",false) else ("positive" if distance>0 else "negative")
			var side: String = gate.get("sides",["",""])[1 if distance>0 else 0] if not gate.get("vehicle",false) else ""
			Rules.need(check,"direction",direction in lane.directions or (not side.is_empty() and side in lane.directions))
	var width: float = crossing.extent[2 if gate.axis==0 else 0]
	var height: float = crossing.extent[2 if gate.axis==1 else 1]
	Rules.compare(check,"width",gate.width,maxf(width,_profile.width))
	Rules.compare(check,"height",gate.height,maxf(height,_profile.height))
	if lane.has("capacity"): Rules.compare(check,"capacity",lane.capacity,maxi(_party.units,crossing.units))
	if gate.has("load_limit"): Rules.compare(check,"load",gate.load_limit,_party.mass)
	if not check.blocked.is_empty(): _limit(crossing.from,"blocked",check.blocked.front())
	elif not check.unknown.is_empty(): _limit(crossing.from,"missing_basis",check.unknown.front())
	elif not lane.get("requires",[]).is_empty(): _limit(crossing.from,"conditional","prerequisite")

func _limit(at: int, status: String, reason: String) -> void:
	if at > outcome.at:
		return
	if at < outcome.at or outcome.status == "clear":
		outcome.reason = []
		outcome.status = status
	elif status != "blocked":
		outcome.status = status
	outcome.at = at
	if not reason in outcome.reason:
		outcome.reason.append(reason)

static func _range(value: float, error: float) -> Array:
	return [maxf(0.0, value - error), value + error]

func _extent(a: Dictionary, b: Dictionary, need: float) -> Array:
	var lower: float = a.get("distance", a.get("searched", 0)) + b.get("distance", b.get("searched", 0))
	if a.has("distance") and b.has("distance"):
		return _range(lower, 2 * _epsilon)
	if lower - 2 * _epsilon >= need:
		return [lower - 2 * _epsilon, lower]
	return []

func _support(section: Dictionary, lane: Dictionary, index: int) -> void:
	var hit: Dictionary = section.floor
	if not hit.has("object"):
		if hit.get("searched", 0) >= _profile.reach:
			lane.support = false
		return
	var id: String = hit.object
	var surface: Dictionary = _rows.get(id, {}).get("support", {})
	if surface.is_empty():
		return
	if hit.distance > _profile.reach + _epsilon or not surface.active:
		lane.support = false
		return
	if hit.distance + _epsilon <= _profile.reach and _profile.step <= surface.sample_limit:
		lane.support = true
	if surface.get("structural",false):
		lane.structural = true
		outcome.get_or_add("footprints",[]).append({"part":id,"point":section.origin-Vector3.UP*hit.distance,
			"sample":index,"at":section.at})
	else:
		lane.bearing = surface.bearing
	lane.slope = section.slope
	var y: float = section.origin.y - hit.distance
	var previous: Dictionary = _previous.get(index, {})
	if previous.is_empty():
		lane.rise = 0
		_initial[id] = true
	else:
		var distance: float = previous.origin.distance_to(section.origin)
		var joining: bool = previous.span == surface.span or surface.span in previous.joins
		if surface.active and (not joining or distance > minf(previous.limit, surface.sample_limit) + _epsilon):
			lane.erase("support")
		lane.rise = _range(absf(y - previous.y), 2 * _epsilon) if previous.id != id else [0, 0]
	_previous[index] = {"id": id, "span": surface.span, "joins": surface.get("joins", []),
		"y": y, "origin": section.origin, "limit": surface.sample_limit}
	if not _first.has(id):
		_first[id] = section.at
		if not _initial.has(id):
			outcome.boundaries.append(section.at)
			outcome.acquire.append({"subject": id, "field": "support", "at": section.at,
				"conditions": {"span": surface.span, "mass": _party.mass.back() if not _party.mass.is_empty() else null}})

func _section(section: Dictionary, index: int) -> void:
	var lane := _lane.duplicate()
	lane.width = _extent(section.left, section.right, _profile.width)
	lane.height = _extent(section.floor, section.ceiling, _profile.height)
	if _profile.supported:
		_support(section, lane, index)
	if _party.turning and not lane.has("turn"):
		# Turn is specified as the required free diameter. Continuous swept
		# shape clearance remains independently necessary.
		lane.turn = lane.width
	var report := Rules.evaluate(_profile, _party, lane)
	if not report.blocked.is_empty():
		_limit(section.at, "blocked", report.blocked.front())
	elif not report.unknown.is_empty():
		_limit(section.at, "missing_basis", report.unknown.front())
	elif not report.requires.is_empty():
		_limit(section.at, "conditional", "prerequisite")
	if not lane.width.is_empty():
		var width: float = lane.width[0]
		outcome.width = minf(outcome.get("width", width), width)
	if not lane.height.is_empty():
		var height: float = lane.height[0]
		outcome.height = minf(outcome.get("height", height), height)
	if lane.has("bearing"):
		outcome.bearing = minf(outcome.get("bearing", lane.bearing), lane.bearing)

func _cover(answer: Dictionary) -> void:
	outcome.coverage.append(answer.coverage.duplicate(true))
	for gap in answer.coverage.uncovered:
		_limit(gap.get("from", _motion.from), "partial", "uncovered")
	if answer.has("hold"):
		outcome.holds.append(answer.hold)

func interpret(clearance: Dictionary, physical: Dictionary) -> Dictionary:
	_epsilon = clearance.precision.meters
	outcome.precision = clearance.precision
	outcome.resources = clearance.resources
	_cover(clearance)
	_cover(physical)
	if clearance.get("lost_contact",-1)>=0: _limit(clearance.lost_contact,"blocked","contact")
	var openings: Array = clearance.get("openings",[])
	for crossing in openings:
		if not _rows.get(crossing.id,{}).get("passage",{}).get("open",false) and openings.any(func(h):return h.id!=crossing.id and h.get("source",h.id)==crossing.get("source",crossing.id) and h.actor==crossing.actor and h.from<=crossing.from and h.to>=crossing.to and _rows.get(h.id,{}).get("passage",{}).get("open",false)): continue
		var using := {}
		for item in openings:
			if item.id==crossing.id and item.from<=crossing.from and item.to>=crossing.from:
				using[item.actor] = true
		crossing.units = using.size()
		_opening(crossing)
	if clearance.resources != physical.resources or clearance.precision != physical.precision:
		_limit(_motion.from, "obsolete", "geometry_revision")
		return outcome
	var sections: Array = clearance.get("sections", [])
	if sections.is_empty() or sections.front().at != _motion.from or sections.size() % _profile.sections.size() != 0:
		_limit(_motion.from, "partial", "section")
	for i in sections.size():
		_section(sections[i], i % _profile.sections.size())
	if not sections.is_empty() and sections.back().at < _motion.to:
		_limit(sections.back().at, "partial", "section")
	for sample in clearance.get("clearances", []):
		if sample.side == "below":
			continue
		if sample.gap + _epsilon < _profile.margin:
			_limit(sample.at, "blocked", "margin")
		elif sample.lower + _epsilon < _profile.margin:
			_limit(sample.from, "partial", "margin")
	for contact in physical.items:
		if contact.state == "overlap":
			_limit(contact.enter, "blocked", "contact")
		elif contact.state == "uncertain":
			_limit(contact.enter, "partial", "contact")
	var declared = _rows.get(_motion.resource, {}).get("capacity")
	if declared != null and outcome.has("width"):
		var upper: int = mini(declared, floori(outcome.width / _profile.width))
		if outcome.has("bearing") and not _party.mass.is_empty() and _party.mass[1] > 0:
			upper = mini(upper, floori(outcome.bearing / _party.mass[1]))
		outcome.capacity = {"upper": upper, "from": _motion.from, "to": outcome.at}
		if upper < _party.units:
			_limit(_motion.from, "blocked", "capacity")
	outcome.boundaries.sort()
	return outcome
