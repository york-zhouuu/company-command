extends RefCounted
## A packet is an impression at a particular revision. Only a personally read
## unaltered request can substantiate an invitation. Never infer truth here.
static func select(book: Dictionary, packet: Dictionary, query: Dictionary, at: int) -> Dictionary:
	for item in packet.view.items:
		if item.id!=query.get("source") or item.stale: continue
		var row: Dictionary = book.rows.get(item.id,{})
		if row.get("term")!=query.term or row.available>at or at>=row.stale_at: return {}
		var end := mini(packet.view.until,row.stale_at)
		if query.get("use")=="invitation":
			var raw: Dictionary = row.raw
			if row.kind!="B1" or raw.get("kind")!="request" or not raw.has("part") or raw.get("derived",false) or raw.get("temporary",false): return {}
			if raw.get("type")!="body" or not raw.get("read_at") is int or raw.read_at>at or not raw.get("sent_at") is int: return {}
			if raw.get("text","")=="" or raw.text!=item.get("text") or item.get("source")!=raw.get("author") or not item.uncertain.is_empty(): return {}
			end = mini(end,raw.get("part_until",raw.retain))
			if end<=at: return {}
			return {"ref":item.id,"at":item.at,"revision":item.revision,"sent_at":raw.sent_at,"author":raw.author,"text":item.text,"until":end}
		var result := {"ref":item.id,"revision":item.revision,"at":item.at,"kind":item.kind,
			"uncertain":item.uncertain.duplicate(),"location":item.get("location",{}).duplicate(true),"until":end}
		if item.kind=="B2":
			var hits := _controls(item.get("features",[]),query.get("label",""))
			if hits.size()==1:
				var sample := _sample(row,hits.front())
				if sample.is_empty(): return result
				result.sample = sample
				result.label = hits.front().label
				result.location = hits.front().location.duplicate()
			elif hits.size()>1: result.ambiguous = true
		return result
	return {}

static func _sample(row: Dictionary, control: Dictionary) -> Dictionary:
	for sample in row.get("control_samples",[]):
		if sample.value==control and sample.at<=row.available:
			return {"at":sample.at,"seq":sample.seq}
	return {}

static func _controls(features: Array, label: String) -> Array:
	var hits := []
	for f in features:
		if f.kind!="control" or not f.value is Dictionary or f.value.get("label")!=label: continue
		if f.value.get("location",{}).get("relative") is Vector3: hits.append(f.value)
	return hits

# Limits are in the observer's frame at the time of recognition. No search of
# the scene, no widening the window, and no substitution of a different face.
static func later(book: Dictionary, request: Dictionary, now: int, historical: bool) -> Dictionary:
	if not historical and (book.get("term")!=request.term or not book.get("awake",false) or not book.get("active",false)): return {}
	if not request.get("area") is AABB or not request.area.has_volume() or request.get("label","")=="": return {}
	var through: int = request.get("through",-1)
	if through<=request.after or through>book.revision: return {}
	if historical:
		for change in book.changes:
			if change.at<now and change.revision>through or change.at>now and change.revision<=through: return {}
	elif through!=book.revision: return {}
	var match_row := {}
	for row in book.rows.values():
		if row.kind!="B2" or row.term!=request.term or row.get("created",0)<=request.after or row.available>now or now>=row.stale_at: continue
		if row.created>through or row.lost.values().any(func(edge): return edge<=now): continue
		if row.raw.get("to",row.observed)==null or row.raw.get("to",row.observed)<request.arrived: continue
		if not historical and (row.stale or row.restricted or not row.lost.is_empty()): continue
		for feature in _controls(row.raw.get("features",[]),request.label):
			if not request.area.has_point(feature.location.relative): continue
			var sample := _sample(row,feature)
			if sample.is_empty() or sample.at<request.arrived or sample.seq<request.arrival_seq: continue
			if not match_row.is_empty():
				if match_row.location.relative!=feature.location.relative: return {"status":"ambiguous"}
				if row.created<=match_row.revision: continue
			match_row = {"status":"unique","sample":sample,"ref":row.id,"revision":row.created,"at":row.at,"until":row.stale_at,
				"location":feature.location.duplicate(),"label":feature.label}
	return match_row
