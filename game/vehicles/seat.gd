extends RefCounted
## H3 interprets an E2 row. A jam prevents a voluntary exit even if the
## occupant is still supported. Loss of support itself is resolved by H3.
static func admission(row: Dictionary, entering: bool) -> String:
	if not row.has("kind"): return "missing_basis"
	if not row.has("capacity"): return "not_a_resource"
	if row.kind!="component": return "ok"
	var hull: Dictionary = row.get("hull",{})
	if not hull.get("usable") is bool or not hull.get("trapped") is bool: return "missing_basis"
	if entering and not hull.usable: return "unavailable"
	if not entering and hull.trapped: return "trapped"
	return "ok"
