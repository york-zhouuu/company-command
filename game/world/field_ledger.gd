extends RefCounted
## E2. The effect journal is authoritative. Only private drafts derived here
## may establish or advance a bounded exterior field. H5 holds opaque handles.
var _world: WeakRef
var _split
var _catalog: Dictionary
var _offers := {}
var _live := {}
var _history := {}
var _materials = preload("material_origins.gd").new()
var _light: Callable
var _survey: Callable
var _span := {}
var _loads := {}
var _bindings := {}
var _seen := {}
var _unreceived := {}
var exchange

func _init(world, portions, catalog: Dictionary,light: Callable,survey: Callable) -> void:
	_light = light
	_survey = survey
	_world = weakref(world)
	_split = portions
	_catalog = catalog
	exchange = preload("field_exchange.gd").new(catalog.profiles)

func delivery() -> Dictionary:
	return {"open":open,"advance":advance,"live":live,"boundary":boundary,"expose":expose,
		"deadline":exchange.deadline,"allocate":allocate,"receipt":receipt,
		"distributed":distributed,"acceptance":acceptance}

func owns(part) -> bool:
	return part in _offers.values()

func publishing(groups: Array) -> bool:
	return groups.any(func(handle):return _offers.has(handle))

func _describe(row: Dictionary, at: int) -> String:
	var profile: Dictionary = _catalog.profiles[row.profile].field
	var stages: Array = profile.get("stages",[])
	var index: int = row.stage
	var rule: Dictionary = profile if index==0 else stages[index-1] if index<=stages.size() else {}
	row.start = at
	row.until = row.born+(stages[index].age if index<stages.size() else profile.duration)
	if row.until<row.start or row.until==row.start and not rule.is_empty(): return "invalid_field_duration"
	row.closed = rule.is_empty()
	row.radius = rule.get("radius",0.0)
	row.intensity = rule.get("intensity",0.0)
	row.medium = profile.medium
	row.extinction = profile.extinction
	row.version = _catalog.revision
	return ""

func _stage(cut: Dictionary, row: Dictionary, proof: Array) -> Dictionary:
	var world = _world.get_ref()
	var key: String = row.key
	var issue := _describe(row,cut.at)
	if issue!="": return {"error":issue}
	var port = world.partition_access(_split,"H5",[row.subject],cut.at)
	if port==null: return {"error":"field_authority"}
	var draft = port.begin(JSON.stringify(["field",key,row.stage]),row.subject,"field",cut)
	draft.derive(proof)
	draft.record = {"field":row}
	var handle := RefCounted.new()
	_offers[handle] = draft
	return {"handle":handle}

func open(cut: Dictionary, branch: String, carrier: Dictionary) -> Dictionary:
	var world = _world.get_ref()
	if world==null or not world.running or cut!=world.cursor(): return {"error":"expired_field_request"}
	var stop: Dictionary = _split.field_stop(branch,carrier,cut)
	if stop.has("error") or stop.is_empty(): return stop
	var source: Dictionary = world.confirmed_release(carrier.source,carrier.slot)
	if source.get("rule_version")!=_catalog.revision or not _catalog.profiles.has(source.get("profile")):
		return {"error":"unpaid_field"}
	var key := JSON.stringify([carrier.source,carrier.slot])
	if _history.has(key): return {"error":"spent_field"}
	return _stage(cut,{"key":key,"carrier":carrier.duplicate(true),"subject":source.subject,"profile":source.profile,
		"branch":branch,"order":JSON.stringify(source.incident).sha256_text(),"point":stop.point,"born":stop.at,"stage":0},stop.effect)

func advance(cut: Dictionary,key: String,stage: int) -> Dictionary:
	var world = _world.get_ref()
	var head: Dictionary = _live.get(key,{})
	if world==null or not world.running or cut!=world.cursor() or head.is_empty() or head.row.until!=cut.at or head.row.stage+1!=stage:
		return {"error":"obsolete_field_stage"}
	var next: Dictionary = head.row.duplicate(true)
	next.stage = stage
	return _stage(cut,next,head.effect)

func live() -> Dictionary:
	var active := {}
	for key in _live:
		var row: Dictionary = _live[key].row
		active[key] = {"stage":row.stage,"until":row.until,"profile":row.profile,"born":row.born}
	return active

func _index(row: Dictionary,effect: Array) -> void:
	var head := {"effect":effect.duplicate(),"row":row}
	_history.get_or_add(row.key,[]).append(head)
	if _catalog.profiles[row.profile].field.has("heat"): _materials.had_heat = true
	if row.closed: _live.erase(row.key)
	else: _live[row.key] = head

# Rebuild the original optical stages without new dispatches.
func reopen(effect: Dictionary, event: Dictionary) -> String:
	var at: int = event.at
	var part: Dictionary = effect.intent.front()
	var record: Dictionary = part.record
	if record.has("field"):
		var row: Dictionary = record.field
		var world = _world.get_ref()
		var expected: Dictionary
		if row.stage==0:
			if _history.has(row.key): return "repeated_field"
			var carrier: Dictionary = row.carrier
			var source: Dictionary = world.confirmed_release(carrier.source,carrier.slot)
			if source.get("rule_version")!=_catalog.revision or not _catalog.profiles.has(source.get("profile")):
				return "missing_field_profile"
			var stop: Dictionary = _split.field_stop(row.branch,carrier,{"at":at})
			if not stop.has("effect") or stop.effect!=part.origin: return "missing_field_origin"
			expected = {"key":JSON.stringify([carrier.source,carrier.slot]),"carrier":carrier,"subject":source.subject,
				"profile":source.profile,"branch":row.branch,"order":JSON.stringify(source.incident).sha256_text(),
				"point":stop.point,"born":stop.at,"stage":0}
		else:
			var prior: Dictionary = _live.get(row.key,{})
			if prior.get("effect")!=part.origin or prior.row.until!=at: return "broken_field_chain"
			expected = prior.row.duplicate()
			expected.stage += 1
		if _describe(expected,at)!="" or row!=expected: return "different_field_stage"
		_index(row,effect.ref)
	elif record.has("distribution"):
		var update: Dictionary = record.distribution
		var stages: Array = _history.get(update.key,[])
		if stages.is_empty() or stages.back().effect!=part.origin or stages.back().row.stage!=update.stage:
			return "unbound_field_distribution"
		return _restore_loads(update,effect,event,stages.back().row)
	elif record.has("intake"):
		var parts: Array = effect.intent.slice(1)
		var basis: Dictionary = {"seq":part.basis[0],"at":part.basis[1],"run":_world.get_ref().run}
		var issue: String = preload("field_exchange.gd").reconcile(record.intake,parts,_world.get_ref(),basis)
		if issue!="": return issue
		return exchange.reopen(record.intake,_history,at)
	return ""

func recovered(at: int) -> String:
	for head in _live.values():
		if head.row.until<=at: return "unsettled_field_stage"
	for key in _loads:
		if not _live.has(key): return "unsettled_field_load"
	return exchange.recovered(_live,at)

func reopen_heat(event: Dictionary) -> String:
	return _materials.reopen(event,_live,_catalog.profiles,_world.get_ref())

func _measure(cut: Dictionary,through: int,basis := {}) -> Dictionary:
	if _live.is_empty(): return {"edge":through,"exposed":{}}
	var world = _world.get_ref()
	var scope := {}
	var has_heat := false
	for key in _live:
		var row: Dictionary = _live[key].row
		var thermal: bool = _catalog.profiles[row.profile].field.has("heat")
		has_heat = has_heat or thermal
		scope[key] = {"point":row.point,"radius":row.radius,"thermal":thermal,"supply":exchange.available(key,row.profile)}
	if basis.is_empty(): basis = world.flight_basis(cut,through)
	if basis.has("error"): return basis
	if has_heat:
		var step: float = world.collective.material_step()
		if step>0.0: basis.material_step = step
	return _survey.call(cut,through,basis,scope)

func boundary(cut: Dictionary,through: int) -> Dictionary:
	_span.clear()
	var window := _measure(cut,through)
	if window.has("error"): return window
	if window.has("confirm"):
		_span = {"until":through,"seq":cut.seq,"confirm":window.confirm}
	return {"edge":window.edge}

func approaching(cut: Dictionary) -> bool:
	return _span.get("until")==cut.at and _span.seq==cut.seq

func confirm_reached(paths: Dictionary) -> String:
	return _span.confirm.call(paths)

# The dispatch identity is sufficient for a retry. Signed letters remain
# in E2's history, and only acceptance can remove them from the inbox.
func distributed() -> Dictionary:
	return _unreceived.duplicate(true)

func acceptance(source: String,reference: Array) -> Dictionary:
	var world = _world.get_ref()
	if world==null or not world.running or not _history.has(source) or reference.size()!=2:
		return {"status":"obsolete"}
	var entry: Dictionary = world.entry(reference[0])
	if entry.is_empty(): return {"status":"missing_distribution"}
	var decision := {}
	for effect in entry.effects.values():
		if effect.ref!=reference: continue
		var issuer: Dictionary = effect.intent.front()
		if issuer.owner!="H5": continue
		if issuer.record.has("thermal"):
			var item: Dictionary = issuer.record.thermal.get(source,{})
			if item.is_empty(): return {"status":"unknown_distribution"}
			var ref: Array = effect.get("physical",{}).get("effect",[])
			for authority in entry.effects.values():
				if authority.ref!=ref or not authority.get("causes",[]).has(reference): continue
				if authority.intent.front().owner!="H2": break
				if _unreceived.get(source)==reference: _unreceived.erase(source)
				return {"status":"received","effect":reference.duplicate(),"stage":item.stage,
					"at":entry.at,"changes":item.changes.duplicate()}
			return {"status":"missing_material_acceptance"}
		decision = issuer.record.get("distribution",{})
	if decision.get("key")!=source: return {"status":"unknown_distribution"}
	var deliveries: Array = entry.mail.filter(func(m):return m.effect==reference)
	if deliveries.is_empty(): return {"status":"missing_deliveries"}
	for role in ["H4","E5"]:
		for letter in world.mail(role):
			if letter.effect==reference: return {"status":"pending"}
	var changes := []
	for letter in deliveries:
		var change: String = letter.data.basis.change
		if change not in changes: changes.append(change)
	if _unreceived.get(source)==reference: _unreceived.erase(source)
	return {"status":"received","effect":reference.duplicate(),"stage":decision.stage,
		"at":entry.at,"changes":changes}

# An alteration of the complete set of heat sources on a member is a
# single physical contribution. No material coordinates go back to H5.
func _coverage(measured: Dictionary) -> Dictionary:
	var covered := {}
	for id in measured:
		for source in measured[id]:
			var head: Dictionary = _live[source]
			var rate: float = _catalog.profiles[head.row.profile].field.heat*head.row.intensity
			covered.get_or_add(id,{})[source] = {"effect":head.effect,"rate":rate,"tiles":measured[id][source]}
	return covered

func _thermal(cut: Dictionary,measured: Dictionary) -> Dictionary:
	var world = _world.get_ref()
	var delta: Dictionary = world.collective.heating_change(_coverage(measured))
	if delta.updates.is_empty(): return {}
	var ids: Array = delta.updates.keys()
	ids.sort()
	var port = world.partition_access(_split,"H5",ids,cut.at)
	if port==null: return {"error":"missing_material_authority"}
	var draft = port.begin(JSON.stringify(["heating",cut.seq]),ids.front(),"thermal",cut)
	var notices := {}
	for source in delta.changes:
		var head: Dictionary = _history[source].back()
		notices[source] = {"stage":head.row.stage,"changes":delta.changes[source]}
		if not draft.sources.has(head.effect[0]): draft.cause(head.effect[0])
	# A closed segment remains a claim on the original H2 publication,
	# including when the last face vanished and the new set is empty.
	var prior := {}
	for id in delta.closing:
		var closed: Dictionary = delta.closing[id]
		var proof: Array = closed.proof
		var entry: Dictionary = world.entry(proof[0])
		if entry.get("at")!=cut.at: return {"error":"missing_thermal_cut"}
		for effect in entry.effects.values():
			if effect.ref!=proof: continue
			var owner: Dictionary = effect.intent.front()
			if owner.owner=="H2" and owner.record.get("thermal_ends",{}).get(id)==closed.ended:
				prior[id] = proof
		if not prior.has(id): return {"error":"unconfirmed_thermal_end"}
		if not draft.sources.has(proof[0]): draft.cause(proof[0])
	draft.record = {"thermal":notices,"prior_heat":prior}
	for id in ids: draft.act_on(id,{"heating":delta.updates[id]})
	var handle := RefCounted.new()
	_offers[handle] = draft
	return {"groups":[handle],"again":true,"waiting":true}

func _recipients(key: String,measured: Dictionary,at: int) -> Dictionary:
	var prior: Dictionary = _loads.get(key,{})
	var row: Dictionary = _history[key].back().row
	var current := {}
	for id in measured:
		var contact: Dictionary = measured[id]
		var label := JSON.stringify(["H5",key,id,contact.epoch])
		var load: float = contact.weight*row.intensity
		var old: Dictionary = prior.get(label,{})
		if old.get("load")==load and old.zones==contact.zones and old.to==contact.to:
			current[label] = old
		else:
			current[label] = {"id":id,"to":contact.to,"part":label,"medium":row.medium,"zones":contact.zones,
				"load":load,"normal":Vector3.ZERO,"point":contact.point,"since":at}
	return current

# H5 requests all measured recipients together, never a chosen roster.
func expose(cut: Dictionary) -> Dictionary:
	var world = _world.get_ref()
	if world==null or not world.running or cut!=world.cursor(): return {"error":"obsolete_exposure"}
	var measured := _measure(cut,cut.at)
	if measured.has("error"): return measured
	# Structural changes may alter all subsequent measurements at this
	# instant. Publish their physical result before issuing new loads.
	if _unreceived.is_empty():
		var material := _thermal(cut,measured.get("heating",{}))
		if not material.is_empty(): return material
	var groups := []
	var keys := _live.keys()
	for key in _loads:
		if not _live.has(key): keys.append(key)
	for key in keys:
		if _unreceived.has(key): continue
		var head: Dictionary = _history[key].back()
		var row: Dictionary = head.row
		var prior: Dictionary = _loads.get(key,{})
		var current := _recipients(key,measured.exposed.get(key,{}),cut.at)
		var jobs := _changes(current,prior,cut.at)
		if jobs.is_empty(): continue
		var targets := [row.subject]
		for job in jobs.values(): targets.append(job.id)
		var port = world.partition_access(_split,"H5",targets,cut.at)
		if port==null: return {"error":"missing_exposure_grant"}
		var event := JSON.stringify(["exposure",key,cut.seq])
		var draft = port.begin(event,row.subject,"field_change",cut)
		draft.derive(head.effect)
		draft.record = {"distribution":{"key":key,"stage":row.stage,"loads":current}}
		for label in jobs:
			var job: Dictionary = jobs[label]
			var part = port.begin(event,job.id,"exposure",cut,label)
			part.deliver(job.to,{"type":"pressure","basis":job})
			draft.include(part)
		var handle := RefCounted.new()
		_offers[handle] = draft
		groups.append(handle)
	var result := {"groups":groups,"again":not groups.is_empty(),"waiting":not _unreceived.is_empty()}
	if groups.is_empty():
		# A newly released flight may have delayed H3's original stock
		# distribution. Preserve the old interval until that cut is closed.
		if _split.pending_vehicle_distribution(cut.at):
			result.waiting = true
			return result
		var requests: Dictionary = exchange.demands(cut,measured.get("passages",{}),_live,_history)
		if requests.has("error"): return requests
		result.merge(requests)
	return result

func allocate(cut: Dictionary,approvals: Dictionary) -> Dictionary:
	var world = _world.get_ref()
	if world==null or not world.running or cut!=world.cursor(): return {"error":"expired_field_allocation"}
	var allocation: Dictionary = exchange.allocate(cut,approvals,_history)
	if allocation.has("error"): return allocation
	var groups := []
	var scopes := {}
	var blocked := ""
	for change in allocation.claims:
		if change.has("error"):
			blocked = change.error
			continue
		var issue: String = preload("field_exchange.gd").reconcile(change.record,change.parts,world,cut)
		if issue!="":
			blocked = issue
			continue
		var source: String = change.record.proofs.keys().front()
		var subject: String = _history[source].back().row.subject
		var port = world.partition_access(_split,"H5",[subject],cut.at)
		if port==null:
			blocked = "missing_field_authority"
			continue
		var draft = port.begin(JSON.stringify(["intake",cut.seq,source]),subject,"admission",cut)
		for proofs in change.record.proofs.values():
			for effect in proofs.values():
				if not draft.sources.has(effect[0]): draft.cause(effect[0])
		draft.record = {"intake":change.record}
		for part in change.parts: draft.include(part)
		var handle := RefCounted.new()
		_offers[handle] = draft
		groups.append(handle)
		scopes[handle] = change.record.proofs.keys().filter(func(key):return approvals.has(key))
	# A successful independent group restarts distribution. Only its
	# own lines advance. A still-blocked component reports its cause.
	if groups.is_empty(): return {"error":blocked}
	return {"groups":groups,"again":true,"sources":scopes}

# A claimant can recover only the anonymous grants for its own source
# and original interval. The balance is derived from that receipt, even
# after a later grant, a stage change or the final exterior expiry.
func receipt(cut: Dictionary,source: String) -> Dictionary:
	var world = _world.get_ref()
	if world==null or not world.running or not world.valid_point(cut) or not _history.has(source):
		return {"status":"obsolete"}
	var entry: Dictionary = world.entry(cut.seq+1)
	if entry.get("at")!=cut.at: return {"status":"unknown"}
	for effect in entry.effects.values():
		var part: Dictionary = effect.intent.front()
		if part.owner!="H5" or part.basis!=[cut.seq,cut.at] or not part.record.has("intake"): continue
		var record: Dictionary = part.record.intake
		if not record.proofs.has(source): continue
		var answer := {"status":"applied","until":cut.at,"approved":{},"effect":effect.ref.duplicate()}
		for key in record.deliveries:
			var item: Dictionary = record.deliveries[key]
			if item.route.source!=source: continue
			answer.generation = record.proofs[source][item.route.stage].duplicate()
			answer.stage = item.route.stage
			answer.from = item.start
			answer.approved[key.sha256_text()] = item.amount
		if answer.approved.is_empty(): return {"status":"unknown"}
		if record.units.has(source):
			var field: Dictionary = _catalog.profiles[_history[source].front().row.profile].field
			answer.units = preload("measure.gd").units(field.stock,field.quantum)-record.units[source]
		return answer
	return {"status":"unknown"}

static func _notice(next: Dictionary,prior: Dictionary,at: int) -> Dictionary:
	var hit: Dictionary = (prior if next.is_empty() else next).duplicate(true)
	hit.from = prior.get("since",at)
	hit.until = at
	hit.change = "end" if next.is_empty() else ("begin" if prior.is_empty() else "change")
	if next.is_empty(): hit.load = 0.0
	return hit

func _accept(draft,reply: Dictionary) -> void:
	if draft.record.has("thermal"):
		_materials.accept(draft.contacts,reply.at)
		for source in draft.record.thermal: _unreceived[source] = reply.effect.duplicate()
		return
	if draft.record.has("intake"):
		exchange.accept(draft.record.intake)
		return
	if draft.record.has("field"):
		_index(draft.record.field,reply.effect)
		return
	var update: Dictionary = draft.record.distribution
	_replace_loads(update,reply.effect,_world.get_ref().entry(reply.effect[0]).mail)
	_unreceived[update.key] = reply.effect.duplicate()

func withdraw(parts: Array, at: int) -> bool:
	var ids := {}
	for part in parts:
		for id in part.retired: ids[id] = true
	if not exchange.withdraw(ids,at): return false
	for key in _loads.keys():
		var stream: Dictionary = _loads[key]
		for label in stream.keys():
			if not ids.has(stream[label].id): continue
			stream.erase(label)
			_bindings.erase(label)
		if stream.is_empty(): _loads.erase(key)
	return true

func _replace_loads(update: Dictionary,ref: Array,letters: Array) -> void:
	for letter in letters:
		if letter.effect!=ref: continue
		var hit: Dictionary = letter.data.basis
		_seen[letter.recipient] = true
		if hit.change=="end": _bindings.erase(hit.part)
		else: _bindings[hit.part] = letter
	if update.loads.is_empty(): _loads.erase(update.key)
	else: _loads[update.key] = update.loads

# A distribution can replace a subset while retaining older receipts.
# Match its delta to the actual envelopes, never to the latest field head.
func _restore_loads(update: Dictionary,effect: Dictionary,event: Dictionary,row: Dictionary) -> String:
	var origin: Dictionary = effect.intent.front()
	var name := JSON.stringify(["exposure",update.key,origin.basis[0]])
	var proposal = preload("proposal.gd")
	if origin.basis!=[effect.ref[0]-1,event.at] or origin.subject!=row.subject or origin.key!=proposal.identifier(name,row.subject,"field_change","") or not origin.letters.is_empty():
		return "invalid_exposure_origin"
	var before: Dictionary = _loads.get(update.key,{})
	var after: Dictionary = update.loads
	var recipients := {}
	for label in after:
		var item: Dictionary = after[label]
		var world = _world.get_ref()
		var at_issue: Dictionary = world.row_at(item.id,{"seq":origin.basis[0],"at":event.at,"run":world.run})
		var role: String = {"person":"H4","device":"E5"}.get(at_issue.get("kind"),"")
		if world.missing() or not at_issue.get("present",false) or role!=item.to: return "wrong_exposure_recipient"
		var epoch: int = at_issue.service.epoch if role=="E5" else -1
		if label!=JSON.stringify(["H5",update.key,item.id,epoch]) or recipients.has(item.id): return "invalid_exposure_identity"
		recipients[item.id] = true
		if item.to not in ["H4","E5"] or item.part!=label or item.medium!=row.medium or row.closed or item.zones.is_empty():
			return "unbound_exposure"
		if before.get(label)!=item and item.since!=event.at: return "invalid_exposure_start"
	var jobs := _changes(after,before,event.at)
	if jobs.is_empty() or effect.intent.size()!=jobs.size()+1: return "incomplete_exposure"
	var i := 0
	for letter in event.mail:
		if letter.get("effect")!=effect.ref: continue
		var label: String = letter.data.get("basis",{}).get("part","")
		if not jobs.has(label): return "extra_exposure"
		var hit: Dictionary = jobs[label]
		var part: Dictionary = effect.intent[i+1]
		var data := {"type":"pressure","basis":hit}
		if part.owner!="H5" or part.subject!=hit.id or part.key!=proposal.identifier(name,hit.id,"exposure",label) or part.basis!=origin.basis:
			return "invalid_exposure_part"
		if part.letters!=[{"recipient":hit.to,"data":data}] or letter.from!="H5" or letter.recipient!=hit.to or letter.subject!=hit.id or letter.data!=data:
			return "different_exposure"
		if letter.get("root")!=effect.root or letter.get("branch")!=[i+1,i] or letter.seq!=effect.ref[0] or letter.at!=event.at or letter.id!=JSON.stringify([origin.key,"H5",hit.to,i]):
			return "misplaced_exposure"
		jobs.erase(label)
		i += 1
	if not jobs.is_empty(): return "missing_exposure"
	_replace_loads(update,effect.ref,event.mail)
	return ""

func direct(point: Dictionary,installed: bool) -> Dictionary:
	if not installed and (not _history.is_empty() or not _seen.is_empty()): return {"error":"missing_field_provider"}
	if not _unreceived.is_empty(): return {"error":"unreceived_field"}
	var issue := recovered(point.at)
	if issue!="": return {"error":issue}
	var evidence := {"H4":{"prior":_seen.has("H4"),"rows":{}},"E5":{"prior":_seen.has("E5"),"rows":{}}}
	var snapshot := {}
	if not _live.is_empty():
		var measured := _measure(point,point.at,_world.get_ref().field_snapshot(point))
		if not measured.has("exposed"): return {"error":measured.get("error","missing_field_snapshot")}
		for key in _live:
			if _recipients(key,measured.exposed.get(key,{}),point.at)!=_loads.get(key,{}): return {"error":"different_exposure_scope"}
		snapshot = _coverage(measured.get("heating",{}))
	evidence.H2 = _materials.proof(snapshot)
	if evidence.H2.has("error"): return evidence.H2
	for stream in _loads.values():
		for label in stream:
			var hit: Dictionary = stream[label]
			if not _bindings.has(label): return {"error":"missing_direct_receipt"}
			var receipt: Dictionary = _bindings[label]
			var item := {"since":hit.since,"load":hit.load,"medium":hit.medium,"zones":hit.zones}
			if hit.to=="H4":
				item.effect = receipt.effect
				item.branch = receipt.branch
				item.root = receipt.root
				item.input = receipt.data
			else:
				item.point = hit.point
				item.cut = {"run":point.run,"at":hit.since,"seq":receipt.effect[0]}
			evidence[hit.to].rows.get_or_add(label,{})[hit.id] = item
	return evidence

static func _changes(current: Dictionary,prior: Dictionary,at: int) -> Dictionary:
	var jobs := {}
	for label in current:
		var old: Dictionary = prior.get(label,{})
		if current[label]!=old: jobs[label] = _notice(current[label],old,at)
	for label in prior:
		if not current.has(label): jobs[label] = _notice({},prior[label],at)
	return jobs

func publish(groups: Array,publication) -> Dictionary:
	var result := {}
	var by_key := {}
	for handle in groups:
		var draft = _offers.get(handle)
		var key: String = "" if draft==null else draft.key
		if draft==null or draft.point!=_world.get_ref().cursor() or by_key.has(key):
			for ref in groups: result[ref] = {"status":"conflicting_field_stage"}
			_offers.clear()
			return result
		by_key[key] = draft
	var receipts: Dictionary = publication.settle(by_key.values())
	for handle in groups:
		var draft = _offers[handle]
		var reply: Dictionary = receipts.get(draft,{})
		if reply.get("status")=="applied":
			_accept(draft,reply)
		result[handle] = {"status":reply.get("status","missing_field_publication")}
	_offers.clear()
	return result

# Only E2 calls this when decorating an already authorized history ray.
func media(cut: Dictionary) -> Dictionary:
	var world = _world.get_ref()
	if world==null or not world.valid_point(cut): return {"error":"missing_field_basis"}
	var regions := []
	for key in _history:
		var rows: Array = _history[key]
		if rows.front().effect[0]>cut.seq or rows.back().row.closed and rows.back().effect[0]<=cut.seq: continue
		# Before and after a stage can have equal time but different cuts.
		for i in range(rows.size()-1,-1,-1):
			var segment: Dictionary = rows[i]
			if segment.effect[0]>cut.seq: continue
			var row: Dictionary = segment.row
			if row.start>cut.at or row.until<cut.at: return {"error":"missing_field_stage"}
			if not row.closed:
				regions.append({"point":row.point,"radius":row.radius,"density":row.intensity*row.extinction})
			break
	if regions.is_empty(): return {"regions":[],"fleet":{}}
	var vehicles: Dictionary = world.vehicle_models(cut)
	if world.missing(): return {"error":"missing_field_fleet"}
	return {"regions":regions,"fleet":vehicles}

func optics(cut: Dictionary,origin: Vector3,end: Vector3,paths := {}) -> Dictionary:
	var field := media(cut)
	if field.has("error"): return field
	if field.regions.is_empty(): return {"transmission":1.0,"bands":[]}
	return _light.call(cut,field.fleet,origin,end,field.regions,paths)

# R6 submits the same authorized ray at the two adjacent cuts. Looking at
# the moving source's two different positions would split a continuous cue.
func changed(before: Dictionary,after: Dictionary,origin: Vector3,end: Vector3) -> Dictionary:
	# A continuously moving obstruction changes chord lengths, not the
	# exposure's identity. Only compare the two sides of actual jumps.
	var world = _world.get_ref()
	for seq in range(before.seq+1,after.seq+1):
		var event: Dictionary = world.entry(seq)
		if event.is_empty(): return {"error":"missing_field_basis"}
		var discrete := false
		for group in event.effects.values():
			if group.intent.front().owner=="H5" and group.intent.front().record.has("field"): discrete = true
		for id in event.patch:
			var patch: Dictionary = event.patch[id]
			if patch.has("geometry") or patch.has("present") or (patch.has("placement") and not event.paths.has(id)):
				discrete = true
		if not discrete: continue
		# Finish continuous paths before applying this instant's changes.
		var left := {"seq":seq-1,"at":event.at,"run":before.run}
		var right := {"seq":seq,"at":event.at,"run":before.run}
		var a := optics(left,origin,end,event.paths)
		if a.has("error"): return a
		var b := optics(right,origin,end)
		if b.has("error"): return b
		if a.bands!=b.bands: return {"changed":true}
	return {"changed":false}

func close() -> void:
	_materials.close()
	exchange.close()
	_offers.clear()
	_live.clear()
	_history.clear()
	_light = Callable()
	_survey = Callable()
	_span.clear()
	_loads.clear()
	_bindings.clear()
	_seen.clear()
	_unreceived.clear()
	_split = null
	_catalog = {}
