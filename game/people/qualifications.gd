extends RefCounted
## C2 evaluates the person's evidenced qualifications at a particular time.
## A catalog definition, rank, or material supplied by a reader does not grant one.
const Catalog = preload("../resources/personnel_catalog.gd")
const Values = preload("../world/contract.gd")

var _people := {}
var _earned := {}
var changes := {}
var _catalog: Callable
var _covers: Callable
var _practice: Callable

func install(profiles: Dictionary, lookup: Callable, covers: Callable, practice: Callable) -> String:
	var people := {}
	for person in profiles:
		var profile: Dictionary = profiles[person]
		var certificates = profile.get("qualifications",[])
		var activities = profile.get("practice",[])
		if not certificates is Array or not activities is Array:
			return "invalid_professional_evidence/"+person
		var revisions := {}
		for item in certificates:
			if not item is Dictionary or not Values.plain(item) or not _reference(item.get("source")):
				return "invalid_certificate_source/"+person
			if not _key(item.get("code")) or not _key(item.get("profession")) or not _key(item.get("skill")) or not item.get("catalog_revision") is int or item.catalog_revision<=0:
				return "unknown_qualification/"+person
			if not item.get("revision") is int or not item.get("since") is int or not item.get("until") is int or not item.get("revoked",false) is bool:
				return "invalid_certificate_term/"+person
			if not item.get("scopes") is Array or item.scopes.is_empty():
				return "missing_original_scope/"+person
			var scopes := {}
			for scope in item.scopes:
				if not Catalog.valid_scope(scope) or scopes.has(Catalog.scope_key(scope)):
					return "invalid_original_scope/"+person
				scopes[Catalog.scope_key(scope)] = true
			var previous: Dictionary = revisions.get(item.code,{})
			if item.revision!=previous.get("revision",0)+1 or item.since<previous.get("since",0) or item.until<=item.since:
				return "invalid_certificate_revision/"+person
			revisions[item.code] = item
		var seen := {}
		for item in activities:
			if not item is Dictionary or not Values.plain(item) or not _reference(item.get("source")):
				return "invalid_practice_source/"+person
			if not Catalog.valid_method(item.get("method")) or not Catalog.valid_practice_context(item.get("context",{})):
				return "invalid_practice_method/"+person
			if not item.get("finished_us") is int or item.finished_us<0 or not item.get("work_us") is int or item.work_us<0 or not item.get("completed") is bool:
				return "invalid_practice_activity/"+person
			var key := JSON.stringify([item.source.owner,item.source.id])
			if seen.has(key):
				return "duplicate_practice_activity/"+person
			seen[key] = true
		people[person] = {"certificates":certificates.duplicate(true),"practice":activities.duplicate(true)}
	_people = people
	_catalog = lookup
	_covers = covers
	_practice = practice
	return ""

static func _key(value) -> bool:
	return value is String and not value.is_empty()

static func _reference(reference) -> bool:
	return reference is Dictionary and _key(reference.get("owner")) and _key(reference.get("id"))

# Project the full schedule once. Effective time is evaluated by the reader.
# A missing current catalogue entry retains the revision as a stop boundary.
func issue(person: String, request: Dictionary, event: Dictionary) -> Dictionary:
	var code: String = request.get("code","")
	var rule: Dictionary = _catalog.call(code)
	if rule.is_empty() or not _people.has(person): return {}
	var prior := {}
	for row in _people[person].certificates+changes.get(person,[]):
		if row.code==code: prior = row
	if request.get("previous")!=prior.get("revision",0) or event.since<prior.get("since",0): return {}
	var withdraw: bool = event.op=="withdraw"
	if withdraw and (prior.is_empty() or prior.get("revoked",false)): return {}
	var scopes: Array = prior.scopes if withdraw else request.get("scopes",[])
	if scopes.is_empty(): return {}
	for scope in scopes:
		if not Catalog.valid_scope(scope) or not _covers.call(code,rule.skill,scope) or scopes.count(scope)!=1: return {}
	return {"code":code,"revision":prior.get("revision",0)+1,"profession":rule.profession,"skill":rule.skill,
		"catalog_revision":rule.revision,"source":{"owner":"C2","id":event.id},"disclosure":event.disclosure,"scopes":scopes.duplicate(true),
		"since":event.since,"until":event.until,"revoked":withdraw}

func publication(person: String, start_us: int, proposed := []) -> Dictionary:
	var entries := []
	for certificate in _people.get(person,{}).get("certificates",[])+changes.get(person,[])+proposed:
		var entry: Dictionary = _catalog.call(certificate.code)
		var scopes := []
		if not certificate.get("revoked",false) and entry.get("revision")==certificate.catalog_revision and entry.get("profession")==certificate.profession and entry.get("skill")==certificate.skill:
			for scope in certificate.scopes:
				if _covers.call(certificate.code,certificate.skill,scope):
					scopes.append(Catalog.scope_key(scope))
		entries.append({"code":certificate.code,"skill":certificate.skill,"scopes":scopes,
			"since":certificate.since-start_us,"until":certificate.until-start_us,"revision":certificate.revision})
	return {"version":1,"person":person,"entries":entries}

static func last_valid(publication_at_cut: Dictionary, skills: Array, method: Dictionary, at: int) -> int:
	if skills.is_empty():
		return 9223372036854775807
	if publication_at_cut.get("version")!=1 or not Catalog.valid_scope(method):
		return -1
	var intervals := {}
	var latest := {}
	var scope := Catalog.scope_key(method)
	for index in range(publication_at_cut.entries.size()-1,-1,-1):
		var row: Dictionary = publication_at_cut.entries[index]
		var until: int = mini(row.until,latest.get(row.code,row.until))
		latest[row.code] = row.since
		if until>at and until>row.since and scope in row.scopes:
			intervals.get_or_add(row.skill,[]).append({"from":row.since,"until":until})
	var last := 9223372036854775807
	for skill in skills:
		var covered := at
		var spans: Array = intervals.get(skill,[])
		spans.sort_custom(func(a,b): return a.from<b.from)
		for span in spans:
			if span.from>covered:
				break
			covered = maxi(covered,span.until)
		if covered<=at:
			return -1
		last = mini(last,covered-1)
	return last

func duration(person: String, method: Dictionary, step: int, context: Dictionary, at: int, through: int) -> Dictionary:
	var rule: Dictionary = _practice.call(method,step,context)
	if rule.is_empty() or rule.step!=step or not _matches_context(rule.get("context",{}),context):
		return {}
	var completed := 0
	var work := 0
	var earliest: int = at-rule.window_us
	var activities: Array = _people.get(person,{}).get("practice",[]).duplicate()
	for record in _earned.values():
		if record.person==person and record.receipt[0]<=through:
			activities.append(record.activity)
	for item in activities:
		if item.get("step",-1)!=step or Catalog.method_key(item.method)!=Catalog.method_key(method) or item.finished_us<=earliest or item.finished_us>at or not item.completed or item.get("context",{}).get("duty","")!=context.get("duty",""):
			continue
		completed += 1
		work += mini(item.work_us,9223372036854775807-work)
	var duration_us: int = rule.baseline_us
	for level in rule.levels:
		if completed>=level.completions and work>=level.work_us:
			duration_us = level.duration_us
	return {"duration_us":duration_us,"at":at,"version":rule.version}

static func _matches_context(scope: Dictionary, context: Dictionary) -> bool:
	for key in scope:
		if scope[key]!=context.get(key):
			return false
	return true

func award(receipt: Array, person: String, activity: Dictionary) -> bool:
	var key: String = activity.source.id
	var original := {"receipt":receipt.duplicate(),"person":person,"activity":activity.duplicate(true)}
	if _earned.has(key): return _earned[key]==original
	_earned[key] = original
	return true

func contains(record: Dictionary) -> bool:
	return _earned.get(record.activity.source.id)==record

func earned() -> Dictionary:
	var by_person := {}
	for row in _earned.values():
		by_person.get_or_add(row.person,[]).append(row.activity.duplicate(true))
	return by_person

func capture() -> Dictionary:
	return _earned.duplicate(true)

func restore(data: Dictionary) -> bool:
	for key in data:
		var row = data[key]
		if not row is Dictionary or not row.get("receipt") is Array or row.receipt.size()!=2 or not row.receipt[0] is int:
			return false
		if not row.get("person") is String or not row.get("activity") is Dictionary:
			return false
		if row.activity.get("source")!={"owner":"E3","id":key}:
			return false
	_earned = data.duplicate(true)
	return true
