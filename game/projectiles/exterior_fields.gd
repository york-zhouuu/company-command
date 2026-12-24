extends RefCounted
## H5. A confirmed carrier may change course many times. Only a settled,
## non-continuing portion can start an exterior field. Stage edges are
## absolute simulation instants, independent of sensor or frame frequency.
var _port: Dictionary
var _settled := {}
var _pending := {}
var _intake := {}
var _content: Dictionary
var _waiting := -1

func install(port: Dictionary,content: Dictionary) -> void:
	_port = port
	_content = content

func resolve(key: String,answer: Dictionary) -> void:
	if answer.has("carrier"): _settled[key] = answer.carrier

func next_at() -> int:
	if not _intake.is_empty(): return _intake.values().front().cut.at
	var due: int = _port.deadline.call()
	if _waiting>=0 and (due<0 or _waiting<due): due = _waiting
	for row in _port.live.call().values():
		if due<0 or row.until<due: due = row.until
	return due

# Delivery precedes reception. A protection change at the exact end of
# exposure cannot create a fresh stimulus from the previous interval.
func distribute(cut: Dictionary) -> Dictionary:
	var issue := _receive()
	if issue!="": return {"error":issue}
	var groups := []
	var live: Dictionary = _port.live.call()
	for key in live:
		var head: Dictionary = live[key]
		if head.until>cut.at: continue
		var field: Dictionary = _content.profiles[head.profile].field
		var stages: Array = field.get("stages",[])
		var age: int = stages[head.stage].age if head.stage<stages.size() else field.duration
		if head.born+age!=cut.at: return {"error":"missed_field_change"}
		var next: Dictionary = _port.advance.call(cut,key,head.stage+1)
		if next.has("error"): return next
		groups.append(next.handle)
	if not groups.is_empty(): return {"groups":groups,"again":true}
	var notices: Dictionary = _port.distributed.call()
	for source in notices:
		var answer: Dictionary = _port.acceptance.call(source,notices[source])
		if answer.status=="pending": continue
		if answer.status!="received": return {"error":answer.status}
	var exposures: Dictionary = _port.expose.call(cut)
	if exposures.has("error"): return exposures
	_waiting = cut.at if exposures.waiting else -1
	if not exposures.has("claims"): return exposures
	var approvals := {}
	for source in exposures.claims:
		var batch: Dictionary = exposures.claims[source]
		var amounts: Dictionary = batch.claims
		if batch.has("units"):
			var quantum: float = _content.profiles[batch.profile].field.quantum
			var needed := 0
			for value in amounts.values(): needed += roundi(value/quantum)
			if needed>batch.units:
				amounts = preload("motion.gd").split(batch.units*quantum,quantum,amounts)
		approvals[source] = amounts
	var issued: Dictionary = _port.allocate.call(cut,approvals)
	if issued.has("error"): return issued
	for handle in issued.sources:
		var requests := {}
		for source in issued.sources[handle]:
			var claim: Dictionary = exposures.claims[source]
			requests[source] = {"stage":claim.stage,"generation":claim.generation,"from":claim.from,
				"approved":approvals[source]}
			if claim.has("units"):
				var remaining: int = claim.units
				var quantum: float = _content.profiles[claim.profile].field.quantum
				for value in approvals[source].values(): remaining -= roundi(value/quantum)
				requests[source].units = remaining
		_intake[handle] = {"cut":cut.duplicate(),"requests":requests}
	return {"groups":issued.groups,"again":issued.again}

# A new stop can depend on the final H4/E5 receipt. Opening a field
# restarts distribution at this same cut.
func collect_due(cut: Dictionary) -> Dictionary:
	var groups := []
	for key in _settled.keys():
		var offer: Dictionary = _port.open.call(cut,key,_settled[key])
		if offer.has("error"): return offer
		if offer.is_empty():
			_settled.erase(key)
			continue
		_pending[offer.handle] = key
		groups.append(offer.handle)
	return {"groups":groups,"again":not groups.is_empty()}

func applied(receipts: Dictionary) -> String:
	var issue := ""
	for ref in receipts:
		var reply: Dictionary = receipts[ref]
		if reply.status not in ["applied","already_applied"]:
			issue = reply.status
		elif _pending.has(ref):
			_settled.erase(_pending[ref])
	for ref in _intake.keys():
		if receipts.get(ref,{}).get("status") not in ["applied","already_applied"]:
			_intake.erase(ref)
	_pending.clear()
	var missing := _receive()
	return issue if issue!="" else missing

# A storage failure after publication is not a failed transfer. Keep
# the original cut until the actual debit and all inlet grants are read.
func _receive() -> String:
	for ref in _intake.keys():
		var work: Dictionary = _intake[ref]
		for source in work.requests:
			var response: Dictionary = _port.receipt.call(work.cut,source)
			var claim: Dictionary = work.requests[source]
			if response.status!="applied" or response.from!=claim.from or response.stage!=claim.stage or response.generation!=claim.generation:
				return "missing_field_grant"
			if response.approved!=claim.approved or response.get("units")!=claim.get("units"):
				return "unconfirmed_field_grant"
		_intake.erase(ref)
	return ""

func drained() -> bool:
	return _settled.is_empty() and _pending.is_empty() and _intake.is_empty() and _waiting<0

func close() -> void:
	_waiting = -1
	_port = {}
	_content = {}
	_settled.clear()
	_intake.clear()
	_pending.clear()
