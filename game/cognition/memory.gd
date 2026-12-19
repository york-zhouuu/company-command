extends RefCounted
## B3. Only processed evidence enters a person's ledger. A retrieval index
## can be rebuilt from the ledger. A recollection and a delivered brief cannot.
var expression: Callable
var association := ""
var indexed := true
var _people := {}
var _index := {}
var reads := 0
var visits := 0
var letters := 0

func _init(ids: Array) -> void:
	for id in ids:
		_people[id] = {"entries":[], "recalls":[], "briefs":[], "mail":{}, "attempts":[], "impressions":[]}
		_index[id] = {}

func _add(who: String, entry: Dictionary) -> void:
	_people[who].entries.append(entry)
	if indexed:
		_index[who].get_or_add(entry.field,[]).append(entry)

func receive(who: String, fragment: Dictionary) -> bool:
	return remember(who,fragment,fragment.seen)

func remember(who: String, source: Dictionary, processed: int) -> bool:
	var person: Dictionary = _people[who]
	if source.seen > processed or source.get("arrived",0) > processed:
		return false
	for prior in person.entries:
		if prior.id == source.id:
			return true
	var item := source.duplicate(true)
	item.processed = processed
	item.origin = source.get("origin",source.id)
	_add(who,item)
	return true

func has_notice(who:String,key:String,arrived:int) -> bool:
	return _people.get(who,{}).get("mail",{}).get(key,{}).get("arrived",-1)==arrived

func deliver(who: String, key: String, title: String, arrived: int) -> void:
	_people[who].mail[key] = {"title":title,"arrived":arrived}

func read_source(who: String, key: String, original: Dictionary, at: int, allowed: bool) -> bool:
	var box: Dictionary = _people[who].mail.get(key,{})
	if not allowed or box.is_empty() or at < box.arrived:
		return false
	var item := original.duplicate(true)
	item.arrived = box.arrived
	item.kind = "原件"
	item.id = key + "/read/%d" % at
	item.origin = key
	return remember(who,item,at)

func _records(who: String, field: String, at: int) -> Array:
	reads += 1
	var records: Array = _index[who].get(field,[]) if indexed else _people[who].entries
	visits += records.size()
	return records.filter(func(e): return e.field == field and e.processed <= at)

# Independent accounts survive. Supersession is scoped to the same field.
func accounts(who: String, field: String, at: int) -> Array:
	var result := {}
	var obsolete := {}
	for e in _records(who,field,at):
		if e.has("corrects"):
			obsolete[e.corrects] = true
		if not result.has(e.origin) or e.seen > result[e.origin].seen or e.kind=="原件":
			result[e.origin] = e
	for old in obsolete:
		result.erase(old)
	return result.values().duplicate(true)

func latest(who: String, field: String, at: int) -> Dictionary:
	var best := {}
	for item in accounts(who,field,at):
		if best.is_empty() or item.seen >= best.seen:
			best = item
	return best

func infer(who: String, at: int, field: String, claim: String, based_on: String) -> bool:
	var source := latest(who,based_on,at)
	if source.is_empty():
		return false
	return remember(who,{"id":"inference/%s/%d"%[field,at],"field":field,
		"kind":"推断","value":"推测 · "+claim,"basis":[source.id],"seen":at},at)

# A change in retained detail is distinct from failing to retrieve it once.
func fade(who: String, field: String, at: int) -> void:
	var e := latest(who,field,at)
	if not e.is_empty():
		_people[who].impressions.append({"at":at,"source":e.id,"value":_vague(e)})

func _vague(entry: Dictionary) -> String:
	if expression.is_valid():
		return expression.call("vague",entry,{}).get("value","记不清细节")
	return "记不清细节"

func _impression(who: String, e: Dictionary, at: int) -> String:
	for change in _people[who].impressions:
		if change.at <= at and change.source==e.id:
			return change.value
	return e.value

func recall(who: String, field: String, at: int, mode: String = "clear") -> Dictionary:
	var e := latest(who,field,at)
	var item := {"at":at,"field":field,"value":"","mode":mode,"basis":[],"seen":-1,"kind":"未知"}
	if not e.is_empty():
		item.basis = [e.id]
		item.seen = e.seen
		item.kind = e.kind
		item.value = _impression(who,e,at)
		match mode:
			"forgot":
				item.value = ""
			"vague":
				item.value = _vague(e)
			"confused":
				if expression.is_valid():
					var other := latest(who,association,at)
					var recalled: Dictionary = expression.call(mode,e,other)
					item.value = recalled.get("value",item.value)
					item.basis.append_array(recalled.get("extra",[]))
	_people[who].recalls.append(item.duplicate(true))
	return item

# Preserve constraints before spending the remaining space on optional context.
# No access to the world, originals or unread message bodies here.
func brief(who: String, at: int, purpose: String, fields: Array, budget: int, required: Array = [], watch_kind := "") -> Dictionary:
	var b := {"who":who,"at":at,"purpose":purpose,"scope":watch_kind,"version":_version(who,watch_kind,at),"text":"","basis":[],"omitted":[],"complete":true,"fields":{}}
	var lines := []
	for field in required + fields:
		if b.fields.has(field):
			continue
		var item := latest(who,field,at)
		if item.is_empty():
			b.fields[field] = ""
			if field in required:
				b.complete = false
			continue
		b.fields[field] = item.id
		var line := _impression(who,item,at)
		for used in _people[who].recalls:
			if used.at==at and used.field==field and item.id in used.basis:
				line = used.value
		if line.is_empty():
			b.omitted.append(item.id)
			if field in required:
				b.complete = false
			continue
		if line in lines:
			b.basis.append(item.id)
		elif line.length()+int(not lines.is_empty()) <= budget:
			budget -= line.length()+int(not lines.is_empty())
			lines.append(line)
			b.basis.append(item.id)
		else:
			b.omitted.append(item.id)
			if field in required:
				b.complete = false
	b.text = "。".join(lines) if b.complete else "材料不完整，请分段查阅"
	if not b.complete:
		b.omitted.append_array(b.basis)
		b.basis = []
	letters += b.text.length()
	_people[who].briefs.append(b.duplicate(true))
	return b.duplicate(true)

func _version(who: String, kind: String, at: int) -> String:
	if not kind.is_empty():
		var rows: Array = _people[who].entries
		for i in range(rows.size()-1,-1,-1):
			if rows[i].kind==kind and rows[i].processed<=at:
				return rows[i].id
	return ""

# A direct observation may support an immediate response. Historical recall
# goes through recall() instead, without restoring lost precision.
func material(who: String, at: int, purpose: String, fields: Array, scope := "") -> Dictionary:
	var delivery := {"who":who,"at":at,"purpose":purpose,"fields":{},"facts":[],
		"scope":scope,"version":_version(who,scope,at)}
	for field in fields:
		var item := latest(who,field,at)
		delivery.fields[field] = item.get("id","")
		if not item.is_empty():
			var retained := _impression(who,item,at)
			if retained!=item.value:
				item={"id":item.id,"seen":item.seen,"kind":"印象","field":field,"value":retained}
			delivery.facts.append(item)
	return delivery

func current(who: String, draft: Dictionary, at: int) -> bool:
	if draft.who!=who or draft.at>at or draft.version!=_version(who,draft.scope,at):
		return false
	for field in draft.fields:
		if latest(who,field,at).get("id","") != draft.fields[field]:
			return false
		for change in _people[who].impressions:
			if change.source==draft.fields[field] and change.at>draft.at and change.at<=at:
				return false
	return true

func attempt(who: String, at: int, recall_record: Dictionary, text: String, sent: bool, reason: String) -> void:
	var cited: bool = not recall_record.basis.is_empty() and not recall_record.value.is_empty()
	_people[who].attempts.append({"at":at,"text":text,"sent":sent,"reason":reason,
		"basis":recall_record.basis.duplicate(),"unsupported":not cited,"verified":false})

func review(who: String, at: int) -> Dictionary:
	var person: Dictionary = _people[who]
	var view := {}
	view.entries = person.entries.filter(func(e): return e.processed <= at).duplicate(true)
	for key in ["recalls","briefs","attempts","impressions"]:
		view[key] = person[key].filter(func(e): return e.at <= at).duplicate(true)
	return view

func save() -> Dictionary:
	return _people.duplicate(true)

func restore(data: Dictionary, at: int) -> bool:
	for who in _people:
		if not data.get(who,{}).has_all(_people[who].keys()):
			return false
		for e in data[who].entries:
			if e.processed > at:
				return false
	_people = data.duplicate(true)
	for who in _people:
		_index[who] = {}
		if indexed:
			for e in _people[who].entries:
				_index[who].get_or_add(e.field,[]).append(e)
	return true
