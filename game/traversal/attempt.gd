extends RefCounted
const Projection = preload("projection.gd")
const Conditions = preload("conditions.gd")
const Corridor = preload("corridor.gd")
const Track = preload("../world/trajectory.gd")
var _probe
var _facts: Callable
var _grants
var _profile: Dictionary
var _purpose: String
var _point: Dictionary

func _init(probe, issue: Callable, grants, purpose: String, point: Dictionary, profile: Dictionary) -> void:
	_probe = probe
	_facts = issue
	_grants = grants
	_purpose = purpose
	_point = point
	_profile = profile

func _failure(status: String, source: String) -> Dictionary:
	return {"status": status, "at": _point.at, "source": source}

func _peers(motion: Dictionary, plans: Array) -> Dictionary:
	var others := {}
	var first: Dictionary = motion.samples.front()
	for peer in plans:
		if peer.get("actor") == motion.actor or peer.get("actor") in motion.get("participants", []):
			continue
		var path: Array = peer.get("samples", [])
		if not Track.valid(path) or path.front().get("host") != first.get("host"):
			continue
		if path.front().at > motion.from or path.back().at < motion.to:
			continue
		var segment := Track.section(path, motion.from, motion.to)
		# Distant motions are still covered by G3's final unplanned-path review.
		var near := true
		for knot in segment:
			if first.point.distance_to(knot.point) + _profile.distance > _profile.radius:
				near = false
				break
		if near:
			others[peer.actor] = segment
	return others

func _measure(motion: Dictionary) -> Dictionary:
	var facts = Projection.new(_facts, _grants, _point)
	var party: Dictionary = facts.group(motion, _profile)
	if not facts.fault.is_empty():
		return _failure(facts.fault, "E2")
	if not motion.resource.is_empty() and not facts.load_rows([motion.resource], ["passage", "capacity"]):
		return _failure(facts.fault, "E2")
	var measured := motion.duplicate(true)
	measured.get_or_add("together", {}).merge(party.cargo_paths)
	measured.get_or_add("participants", []).append_array(party.cargo_paths.keys())
	var clearance: Dictionary = _probe.request(_point, measured, party, _profile, "clearance")
	if not clearance.status in ["complete", "partial"]:
		return _failure(clearance.status, clearance.get("source", "G3"))
	var physical: Dictionary = _probe.request(_point, measured, party, _profile, _purpose)
	if not physical.status in ["complete", "partial"]:
		return _failure(physical.status, physical.get("source", "G3"))
	var gates := {}
	for crossing in clearance.get("openings",[]): gates[crossing.id] = true
	if not facts.load_rows(gates.keys(),["passage"]): return _failure(facts.fault,"E2")
	if _profile.supported:
		var surfaces := []
		for section in clearance.get("sections", []):
			if section.floor.has("object") and not section.floor.object in surfaces:
				surfaces.append(section.floor.object)
		if not facts.load_rows(surfaces, ["support"]):
			return _failure(facts.fault, "E2")
	var report: Dictionary = Conditions.new(motion, _profile, party, facts.rows).interpret(clearance, physical)
	report.samples = motion.samples
	report.together = measured.together
	report.companions = {}
	# Support probes must follow the actual moving partners. A single
	# leader-relative cross section cannot stand in for independent steps.
	if _profile.supported and report.status == "clear":
		for id in motion.get("participants", []):
			if motion.get("suspended","")==id:
				continue
			var companion := measured.duplicate(true)
			companion.actor = id
			companion.participants.erase(id)
			companion.participants.append(motion.actor)
			companion.samples = companion.together[id]
			companion.together.erase(id)
			companion.together[motion.actor] = motion.samples
			var sections: Dictionary = _probe.request(_point, companion, party, _profile, "clearance")
			if not sections.status in ["complete", "partial"]:
				return _failure(sections.status, sections.get("source", "G3"))
			var floors := []
			for section in sections.get("sections", []):
				if section.floor.has("object") and not section.floor.object in floors:
					floors.append(section.floor.object)
			if not facts.load_rows(floors, ["support"]):
				return _failure(facts.fault, "E2")
			var condition: Dictionary = Conditions.new(companion, _profile, party, facts.rows).interpret(sections, physical)
			if condition.status != "clear":
				return condition
			report.companions[id] = sections.hold
			report.boundaries.append_array(condition.boundaries)
			for request in condition.acquire:
				request.actor = id
				report.acquire.append(request)
			report.get_or_add("party_feet",{})[id] = condition.get("footprints",[])
			report.coverage.append(sections.coverage)
	report.revision = _profile.revision
	report.excluded = party.exclude
	report.constraints = {"method": motion.method, "formation": motion.formation, "units": party.units,
		"direction": motion.direction, "participants": motion.get("participants", []), "resource": motion.resource}
	return report

# Requery exactly the curve that can be submitted. A page offset or the
# timestamp of the deepest penetration cannot establish a safe prefix.
func _prefix(motion: Dictionary, full: Dictionary) -> Dictionary:
	var acquisition: bool = full.status == "clear" and not full.boundaries.is_empty()
	if full.status == "clear" and (not acquisition or motion.to - motion.from == 1):
		return full
	if full.get("at") == motion.from and not full.has("coverage"):
		return full
	if not acquisition and not full.status in ["partial", "blocked", "missing_basis", "conditional"]:
		return full
	var low: int = motion.from
	var high: int = motion.to
	var confirmed := {}
	var stop := full
	while high - low > 1:
		var middle: int = low + ((high - low) >> 1)
		var part := _measure(Corridor.segment(motion, middle))
		if part.status == "clear" and part.boundaries.is_empty():
			confirmed = part
			low = middle
		else:
			high = middle
			stop = part
	if stop.status == "clear":
		# Publish up to the preceding distinct instant first. A simultaneous
		# loss can then invalidate only the new foothold, not earlier movement.
		if confirmed.is_empty():
			confirmed = stop
		confirmed.status = "boundary"
		return confirmed
	if confirmed.is_empty():
		stop.at = motion.from
		stop.erase("holds")
		return stop
	confirmed.status = "prefix"
	confirmed.limit = {"status": stop.status, "at": high, "reason": stop.get("reason", []), "source": stop.get("source", "E4")}
	return confirmed

func run(motion: Dictionary, plans: Array) -> Dictionary:
	var candidates := Corridor.candidates(motion)
	if candidates.paths.is_empty():
		return _failure(candidates.decision, "E3" if _purpose == "sweep" else "D2")
	var best := {}
	for path in candidates.paths:
		var variant := motion.duplicate(true)
		variant.samples = path
		variant.others = _peers(variant, plans)
		var full := _measure(variant)
		if full.status == "clear":
			return _prefix(variant, full) if _purpose == "sweep" else full
		var report := _prefix(variant, full) if _purpose == "sweep" else full
		if best.is_empty() or report.at > best.at:
			best = report
		if report.status in ["obsolete", "cancelled", "forbidden", "invalid_request"]:
			return report
	return best
