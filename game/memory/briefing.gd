extends RefCounted
## P5. Passive rendering of the current impression does not perform recall.
const Experience = preload("experience.gd")
var edition = preload("../runtime/edition.gd").new()
var patches: Callable

func prepare(scope: Dictionary, book: Dictionary, at: int, profile: Dictionary) -> Dictionary:
	var visible := {}
	if not scope.is_empty() and book.get("active",false) and book.term==scope.term:
		for id in book.rows:
			var row: Dictionary = book.rows[id]
			if row.term!=scope.term or row.restricted or row.kind not in ["B1","B2","C2","notice","D1"]: continue
			if row.raw.has("note") or row.available>at: continue
			var item := Experience.retrieve(book,id,at,0,profile)
			for field in ["revision","id","basis","traces","features","reference","permit","conflicts"]: item.erase(field)
			if item.is_empty(): continue
			item.available = row.available
			item.origin = "impression"
			if row.kind=="D1":
				item.origin = "feedback"
				item.request = row.raw.id
				item.closed = row.raw.kind!="clarify"
				item.result = row.raw.kind
			elif row.kind=="notice":
				item.origin = "notice"
			elif row.kind in ["B1","C2"]:
				if row.raw.has("reference") and book.known.has(row.raw.reference) and row.raw.has("text") and not row.raw.get("temporary",false) and row.raw.get("retain",row.raw.get("until",0))>at and item.has("text"):
					item.origin = "consulted"
				for field in ["processing","source_gaps","derived","precision","limits"]:
					if row.raw.has(field): item[field] = row.raw[field]
			elif row.kind=="B2" and not item.get("location",{}).is_empty():
				var patch: Dictionary = patches.call(scope.actor,row.raw.source_event,at)
				if not patch.is_empty():
					item.location = patch.location
					if not item.stale and at<patch.until:
						item.until = patch.until
						if patch.has("surface"): item.surface = patch.surface
			if not item.has("text") and item.get("location",{}).is_empty() and not item.has("result"): continue
			visible[id] = item
		for id in visible:
			var conflict := false
			for other in book.rows[id].conflicts:
				if visible.has(other):
					conflict = true
					break
			visible[id].disputed = conflict
	edition.publish(scope,visible)
	return edition.port()
