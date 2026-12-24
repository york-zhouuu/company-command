extends RefCounted
const Deadlines = preload("../core/deadlines.gd")
## Only personal values enter a packet. The dependency map never travels
## to a model, and no spatial operation acquires a world reader.
const Vault = preload("../runtime/vault.gd")
const Experience = preload("experience.gd")

static func key(s: Dictionary) -> String:
	return JSON.stringify([s.term,s.role,s.post,s.purpose,s.work,s.generation])

static func permits(s: Dictionary, row: Dictionary) -> bool:
	return s.role in ["C1","C3"]

static func matches(book: Dictionary, s: Dictionary, packet: Dictionary) -> bool:
	if packet.is_empty() or packet.term != book.term or packet.work != s.work or packet.purpose != s.purpose or packet.generation != s.generation:
		return false
	if s.package != "" and s.package != packet.view.package:
		return false
	if s.role=="X3" and (packet.role!=s.requester or s.work==""): return false
	if s.role in ["C4","X3","D2"]:
		return s.package != "" and packet.role in ["C1","C3"] and packet.post == s.post
	return packet.owner == key(s)

# Only the evidence path may rewind a revision. Live requests still require
# the original references to be current, including indirect causes.
static func dependencies(book: Dictionary, packet: Dictionary, original := false) -> Dictionary:
	var versions := {}
	var pending: Array = packet.versions.keys()
	var detail := true
	var may_quote := true
	var changed := false
	while not pending.is_empty():
		var ref = pending.pop_back()
		if versions.has(ref): continue
		var row: Dictionary = book.rows.get(ref,{})
		if row.is_empty() or row.get("id")!=ref: return {"status":"changed"}
		var revision: int = row.revision
		if revision>packet.view.version:
			if not original: return {"status":"changed"}
			changed = true
			revision = -1
			for i in range(book.changes.size()-1,-1,-1):
				var step: Dictionary = book.changes[i]
				if step.revision<=packet.view.version and ref in step.ids:
					revision = step.revision
					break
		if revision<0 or revision!=packet.versions.get(ref,revision): return {"status":"changed"}
		versions[ref] = revision
		var raw: Dictionary = row.raw
		var limited: bool = raw.has("part_until") and raw.part_until<raw.get("retain",9223372036854775807)
		var personal: bool = row.kind in ["B1","B2","C2","D1","feeling","interpretation","note","notice","recall","departure"]
		may_quote = may_quote and personal and not limited and not row.restricted and not raw.has("permit") and not raw.get("temporary",false)
		detail = detail and row.kind in ["B2","interpretation"]
		pending.append_array(row.causes)
	return {"status":"current","basis":JSON.stringify(versions,"",true,true).sha256_text(),
		"text_result":may_quote,"retain":may_quote and detail,"changed":changed}

static func check(book: Dictionary, s: Dictionary, packet: Dictionary, now: int) -> Dictionary:
	if not matches(book,s,packet):
		return {"status":"unavailable"}
	var view: Dictionary = packet.view
	if not Deadlines.before(now,view.until) or packet.get("closed",false):
		return {"status":"expired"}
	var changed := []
	for id in packet.versions:
		if book.rows[id].revision != packet.versions[id]:
			changed.append(id)
	if not changed.is_empty():
		return {"status":"changed","refs":changed}
	if dependencies(book,packet).status!="current": return {"status":"changed","refs":[]}
	return {"status":"current","version":view.version,"package":view.package,"until":view.until}

static func _group(book: Dictionary, s: Dictionary, id: String, now: int, p: Dictionary, work: Dictionary) -> Dictionary:
	var pending := [id]
	var items := {}
	var missing := false
	while not pending.is_empty():
		var ref = pending.pop_back()
		if items.has(ref):
			continue
		if book.rows.has(ref) and not Experience.received(work,book.rows[ref]): continue
		if not book.rows.has(ref) or not permits(s,book.rows[ref]):
			missing = true
			continue
		var value := Experience.retrieve(book,ref,now,0,p)
		if value.is_empty():
			missing = true
			continue
		value.erase("basis")
		items[ref] = value
		pending.append_array(value.conflicts)
	for item in items.values():
		item.conflicts = item.conflicts.filter(func(r): return items.has(r))
		if missing:
			item.uncertain.append("conflicting_account")
	return items

static func describe(item: Dictionary) -> String:
	var qualifiers := PackedStringArray()
	qualifiers.append(str(item.get("source",item.kind)))
	qualifiers.append("形成于 "+str(item.at))
	if item.get("observed") != null:
		qualifiers.append("事发 "+str(item.observed))
	if item.get("subjective",false):
		qualifiers.append("个人认识 "+str(item.confidence))
	if item.get("complete",true)==false or not item.get("gaps",[]).is_empty(): qualifiers.append("仅知部分内容")
	if item.has("experience_kind"): qualifiers.append("此前经历 "+str(item.experience_kind))
	if item.stale:
		qualifiers.append("可能过时")
	if not item.uncertain.is_empty():
		qualifiers.append("存疑 "+str(item.uncertain))
	if not item.conflicts.is_empty():
		qualifiers.append("说法有分歧 "+str(item.conflicts))
	for field in ["document_kind","part","gaps","source_gaps","limits","resolution","location","precision","mark"]:
		if item.has(field) and item[field] != {} and item[field] != []:
			qualifiers.append(field+" "+str(item[field]))
	var line: String = item.get("text","仅记得片段 "+str(item.traces))
	if item.get("text","") == "" and item.traces.is_empty():
		line = "记得曾经读过，无法复述原文" if item.get("read_impression",false) else "无可复述文字"
	return "- ["+item.id+"] "+line+" （"+"，".join(qualifiers)+"）"

static func build(book: Dictionary, s: Dictionary, args: Dictionary, p: Dictionary, now: int) -> Dictionary:
	var until := mini(mini(s.until,now+p.lifetime),args.get("until",s.until))
	var room := mini(p.budget,args.get("budget",p.budget))
	if not Deadlines.before(now,until) or room <= 0:
		return {"status":"invalid_range"}
	var owner := key(s)
	var work: Dictionary = book.work.get(owner,{})
	if not work.is_empty() and work.phase != "active":
		return {"status":"inactive"}
	var refs: Array = args.get("refs",work.get("refs",[])).duplicate()
	var question: String = args.get("question",work.get("question",""))
	var ranked := []
	var fixed := not refs.is_empty()
	if not fixed:
		refs = book.rows.keys()
		refs.reverse()
	for id in refs:
		if not book.rows.has(id) or not permits(s,book.rows[id]):
			if fixed:
				return {"status":"unavailable"}
			continue
		var row: Dictionary = book.rows[id]
		if not Experience.received(work,row): continue
		var focus: Dictionary = book.focus.get(id,{})
		var score := int(focus.get("owner") == owner) + int(book.attention.get(id,{}).get("owner") == owner)
		if not fixed and row.kind in ["feeling","prior"] and score==0 and question=="": continue
		if question != "":
			var visible := Experience.retrieve(book,id,now,0,p)
			if visible.is_empty(): continue
			if not fixed and row.kind in ["feeling","prior"] and score==0 and not Experience.matches_cue(visible,question): continue
			for facet in visible.traces:
				if visible.traces[facet].any(func(t): return question.contains(t)):
					score += 1
		ranked.append({"id":id,"score":score,"rank":ranked.size()})
	ranked.sort_custom(func(a,b): return a.score > b.score if a.score != b.score else a.rank < b.rank)
	var versions := {}
	var items := []
	var lines := PackedStringArray()
	var more := []
	for candidate in ranked:
		var id: String = candidate.id
		if versions.has(id):
			continue
		var group := _group(book,s,id,now,p,work)
		if group.is_empty():
			continue
		var chunk := PackedStringArray()
		for item in group.values():
			chunk.append(describe(item))
		var cost := maxi("\n".join(chunk).length(),JSON.stringify(group.values()).length())+1
		if cost > room:
			more.append(id)
			continue
		room -= cost
		lines.append_array(chunk)
		items.append_array(group.values())
		for item in group.values():
			versions[item.id] = item.revision
	if not more.is_empty() and (items.is_empty() or fixed or ranked[0].id in more):
		return {"status":"narrow_scope","refs":more}
	var view := {"status":"ok","package":Vault.identity(),"items":items,"text":"\n".join(lines),
		"complete":more.is_empty(),"version":book.revision,"at":now,"until":until,"more":more,"work":s.work,"question":question}
	book.packets[view.package] = {"owner":owner,"role":s.role,"work":s.work,"purpose":s.purpose,"term":s.term,
		"generation":s.generation,"post":s.post,"versions":versions,"view":view}
	return view

static func space(view: Dictionary) -> Dictionary:
	var map := {"revision":view.version,"nodes":{},"edges":[],"areas":[],"accuracy":{},"unlocated":[]}
	var pending := []
	for item in view.items:
		var aliases: Array = item.traces.get("place",[]).duplicate()
		var loc: Dictionary = item.get("location",{})
		var node := {"source":item.id,"aliases":aliases,"frontier":true,"at":item.at,"stale":item.stale}
		if loc.get("relative") is Vector3:
			node.merge({"frame":"self/"+item.id,"point":loc.relative,"floor":loc.get("floor",""),"error":loc.get("error",0.0)})
		if loc.has("error"):
			map.accuracy[item.id] = loc.error
		if not loc.is_empty() or not aliases.is_empty():
			map.nodes[item.id] = node
			if not node.has("point"):
				map.unlocated.append(item.id)
		if item.get("mark") is Dictionary:
			map.accuracy[item.id] = item.get("precision","reported")
			map.unlocated.append({"source":item.id,"mark":item.mark})
		for feature in item.get("features",[]):
			if feature.kind == "travel":
				var start: String = item.id+"/departure"
				map.nodes[start] = {"source":item.id,"frontier":false,"aliases":[]}
				map.nodes[item.id] = node
				map.edges.append({"id":item.id+"/travel","from":start,"to":item.id,"source":item.id,
					"distance":feature.value,"doubt":true,"at":item.at})
				continue
			if not feature.get("value") is Dictionary:
				continue
			var v: Dictionary = feature.value.duplicate(true)
			v.source = item.id
			v.doubt = item.stale or not item.uncertain.is_empty() or not item.conflicts.is_empty()
			if feature.kind == "anchor" and v.get("id") is String:
				if not map.nodes.has(v.id):
					map.nodes[v.id] = v
				else:
					map.unlocated.append(item.id)
			elif feature.kind in ["connection","area"]:
				pending.append({"kind":feature.kind,"value":v})
	for entry in pending:
		var v: Dictionary = entry.value
		if entry.kind == "connection" and map.nodes.has(v.get("from")):
			v.id = v.get("id",v.source)
			if not map.nodes.has(v.get("to")):
				v.to = ""
				v.conjecture = true
			map.edges.append(v)
		elif entry.kind == "area" and v.get("bounds") is AABB and v.get("anchors") is Array and v.has("frame") and v.has("floor"):
			if v.anchors.all(func(a): return map.nodes.has(a) and map.nodes[a].get("frame") == v.frame and map.nodes[a].get("floor") == v.floor and map.nodes[a].has("point") and v.bounds.has_point(map.nodes[a].point)):
				v.id = v.get("id",v.source)
				map.areas.append(v)
		else:
			map.unlocated.append(v.source)
	return {"status":"ok","package":view.package,"at":view.at,"until":view.until,"material":map}
