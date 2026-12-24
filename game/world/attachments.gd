extends RefCounted
## All links have exactly one outward representation. Members are an inverse index.
var _edges: Dictionary

func _init(edges: Dictionary) -> void:
	_edges = edges

func stage(batch: Dictionary, rows: Dictionary) -> String:
	for participant in batch.intent:
		for id in participant.edits:
			var fields: Dictionary = participant.edits[id]
			if not fields.has("placement"):
				continue
			var old: Dictionary = rows[id].get("placement", {})
			var target: Dictionary = fields.placement
			for link in [old, target]:
				if not link.has("host"):
					continue
				var spec: Dictionary = _edges.get(link.get("relation", ""), {})
				if spec.get("writer") != participant.owner:
					return "wrong_link_owner"
			if target.has("host") and target.get("host") != old.get("host"):
				var spec: Dictionary = _edges[target.relation]
				if spec.has("requires") and not spec.requires.call(batch.intent, id, target.host):
					return "missing_contribution"
	for id in batch.patch:
		var delta: Dictionary = batch.patch[id]
		if not delta.has("placement") and not delta.has("present"):
			continue
		batch.links[id] = true
	var preview: Dictionary = batch.patch.duplicate(true)
	return apply(rows, preview, batch.links)

func _after(rows: Dictionary, patch: Dictionary, id: String) -> Dictionary:
	var value: Dictionary = rows.get(id, {}).duplicate()
	value.merge(patch.get(id, {}), true)
	return value

func apply(rows: Dictionary, patch: Dictionary, edges: Dictionary) -> String:
	var changed := {}
	for id in edges:
		var old: Dictionary = rows.get(id, {}).get("placement", {})
		var item := _after(rows, patch, id)
		var incoming: Dictionary = item.get("placement", {}) if item.present else {}
		for host in [old.get("host", ""), incoming.get("host", ""), id if not item.present else ""]:
			if host != "" and not changed.has(host):
				changed[host] = rows.get(host, {}).get("members", []).duplicate()
		if old.has("host"):
			changed[old.host].erase(id)
		if incoming.has("host"):
			var policy: Dictionary = _edges.get(incoming.get("relation", ""), {})
			var parent := _after(rows, patch, incoming.host)
			if policy.is_empty() or not parent.get("present", false):
				return "invalid_attachment"
			if policy.has("fits") and not policy.fits.call(item, parent):
				return "incompatible_attachment"
			if policy.has("admit") and (old.get("host")!=incoming.host or old.get("relation")!=incoming.relation):
				var admission: String = policy.admit.call(parent,true)
				if admission!="ok": return admission
			var visited := {id: true}
			var ancestor: String = incoming.host
			while not ancestor.is_empty():
				if visited.has(ancestor):
					return "attachment_cycle"
				visited[ancestor] = true
				ancestor = _after(rows, patch, ancestor).get("placement", {}).get("host", "")
			changed[incoming.host].append(id)
	for host in changed:
		var parent := _after(rows, patch, host)
		if not parent.get("present", false) and not changed[host].is_empty():
			return "still_attached"
		var counts := {}
		for id in changed[host]:
			var link: Dictionary = _after(rows, patch, id).placement
			var policy: Dictionary = _edges[link.relation]
			var pool: String = policy.get("pool", link.relation)
			counts[pool] = counts.get(pool, 0) + 1
			if policy.has("capacity") and counts[pool] > policy.capacity.call(parent):
				return "capacity_conflict"
		if not patch.has(host):
			patch[host] = {}
		patch[host].members = changed[host]
	return ""
