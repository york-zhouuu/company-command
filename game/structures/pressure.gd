extends RefCounted
## H2. Only contacts of this particular solid participate. Fixed supports
## take their share too. A change closes the previous interval at this cut.
const Frame = preload("frame.gd")

static func contacts_for(part: Dictionary, prior: Dictionary, at: int, kit: Dictionary) -> Dictionary:
	var contacts: Dictionary = part.get("resting",{}) if not part.get("moving",false) and not part.pieces.is_empty() else {}
	var vertical := 0.0
	for hit in contacts.values():
		vertical += maxf(0,hit.normal.y)
	var current := {}
	if vertical > 0:
		var weight: float = Frame.describe(part,kit).mass * kit.gravity
		for other in contacts:
			var hit: Dictionary = contacts[other]
			if hit.kind in ["terrain","ground","fixture","building"] or hit.normal.y<=0 or weight<=0:
				continue
			var next := hit.duplicate(true)
			next.load = weight*hit.normal.y/vertical
			next.since = prior.get(other,{}).get("since",at)
			current[other] = next
	return current

static func redistribute(id: String, part: Dictionary, prior: Dictionary, held: Dictionary, at: int, kit: Dictionary, out) -> void:
	var current := contacts_for(part,prior,at,kit)
	var keys := prior.keys()
	for other in current:
		if not prior.has(other):
			keys.append(other)
	keys.sort()
	for other in keys:
		var before: Dictionary = prior.get(other,{})
		var after: Dictionary = current.get(other,{})
		if after == before:
			continue
		var change := "end" if after.is_empty() else ("begin" if before.is_empty() else "change")
		var hit: Dictionary = before if after.is_empty() else after
		var event := {"part":id,"change":change,"point":hit.point,"normal":-hit.normal,
			"from":before.get("since",at),"to":at,"load":after.get("load",0.0),"previous":before.get("load",0.0)}
		if not after.is_empty():
			after.since = at
		out.result.record.get_or_add("pressure",{}).get_or_add(id,{})[other] = event
		out.lost(other,hit.kind,"pressure",event)
	if not current.is_empty():
		held[id] = current
