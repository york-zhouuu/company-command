extends RefCounted
const Deadlines = preload("../core/deadlines.gd")
## B4. Never issues a character decision, access to an entity or a delivery receipt.
const Sharing = preload("sharing.gd")
const Presentation = preload("presentation.gd")
var _clock
var _ports: Dictionary
var _rules: Dictionary
var _map: Dictionary
var _views
var _shared = Sharing.new()
var _exports
var _phase := "preparing"
var _scope := {}
var _baseline := {}
var _adopted := {}
var _contact_revision := -1
var _tickets := {}
var _due := -1
var _last := []
var _issue := ""
var _live := false
var _branch := ""

func install(clock, content: Dictionary, access: Dictionary, branch: String) -> String:
	if clock==null or not access.has_all(["directory","contacts","reports","orders","goals","surface","outward","exterior","time","authority","restrictions","settled"]):
		return "B4/assembly"
	_clock = clock
	_ports = access
	_map = content.map
	_rules = content.rules
	_branch = branch
	_views = preload("views.gd").new(_rules,access.surface)
	_exports = Presentation.new(_rules)
	return ""

func set_phase(phase: String) -> void:
	_phase = phase
	if _exports != null and phase in ["closed","history","finished"]: _exports.invalidate()

func changed() -> void:
	if _phase!="running": return
	var now: int = _ports.time.call().at
	var ticket: Dictionary = _clock.earlier("visibility",now)
	if ticket.status == "scheduled": _due = now
	else: _issue = "B4/" + ticket.status

func collect() -> void:
	if _last.is_empty():
		_due = _ports.time.call().at
		_schedule(_due)

func _schedule(edge: int) -> void:
	var old: Dictionary = _clock.result("visibility")
	var ticket: Dictionary = _clock.revise("visibility",old.generation,edge)
	if ticket.status not in ["scheduled","cancelled"]: _issue = "B4/" + ticket.status

func prepare(_job: Dictionary, _at: int) -> Dictionary:
	return {"result":{"status":"applied"}}

func _deadline(at: int, now: int) -> void:
	if Deadlines.before(now,at) and (_due<0 or _due>at): _due = at

func _fetch(key: String, port: Dictionary, next: Dictionary) -> bool:
	if port.is_empty(): return false
	var baseline: int = _adopted.get(key,0)
	var offset := 0
	var token := ""
	var rows := {}
	while true:
		var page: Dictionary = port.pull.call(baseline,offset,_rules.page,token)
		if page.status!="ok" or page.format!=2: return false
		if offset==0:
			token = page.ticket
			if not page.reset: rows = _baseline.get(key,{}).duplicate()
		elif token!=page.ticket: return false
		for entry in page.changes:
			if entry.has("withdraw"): rows.erase(entry.ref)
			else: rows[entry.ref] = entry.value
		if page.complete:
			next[key] = rows
			_tickets[key] = {"callback":port.confirm,"id":token,"version":page.version}
			return true
		if page.next<=offset: return false
		offset = page.next
	return false

func advance(cut: Dictionary, _serial: int) -> String:
	_live = false
	_issue = ""
	var problem := _resolve(cut)
	if problem!="": _issue = problem
	_live = _issue.is_empty()
	return "" if _live else "required/"+_issue

func _resolve(cut: Dictionary) -> String:
	var now: int = cut.at
	_due = -1
	_tickets.clear()
	_ports.directory.refresh.call()
	var grant: Dictionary = _ports.directory.seat.call(now)
	var list: Dictionary = _ports.directory.list.call(grant,now)
	var choices: Dictionary = _ports.authority.call(grant,list,now)
	var connection: Dictionary = _ports.contacts.links.call()
	var links: Dictionary = {} if grant.is_empty() else connection.links
	var exposures: Dictionary = _ports.exterior.pull.call(grant,links,now)
	var providers := {"orders":_ports.orders.call(grant,now,_ports.contacts.valid),
		"goals":_ports.goals.call(),"reports":_ports.contacts.shared.call(grant),"briefing":_ports.reports.call(grant),
		"observations":exposures,"motion":_ports.outward.call(grant,links,cut,_rules.step,_rules.observation)}
	var next := {}
	for key in providers:
		if not _fetch(key,providers[key],next): return "B4/source/"+key
	var segments := []
	for link in links.values(): segments.append(link.segment)
	var state := {"links":links,"phases":_ports.restrictions.call(),"active":segments,"known":list.get("people",{}),
		"transmissions":_ports.contacts.delivery.call(grant),"encounters":_ports.exterior.exchanges.call(_ports.directory.friends.call(now))}
	var shared = Sharing.new()
	if grant==_scope and not shared.restore(_shared.capture().duplicate(true)): return "B4/continuity"
	var samples: Dictionary = shared.merge(state,next.motion,next.observations,_rules,now)
	var display := next.duplicate()
	display.reports = shared.delivered(next.reports)
	var views: Dictionary = _views.build(_map,list,choices,display,samples)
	if _views.issue!="": return _views.issue
	for edge in [shared.due,connection.due]:
		_deadline(edge,now)
	if not grant.is_empty(): _deadline(now+_rules.refresh-now%_rules.refresh,now)
	for file in list.get("files",[]): _deadline(file.until,now)
	for entry in next.briefing.values(): _deadline(entry.get("until",-1),now)
	for item in next.reports.values():
		_deadline(item.stale_at,now)
		_deadline(item.until,now)
	for row in next.observations.values(): _deadline(row.data.until,now)
	for row in next.motion.values():
		for act in row.data.get("actions",[row.data.action] if row.data.has("action") else []): _deadline(act.to+_rules.observation,now)
	_schedule(_due)
	if _issue!="": return _issue
	for key in _tickets:
		var ticket: Dictionary = _tickets[key]
		if not ticket.callback.call(ticket.id,ticket.version): return "B4/unconfirmed/"+key
		_adopted[key] = ticket.version
	if not _ports.contacts.ack.call(connection.revision): return "B1/coverage"
	_contact_revision = connection.revision
	_scope = grant
	_shared = shared
	_baseline = next
	_exports.publish(grant,views,now)
	_last = [cut.seq,now]
	_tickets.clear()
	return ""

func end_display() -> Dictionary:
	if _phase!="paused" or not available() or not _ports.settled.call(): return {"error":"display_unavailable"}
	var view: Dictionary = _exports.end_display()
	view.zones = _map.extraction.duplicate(true)
	return view

func available() -> bool:
	return _live and (_due<0 or _ports.time.call().at<_due)

func grants(token: String) -> bool:
	return available() and _ports.settled.call() and _exports.current_grant(token)

func access(role: String) -> Callable:
	return _request.bind(role) if role in Presentation.ROLES else Callable()

func _request(op: String, args: Dictionary, role: String) -> Dictionary:
	if _phase not in ["running","paused"] or not _live or not _ports.settled.call(): return {"status":"unavailable"}
	var now: int = _ports.time.call().at
	if _due>=0 and now>=_due: return {"status":"refresh"}
	if _phase=="paused" and op in ["shown","redeem","follow","select","camera"]: return {"status":"paused"}
	return _exports.request(role,op,args,now)

func history(at: int, role: String) -> Dictionary:
	if _phase not in ["finished","history"] or at<0 or at>_ports.time.call().at: return {"status":"forbidden"}
	var result: Dictionary = _exports.history(at,role)
	result.branch = _branch
	return result

func capture() -> Dictionary:
	return {"version":1,"basis":_last,"contact_revision":_contact_revision,"scope":_scope,"due":_due,"baseline":_baseline,"adopted":_adopted,
		"public":_exports.capture(),"shared":_shared.capture(),"branch":_branch,"rules":_rules}.duplicate(true)

func restore(saved: Dictionary) -> bool:
	var cut: Dictionary = _ports.time.call()
	if saved=={"legacy":true}:
		_exports.begin_at(cut.at)
		return true
	if saved.get("version")!=1 or saved.get("rules")!=_rules or saved.get("basis",[]).size()!=2: return false
	if saved.basis[0]>cut.seq or saved.basis[1]>cut.at or not saved.get("due") is int: return false
	var timer: Dictionary = _clock.result("visibility")
	if (timer.status=="pending")!=(saved.due>=0) or (saved.due>=0 and timer.due!=saved.due): return false
	if not _shared.restore(saved.shared) or not _exports.restore(saved.public,cut.at): return false
	_contact_revision = saved.get("contact_revision",-1)
	_scope = saved.scope
	_adopted = saved.adopted
	_baseline = saved.baseline
	_due = saved.due
	_last = saved.basis
	_live = true
	return true

func close() -> void:
	set_phase("closed")
	_ports.clear()
	_tickets.clear()
	_views = null
	_clock = null

# Only a result already released by X2 can enter the post-battle view.
static func debrief(result: Dictionary) -> Dictionary:
	if result.has("error") or not result.has("persons"): return result
	var view := {"at":result.at,"reason":result.reason,"published":result.published.duplicate(true),
		"takeover":result.takeover,"final":result.get("final",false),"persons":{},"revealed":{}}
	for id in result.persons:
		var row: Dictionary = result.persons[id]
		view.persons[id] = {"outcome":row.outcome,"basis":row.basis}
	for id in result.revealed:
		view.revealed[id] = result.revealed[id]
	return view
