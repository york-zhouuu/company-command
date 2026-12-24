extends RefCounted
## C2. Append-only endorsements. The original wording and who could see it
## are facts of the issue date. A correction never edits that original.
const Values = preload("../world/contract.gd")
const HONOUR := {"nominate":[""],"approve":["nominate"],"decline":["nominate"],"award":["approve"],"revoke":["award"]}
var records := {}
var _initial := {}
var _pending := {}
var _outcomes := {}
var _reader
var _qualifications
var _authorize: Callable
var _person: Callable
var _start: int
var _branch: String
var channel

func install(source: Dictionary, reader, skills, authorize: Callable, person: Callable, start: int, branch: String) -> void:
	_initial = source
	_reader = reader
	_qualifications = skills
	_authorize = authorize
	_person = person
	_start = start
	_branch = branch

static func transition(history: Array, input: Dictionary, author: String, now: int, citations := []) -> Dictionary:
	if not Values.plain(input) or not input.get("id") is String or input.id=="" or author=="": return {}
	if not input.get("text") is String or input.text.strip_edges()=="" or input.get("disclosure") not in ["private","unit","subject"]: return {}
	if not input.get("source") is String or input.source=="" or not input.get("revision") is int: return {}
	if citations.any(func(item):return item.id==input.id): return {}
	var op: String = input.get("op","")
	var previous := {}
	for item in history:
		if item.get("id")==input.id: previous = item
	if previous.get("revision",0)+1!=input.revision or previous.get("since",0)>now: return {}
	if not previous.is_empty() and previous.disclosure!=input.disclosure: return {}
	if HONOUR.has(op):
		if previous.get("op","") not in HONOUR[op] or previous.get("author")==author and op=="approve": return {}
	elif op=="correct":
		if previous.is_empty() or previous.op in ["self","qualify","withdraw"] or HONOUR.has(previous.op): return {}
	elif op in ["self","evaluation","trust","education","promotion","unit","transfer","return","appointment","loan","qualify","withdraw"]:
		if not previous.is_empty(): return {}
	else: return {}
	if not input.get("until",9223372036854775807) is int or input.get("until",9223372036854775807)<=now: return {}
	var basis: Array = []
	if not input.get("basis",[]) is Array: return {}
	for ref in input.get("basis",[]):
		if not ref is Dictionary or not ref.get("id") is String or not ref.get("revision") is int: return {}
		var source := {}
		for row in history+citations:
			if row.id==ref.id and row.revision==ref.revision: source = row
		if source.is_empty() or source.since>now or source.disclosure!=input.disclosure and source.disclosure!="unit": return {}
		if source.disclosure=="private" and source.author!=author: return {}
		basis.append({"id":ref.id,"revision":ref.revision})
	var record := {"id":input.id,"op":op,"author":author,"source":input.source,"since":now,"revision":input.revision,
		"until":input.get("until",9223372036854775807),"text":input.text,"disclosure":input.disclosure}
	if not basis.is_empty(): record.basis = basis
	return record

func request(identity: Dictionary, input: Dictionary) -> Dictionary:
	if identity.is_empty() or not Values.plain(input): return {"status":"unavailable"}
	var key := JSON.stringify([_branch,identity.actor,identity.term,input.get("request")])
	if not input.get("request") is String or input.request=="": return {"status":"invalid"}
	if _outcomes.has(key):
		if _outcomes[key].input!=input: return {"status":"conflict"}
		return _outcomes[key].result.duplicate(true)
	var subject: String = input.get("actor","")
	var person: String = _person.call(subject)
	var cut: Dictionary = _reader.cursor()
	if person=="" or not _authorize.call(identity,input,cut): return {"status":"unavailable"}
	if _pending.has(person): return {"status":"busy"}
	var event := transition(history(person),input,_person.call(identity.actor),cut.at+_start,_initial.get(person,{}).get("citations",[]))
	if event.is_empty(): return {"status":"conflict"}
	var revision := {"event":event,"subject":subject,"person":person,"identity":identity,"key":key,"input":input.duplicate(true)}
	var answer := {"status":"recorded"}
	if event.op in ["qualify","withdraw"]:
		var grant: Dictionary = _qualifications.issue(person,input,event)
		if grant.is_empty(): return {"status":"invalid_scope"}
		revision.grant = grant
		var ticket: Dictionary = channel.plan(key,0,cut.at,revision)
		if ticket.status!="scheduled": return {"status":ticket.status}
		_pending[person] = key
		answer.status = "submitted"
	else: records.get_or_add(person,[]).append(event)
	_outcomes[key] = {"input":input.duplicate(true),"result":answer}
	return answer.duplicate()

func prepare(job: Dictionary, at: int) -> Dictionary:
	var change: Dictionary = job.data
	var cut: Dictionary = _reader.cursor()
	if change.key!=_pending.get(change.person) or change.event.since!=at+_start or not _authorize.call(change.identity,change.input,cut):
		return {"result":{"status":"obsolete"}}
	var draft = _reader.begin(change.key,change.subject,"qualification_publication",cut)
	if draft.read(change.subject,["identity","qualifications"]).get("qualifications")!=_qualifications.publication(change.person,_start):
		return {"result":{"status":"changed"}}
	draft.set_fact(change.subject,"qualifications",_qualifications.publication(change.person,_start,[change.grant]))
	return {"group":draft}

func settled(job: Dictionary, result: Dictionary) -> void:
	var row: Dictionary = job.data
	_pending.erase(row.person)
	_outcomes[row.key].result.status = result.status
	if result.status!="applied": return
	_qualifications.changes.get_or_add(row.person,[]).append(row.grant)
	records.get_or_add(row.person,[]).append(row.event)

func history(person: String) -> Array:
	return _initial.get(person,{}).get("career",[])+records.get(person,[])

static func disclosed(events: Array, subject: String, reader: String, at: int, citations := []) -> Array:
	var visible := []
	var revisions := {}
	for fact in citations:
		if fact.since<=at: revisions[fact.id] = fact
	for item in events:
		if item.get("since",0)>at: continue
		if item.get("disclosure")!="unit" and not (reader!="" and (item.get("author")==reader or item.get("disclosure")=="subject" and subject==reader)): continue
		var row: Dictionary = item.duplicate(true)
		if revisions.has(item.id): revisions[item.id].revised = true
		revisions[item.id] = row
		visible.append(row)
	for row in visible:
		for ref in row.get("basis",[]):
			if revisions.get(ref.id,{}).get("revision",0)>ref.revision or revisions.get(ref.id,{}).get("revised",false): row.source_revised = true
	return visible

# Membership is a roster fact. A reader of the roster need not be a reader
# of the petition, its reasons or its sources. Keep only effective changes.
static func roster_changes(events: Array, at: int) -> Array:
	var changes := []
	for row in events:
		if row.op not in ["unit","transfer","loan","return"] or not row.has("before") or row.since>at: continue
		var change := {"op":row.op,"since":row.since,"before":row.before,"home":row.get("home",row.before),"unit":row.unit}
		if row.op=="loan": change.until = row.until
		changes.append(change)
	return changes

# The home unit survives temporary attachments. A return ends the
# current attachment even if the original loan still has time left.
static func affiliation(home: String, events: Array, at: int) -> Dictionary:
	var first := true
	var serving := ""
	for row in events:
		if row.op not in ["unit","transfer","loan","return"] or not row.has("before"): continue
		if first:
			home = row.get("home",row.before)
			first = false
		if row.since>at: continue
		serving = ""
		if row.op=="loan":
			if row.until>at: serving = row.unit
		elif row.op!="return": home = row.unit
	return {"home":home,"serving":home if serving=="" else serving}

static func organization(event: Dictionary, profile: Dictionary, prior: Array, unit: String) -> bool:
	var assignment := affiliation(profile.unit,prior,event.since)
	if event.op=="loan" and (event.until==9223372036854775807 or assignment.home!=assignment.serving): return false
	if event.op=="return" and (unit!=assignment.home or assignment.home==assignment.serving): return false
	if event.op!="return" and unit==assignment.serving and (event.op=="loan" or unit==assignment.home): return false
	event.before = assignment.serving
	event.home = assignment.home
	event.unit = unit
	return true

const TOPICS := ["career","practice","certificates","terms","history"]

const DATES := {"career":"since","practice":"finished_us","certificates":"since","terms":"published_us","history":"published_us"}

# Work only on the version already disclosed to this reader. A later
# announcement must not reveal a missing member at an earlier date.
static func _visible_at(source: Dictionary, scope: Dictionary) -> Dictionary:
	var row := source.duplicate(true)
	var at := mini(scope.get("at",row.publication_us),row.publication_us)
	var assignment := affiliation(row.unit,row.affiliations,at)
	row.unit = assignment.home
	row.serving = assignment.serving
	if at<row.publication_us:
		row.publication_us = at
		row.erase("fields")
		if row.has("status"): row.status = "unknown"
		for field in TOPICS:
			row[field] = row[field].filter(func(event):return event.get(DATES[field],-1)>=0 and event[DATES[field]]<=at)
		var references := []
		for event in row.history:
			if event.outcome=="missing" and not row.history.any(func(other):return other.get("original")=={"battle":event.battle,"branch":event.branch,"seq":event.seq}):
				event.erase("contributions")
			for fact in event.get("contributions",[]):
				if fact.has("id"): references.append({"id":fact.id,"revision":fact.revision,"since":fact.since_us,"revised":fact.get("revised",false)})
		for event in row.career:
			event.erase("revised")
			event.erase("source_revised")
		row.career = disclosed(row.career,row.id,"",at,references)
	if scope.has("after"):
		for field in TOPICS:
			row[field] = row[field].filter(func(event):return event.get(DATES[field],-1)>scope.after)
	return row

static func _matches(row: Dictionary, scope: Dictionary) -> bool:
	if scope.has("unit") and scope.unit not in [row.unit,row.serving]: return false
	if scope.has("name") and not row.name.contains(scope.name): return false
	if scope.has("battle") and not row.history.any(func(event):return event.battle==scope.battle): return false
	var by_event := scope.has("event") or scope.has("event_unit")
	if not scope.has("source") and not by_event: return true
	if not by_event:
		for field in ["career","practice","certificates"]:
			if row[field].any(func(item):return item.source==scope.source): return true
	for record in row.history:
		if scope.has("battle") and scope.battle!=record.battle: continue
		for fact in record.get("contributions",[]):
			if scope.has("source") and fact.source!=scope.source: continue
			if scope.has("event") and fact.get("id")!=scope.event: continue
			if scope.has("event_unit") and fact.get("unit")!=scope.event_unit: continue
			return true
	return false

static func _citation(event: Dictionary) -> Dictionary:
	if event.has("source"): return {"source":event.source,"revision":event.get("revision",1)}
	return {"battle":event.battle,"branch":event.branch,"ref":event.get("term",event.get("seq"))}

# Each fact or changed fact consumes one slot, including for a single
# long career. The cursor never points into the unfiltered record.
static func _material(row: Dictionary, prior: Dictionary, scope: Dictionary) -> Dictionary:
	var header := {}
	var facts := []
	var summary: bool = scope.get("summary",false)
	for field in ["id","name","unit","serving","status","publication_us","fields"]:
		if not row.has(field): continue
		header[field] = row[field]
		if field not in ["id","publication_us"] and scope.has("compare_with") and row[field]!=prior.get(field):
			header.get_or_add("changes",{})[field] = {"before":prior.get(field),"now":row[field]}
	for topic in scope.get("topics",TOPICS):
		var entries: Array = row[topic]
		var earlier: Array = prior.get(topic,[])
		if summary: header.get_or_add("counts",{})[topic] = entries.size()
		for event in entries:
			facts.append({"topic":topic,"value":_citation(event) if summary else event,
				"added":scope.has("compare_with") and event not in earlier})
		for event in earlier:
			if event not in entries: facts.append({"topic":topic,"value":_citation(event) if summary else event,"previous":true})
	return {"header":header,"facts":facts}

static func page(members: Dictionary, request: Dictionary, audience: Array, baseline := {}) -> Dictionary:
	var materials := []
	if not Values.plain(request): return {"error":"invalid_request"}
	for field in ["at","after","count","budget"]:
		if request.has(field) and (not request[field] is int or request[field]<0): return {"error":"invalid_request"}
	if not request.get("topics",[]) is Array or not request.get("topics",[]).all(func(name):return name in TOPICS): return {"error":"invalid_topic"}
	if not request.get("cursor",{}) is Dictionary or not request.get("summary",false) is bool: return {"error":"invalid_request"}
	var ids := members.keys()
	for person in baseline:
		if not members.has(person): ids.append(person)
	ids.sort()
	var scope := request.duplicate(true)
	var cursor: Dictionary = scope.get("cursor",{})
	scope.erase("cursor")
	var limit: int = scope.get("count",20)
	var budget: int = scope.get("budget",64)
	if limit<1 or budget<1 or not scope.get("people",[]) is Array or not scope.get("name","") is String: return {"error":"invalid_request"}
	for id in ids:
		if not scope.get("people",[]).is_empty() and id not in scope.people: continue
		var row := _visible_at(members[id],scope) if members.has(id) else {}
		var prior := _visible_at(baseline[id],scope) if baseline.has(id) else {}
		if (row.is_empty() or not _matches(row,scope)) and (prior.is_empty() or not _matches(prior,scope)): continue
		var present := not row.is_empty()
		if not present:
			row.id = id
			for topic in TOPICS: row[topic] = []
		var material := _material(row,prior,scope)
		if scope.has("compare_with"):
			material.header.visible = {"selected":present,"comparison":not prior.is_empty()}
			if not present:
				for field in ["name","unit","serving","status"]:
					if prior.has(field): material.header.get_or_add("changes",{})[field] = {"before":prior[field]}
		materials.append(material)
	var view := var_to_bytes([audience,scope,materials]).hex_encode().sha256_text()
	if not cursor.get("offset",0) is int or not cursor.get("index",0) is int: return {"error":"refresh"}
	var offset: int = cursor.get("offset",0)
	var index: int = cursor.get("index",0)
	if offset<0 or offset>materials.size() or index<0 or not cursor.is_empty() and cursor.get("view")!=view: return {"error":"refresh"}
	var rows := []
	while offset<materials.size() and rows.size()<limit and budget>0:
		var item: Dictionary = materials[offset].header.duplicate(true)
		var facts: Array = materials[offset].facts
		if index>facts.size(): return {"error":"refresh"}
		while index<facts.size() and budget>0:
			var fact: Dictionary = facts[index]
			if not fact.has("previous"): item.get_or_add(fact.topic,[]).append(fact.value)
			if fact.get("previous",false) or fact.get("added",false):
				item.get_or_add("changes",{}).get_or_add(fact.topic,{}).get_or_add("previous" if fact.has("previous") else "added",[]).append(fact.value)
			index += 1
			budget -= 1
		rows.append(item)
		if index==facts.size():
			index = 0
			offset += 1
	return {"rows":rows,"cursor":{"offset":offset,"index":index,"view":view} if offset<materials.size() else {}}

func capture() -> Dictionary:
	return {"records":records,"pending":_pending,"outcomes":_outcomes,"certificates":_qualifications.changes}

func restore(saved: Dictionary) -> bool:
	for field in capture():
		if not saved.get(field) is Dictionary: return false
	for person in saved.pending:
		var id: String = saved.pending[person]
		if not saved.outcomes.has(id) or channel.result(id).status!="pending": return false
	records = saved.records
	_pending = saved.pending
	_outcomes = saved.outcomes
	_qualifications.changes = saved.certificates
	return true
