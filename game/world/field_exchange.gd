extends RefCounted
## E2. A field may feed many hulls and a compartment may admit several
## fields. Close just the connected set, then publish both sides together.
const Measure = preload("measure.gd")
var _openings: Callable
var _request: Callable
var _grant: Callable
var _open := {}
var _closing := {}

# Reuse the connected allocation before departure. Unchanged lines start
# again at this same point, so a failed withdrawal loses no time or credit.
func flush(root: String, at: int) -> bool:
	for key in _open:
		var line: Dictionary = _open[key]
		if line.route.root==root and line.start<at:
			_closing[root] = at
			return true
	return false

func withdraw(ids: Dictionary, at: int) -> bool:
	for key in _open.keys():
		var line: Dictionary = _open[key]
		if not ids.has(line.route.root): continue
		if line.start!=at: return false
		_open.erase(key)
	return true
var _used := {}
var _pending := {}
var _catalog: Dictionary

func _init(profiles: Dictionary) -> void:
	_catalog = profiles

func bind(openings: Callable,request: Callable,grant: Callable) -> bool:
	if _openings.is_valid(): return false
	_openings = openings
	_request = request
	_grant = grant
	return true

func available(key: String,profile: String) -> bool:
	var content: Dictionary = _catalog[profile]
	if content.get("intake",{}).is_empty(): return false
	var field: Dictionary = content.field
	return not field.has("stock") or _used.get(key,0)<Measure.units(field.stock,field.quantum)

func deadline() -> int:
	var edge := -1
	for line in _open.values():
		if edge<0 or line.due<edge: edge = line.due
	return edge

static func _delay(route: Dictionary,credit: float) -> int:
	var period: int = route.period
	var unit: float = route.quantum if route.quantum>0 else route.storage_step/route.ratio
	var elapsed: float = (unit-credit)*1000000.0/route.rate
	if route.fill>0: elapsed = minf(elapsed,route.free*1000000.0/route.fill)
	return period if elapsed>=period else maxi(1,ceili(elapsed))

func _affected(routes: Dictionary,at: int) -> Dictionary:
	var all := routes.duplicate()
	for key in _open:
		if not routes.has(key): all[key] = _open[key].route
	var affected := {}
	var sources := {}
	var rooms := {}
	for key in all:
		if _open.has(key) and _open[key].due>at and _open[key].route==routes.get(key):
			if _closing.get(all[key].root)!=at or _open[key].start==at: continue
		sources[all[key].source] = true
		rooms[all[key].basin] = true
	var count := -1
	while count!=affected.size():
		count = affected.size()
		for key in all:
			var route: Dictionary = all[key]
			if not sources.has(route.source) and not rooms.has(route.basin): continue
			affected[key] = true
			sources[route.source] = true
			rooms[route.basin] = true
	return affected

func _matches(key: String, row: Dictionary, head: Dictionary) -> bool:
	var profile: Dictionary = _catalog[head.profile]
	var rule: Dictionary = profile.intake.get(row.medium,{})
	return key==JSON.stringify([head.order,row.root,row.gate,row.medium]) and rule.get("ratio")==row.ratio \
		and profile.field.get("quantum",0.0)==row.quantum

static func _elapsed(line: Dictionary, at: int) -> Dictionary:
	var route: Dictionary = line.route
	var raw: float = line.credit+route.rate*((at-line.start)/1000000.0)
	var volume: float = raw if route.quantum==0 else Measure.transferable(raw,route.quantum)
	return {"volume":volume,"credit":raw-volume}

static func _debit(amount: float, request: float, quantum: float) -> int:
	if not is_finite(amount) or amount<0: return -1
	if quantum==0: return 0 if amount==request else -1
	var units := Measure.units(amount,quantum)
	return units if units<=Measure.units(request,quantum) else -1

func demands(cut: Dictionary,passages: Dictionary,live: Dictionary,history: Dictionary) -> Dictionary:
	_pending.clear()
	if passages.is_empty() and _open.is_empty(): return {}
	if not _openings.is_valid(): return {"error":"missing_intake_receiver"}
	var contacts := []
	for source in passages:
		var head: Dictionary = live[source].row
		if not available(source,head.profile): continue
		var field: Dictionary = _catalog[head.profile].field
		for face in passages[source]:
			contacts.append({"source":source,"order":head.order,"stage":head.stage,"profile":head.profile,
				"quantum":field.get("quantum",0.0),"intensity":head.intensity,"root":face.root,"gate":face.gate})
	var result: Dictionary = _openings.call(cut,contacts)
	if result.has("error"): return result
	var routes: Dictionary = result.routes
	# Bind the hull's answer to a measured opening and to the conversion
	# supplied directly by G6. Cabin capacity still belongs solely to H3.
	var admitted := {}
	for contact in contacts:
		var profile: Dictionary = _catalog[contact.profile]
		for medium in profile.intake:
			var name := JSON.stringify([contact.order,contact.root,contact.gate,medium])
			admitted[name] = contact
	for key in routes:
		var row: Dictionary = routes[key]
		var face: Dictionary = admitted.get(key,{})
		if face.is_empty() or face.source!=row.source or face.stage!=row.stage or face.root!=row.root or face.gate!=row.gate:
			return {"error":"unmeasured_intake"}
		if not _matches(key,row,face):
			return {"error":"invalid_intake_conversion"}
	var affected := _affected(routes,cut.at)
	if affected.is_empty(): return {}
	var lines := {}
	var starts := {}
	var paths := {}
	var keys := affected.keys()
	keys.sort()
	for key in keys:
		var credit := 0.0
		if _open.has(key):
			var old: Dictionary = _open[key]
			var route: Dictionary = old.route
			var elapsed := _elapsed(old,cut.at)
			credit = elapsed.credit
			lines[key] = {"route":route,"start":old.start,"volume":elapsed.volume}
			paths[key] = route
		if not routes.has(key): continue
		var next: Dictionary = routes[key]
		paths[key] = next
		starts[key] = {"route":next,"start":cut.at,"credit":credit,"due":cut.at+_delay(next,credit)}
	var asked: Dictionary = _request.call(cut,lines)
	if asked.has("error"): return asked
	var offers := {}
	var refs := {}
	for key in lines:
		var route: Dictionary = lines[key].route
		var source: String = route.source
		var profile: String = history[source].back().row.profile
		var field: Dictionary = _catalog[profile].field
		var offer: Dictionary = offers.get_or_add(source,{"profile":profile,"claims":{},"stage":route.stage,
			"from":lines[key].start,"until":cut.at,"generation":history[source][route.stage].effect.duplicate()})
		if field.has("stock"):
			offer.units = Measure.units(field.stock,field.quantum)-_used.get(source,0)
		var requested: float = asked.amounts[key]
		if requested<0 or not is_finite(requested) or requested>lines[key].volume: return {"error":"invalid_intake_request"}
		if field.has("stock") and Measure.units(requested,field.quantum)<0: return {"error":"fractional_request"}
		var ref: String = key.sha256_text()
		offer.claims[ref] = requested
		refs.get_or_add(source,{})[ref] = key
	_pending = {"cut":cut.duplicate(),"offers":offers,"refs":refs,"lines":lines,
		"opened":starts,"paths":paths}
	return {"claims":offers.duplicate(true)}

func allocate(cut: Dictionary,approvals: Dictionary,history: Dictionary) -> Dictionary:
	if _pending.get("cut")!=cut or _pending.offers.size()!=approvals.size(): return {"error":"incomplete_intake"}
	var items := {}
	var units := {}
	for source in _pending.offers:
		var offer: Dictionary = _pending.offers[source]
		var approved: Dictionary = approvals.get(source,{})
		if approved.size()!=offer.claims.size(): return {"error":"incomplete_approval"}
		var total := 0
		for ref in offer.claims:
			var key: String = _pending.refs[source][ref]
			var line: Dictionary = _pending.lines[key]
			var amount: float = approved.get(ref,-1)
			var units_used := _debit(amount,offer.claims[ref],line.route.quantum)
			if units_used<0: return {"error":"invalid_intake_grant"}
			total += units_used
			items[key] = {"route":line.route,"start":line.start,"amount":amount,"request":offer.claims[ref]}
		if offer.has("units"):
			if total>offer.units: return {"error":"exceeded_source_budget"}
			units[source] = _used.get(source,0)+total
	var claims := []
	# An exposure of the same vehicle writes the same hull even when
	# different compartments are involved. Other connected components
	# can be published or rejected independently.
	var links := {}
	for key in _pending.paths:
		var route: Dictionary = _pending.paths[key]
		links.get_or_add(["origin",route.source],[]).append(key)
		links.get_or_add(["vehicle",route.root],[]).append(key)
	var seen := {}
	for first in _pending.paths:
		if seen.has(first): continue
		var next := [first]
		var record := {"opened":{},"ended":[],"deliveries":{},"units":{},"proofs":{}}
		while not next.is_empty():
			var key: String = next.pop_back()
			if seen.has(key): continue
			seen[key] = true
			var route: Dictionary = _pending.paths[key]
			for node in [["origin",route.source],["vehicle",route.root]]:
				if links.has(node):
					next.append_array(links[node])
					links.erase(node)
			var proofs: Dictionary = record.proofs.get_or_add(route.source,{})
			if items.has(key):
				var old: Dictionary = items[key]
				record.ended.append(key)
				record.deliveries[key] = old
				proofs[old.route.stage] = history[route.source][old.route.stage].effect
				if units.has(route.source): record.units[route.source] = units[route.source]
			if _pending.opened.has(key):
				record.opened[key] = _pending.opened[key]
				proofs[route.stage] = history[route.source][route.stage].effect
		var returned: Dictionary = _grant.call(cut,record.deliveries.duplicate(true))
		if returned.has("error"): claims.append(returned)
		else: claims.append({"parts":returned.parts,"record":record})
	_pending = {}
	return {"claims":claims}

# Only credited, newly added compartment stocks may settle the source
# debit. No role can commit its half of an exchange independently.
static func reconcile(record: Dictionary,parts: Array,world,cut: Dictionary) -> String:
	var received := {}
	for part in parts:
		var root: String = part.subject
		var before: Dictionary = world.row_at(root,cut).hull.sources
		var after: Dictionary = part.edits[root].hull.sources
		if after.size()!=before.size()+part.record.size(): return "unexpected_intake_stock"
		for key in before:
			if after.get(key)!=before[key]: return "changed_prior_stock"
		var names := {}
		for key in part.record:
			var token: String = part.record[key]
			if received.has(key) or names.has(token) or before.has(token) or not record.deliveries.has(key):
				return "duplicate_intake"
			var line: Dictionary = record.deliveries[key]
			var route: Dictionary = line.route
			var stock: Dictionary = after.get(token,{})
			if root!=route.root or stock.get("external")!=route.medium or stock.since!=cut.at or stock.remaining!=0:
				return "wrong_intake_target"
			if line.amount<=0 or stock.rooms!={route.room:line.amount*route.ratio}: return "unbalanced_intake"
			names[token] = true
			received[key] = true
	for key in record.deliveries:
		if received.has(key)!=(record.deliveries[key].amount>0): return "missing_intake"
	return ""

func accept(record: Dictionary) -> void:
	for key in record.ended:
		if _open.has(key): _closing.erase(_open[key].route.root)
		_open.erase(key)
	_open.merge(record.opened,true)
	_used.merge(record.units,true)

func close() -> void:
	_openings = Callable()
	_request = Callable()
	_grant = Callable()
	_closing.clear()
	_open.clear()
	_used.clear()
	_pending.clear()

# Use credited transfers only. The same balance governs later openings.
func reopen(record: Dictionary, history: Dictionary, at: int) -> String:
	for source in record.proofs:
		var rows: Array = history.get(source,[])
		for index in record.proofs[source]:
			if index<0 or index>=rows.size() or rows[index].effect!=record.proofs[source][index]:
				return "missing_intake_stage"
	var debits := {}
	var credits := {}
	if record.ended.size()!=record.deliveries.size(): return "missing_intake_end"
	for key in record.deliveries:
		var item: Dictionary = record.deliveries[key]
		var route: Dictionary = item.route
		var original: Dictionary = _open.get(key,{})
		if not record.ended.has(key) or original.get("route")!=route or original.start!=item.start or original.due<at:
			return "broken_intake_history"
		if not record.proofs.get(route.source,{}).has(route.stage): return "missing_intake_origin"
		var head: Dictionary = history[route.source][route.stage].row
		if not _matches(key,route,head): return "invalid_intake_conversion"
		var field: Dictionary = _catalog[head.profile].field
		var elapsed := _elapsed(original,at)
		credits[key] = elapsed.credit
		if item.request<0 or item.request>elapsed.volume: return "invalid_intake_request"
		var count := _debit(item.amount,item.request,route.quantum)
		if count<0: return "invalid_intake_amount"
		if field.has("stock"):
			var total: int = debits.get(route.source,_used.get(route.source,0))+count
			if count<0 or total>Measure.units(field.stock,field.quantum): return "invalid_intake_debit"
			debits[route.source] = total
	if debits!=record.units: return "inconsistent_intake_stock"
	for key in record.opened:
		var line: Dictionary = record.opened[key]
		var route: Dictionary = line.route
		if not record.proofs.get(route.source,{}).has(route.stage) or line.start!=at or line.due!=at+_delay(route,line.credit):
			return "invalid_intake_start"
		if not _matches(key,route,history[route.source][route.stage].row): return "invalid_intake_conversion"
		if line.credit!=credits.get(key,0.0): return "wrong_intake_credit"
		if _open.has(key) and not record.ended.has(key): return "overlapping_intake"
	accept(record)
	return ""

func recovered(live: Dictionary, at: int) -> String:
	for line in _open.values():
		var route: Dictionary = line.route
		if line.due<=at: return "unsettled_field_intake"
		var current: Dictionary = live.get(route.source,{}).get("row",{})
		if line.due<line.start or current.get("stage")!=route.stage or not available(route.source,current.profile):
			return "retired_intake_source"
	return ""
