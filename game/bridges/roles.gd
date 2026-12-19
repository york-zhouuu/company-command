extends RefCounted
## Dual-bridge exercise adapters for personal options, choices and approval.
const Field=preload("res://bridges/field.gd")
const Decisions=preload("res://bridges/decisions.gd")
var decisions
var _intel
var _radio
var _planned := {}
var _received := {}
var _offered := {}
var _aim := {}
var destinations := {}
var _brief: Dictionary

func _init(parts, run: String, intel, radio, config: Dictionary, ids: Array):
	_intel=intel
	_radio=radio
	decisions=Decisions.new(parts,run,config.get("rules",{}),ids)
	_brief=config.get("plan",{})

func _ask(who: String, kind: String, material: Dictionary, options: Array, extra: Dictionary, key: String) -> void:
	options.append({"id":"wait"})
	var input := {"who":who,"kind":kind,"at":material.at,"material":material,"options":options}
	input.merge(extra)
	decisions.ask(input,key)

func brief() -> void:
	if _brief.is_empty(): return
	for who in Field.RESERVE:
		_intel.memory.remember(who,{"kind":"简报","field":"plan","value":_brief.text,
			"seen":0,"id":"plan/"+str(_brief.version)},0)
		var doc: Dictionary=_intel.memory.material(who,0,"预案",["plan","body"])
		_ask(who,"plan",doc,[{"id":"prepare"},{"id":"reconsider"}],{"plan":_brief},who+"/plan")

func receive(item: Dictionary, at: int) -> void:
	var who: String=item.who
	var order: Dictionary=item.order
	_received[who]=order
	if not order.limit.is_empty(): destinations.erase(who)
	_intel.memory.remember(who,{"id":"order/"+str(order.version),"field":"order","kind":"命令",
		"value":order.text,"seen":order.at,"arrived":item.arrived},at)
	var doc: Dictionary=_intel.memory.material(who,at,"接令",["order","body"])
	var plan: Dictionary=_planned.get(who,{})
	if not plan.is_empty() and plan.version==order.plan and plan.lane==order.lane and order.limit.is_empty() and _intel.memory.current(who,plan.basis,at):
		var entry := {"who":who,"at":at,"kind":"order","choice":"go","origin":plan.attempt,
			"basis":doc.fields,"version":order.version,"arrived":item.arrived,"requested":at}
		decisions.log.append(entry)
		_submit(who,order,entry)
	else:
		var options := [] if not order.limit.is_empty() else [{"id":"go","lane":order.lane}]
		_ask(who,"order",doc,options,{"order":order,"arrived":item.arrived},who+"/order")
	_planned.erase(who)

func _submit(who: String, order: Dictionary, entry: Dictionary) -> void:
	if who not in Field.RESERVE or _received.get(who,{}).get("version")!=order.version or not order.limit.is_empty():
		entry.status="not_authorized"
		return
	entry.status="approved"
	entry.lane=order.lane
	destinations[who]=order.lane

func _offer(who: String, fact: Dictionary, at: int) -> void:
	var key: String=who+"/"+fact.field
	var status: String=fact.get("status","heard")
	if _offered.get(key)==status: return
	_offered[key]=status
	_radio.report(who,fact,at,"device")
	consider_report(who,fact.field,at)

# A later request to confirm a contact must use what the speaker knows
# now. Re-reading a source does not send anything on its own.
func consider_report(who: String, field: String, at: int) -> void:
	var doc: Dictionary=_intel.memory.material(who,at,"直报",[field])
	if doc.facts.is_empty(): return
	_ask(who,"report",doc,[{"id":"send"},{"id":"recall"}],{},who+"/"+field+"/"+doc.facts.front().get("status","heard"))

func consider(who: String, own: Dictionary, at: int) -> void:
	var doc: Dictionary=_intel.current_view(who,at)
	var options := []
	var reach: float=Field.POST_RANGE if who in Field.BLUE else Field.RANGE
	for fact in doc.facts:
		if who in Field.BLUE:
			_offer(who,fact,at)
		if fact.kind!="视觉" or fact.status!="active": continue
		var distance: float=own.p.distance_to(fact.position)
		if distance<=reach+3.0:
			options.append({"id":fact.field,"distance":roundi(distance),"ref":fact.id})
	var key:=who+"/aim"
	if decisions.pending(key): return
	if options.is_empty():
		_aim.erase(who)
		return
	_ask(who,"aim",doc,options,{"moving":own.moving,"previous":_aim.get(who,"")},key)

func apply_ready(rows: Dictionary, at: int) -> void:
	for answer in decisions.ready(at):
		var input: Dictionary=answer.input
		var entry: Dictionary=answer.decision
		var who: String=input.who
		if rows[who].hp<=0:
			entry.status="incapacitated"
			continue
		# A report quotes a dated direct observation, even if it is now old.
		# An action on changing evidence needs a fresh judgment.
		if input.kind!="report" and not _intel.memory.current(who,input.material,at):
			entry.status="reconsider"
			if input.kind=="order" and _received[who].version==input.order.version:
				var doc: Dictionary=_intel.memory.material(who,at,"接令",["order","body"])
				_ask(who,"order",doc,input.options.slice(0,-1),{"order":input.order,"arrived":input.arrived},who+"/order")
			continue
		match input.kind:
			"aim":
				if entry.choice=="wait": _aim.erase(who)
				else: _aim[who]=entry.choice
				# Accept a combined proposal outside the menu. Each additional
				# step still needs an actual personal observation and a link.
				for step in answer.also:
					if who not in Field.BLUE or not step is Dictionary or step.get("action")!="report": continue
					for fact in input.material.facts:
						if fact.id==step.get("ref") and fact.kind=="视觉":
							entry.get_or_add("reports",[]).append(fact.id)
							_radio.report(who,fact,at,"report",entry.attempt)
							break
			"report":
				if entry.choice=="send":
					_radio.report(who,input.material.facts.front(),at,"report",entry.attempt)
				elif entry.choice=="recall":
					var field: String=input.material.facts.front().field
					var recalled: Dictionary=_intel.memory.recall(who,field,at)
					if not recalled.value.is_empty():
						var statement := {"kind":"回忆","field":field,"seen":recalled.seen,
							"id":recalled.basis.front(),"value":recalled.value}
						_radio.report(who,statement,at,"report",entry.attempt)
			"plan":
				if entry.choice=="prepare" and not _received.has(who):
					_planned[who]={"version":input.plan.version,"lane":input.plan.lane,
						"attempt":entry.attempt,"basis":input.material}
			"order":
				entry.merge({"version":input.order.version,"arrived":input.arrived})
				if entry.choice=="go": _submit(who,input.order,entry)

# Resolve only a current personal contact. Range is checked at the scene,
# not disclosed as a query against an invisible target.
func authorized(rows: Dictionary, at: int) -> Dictionary:
	var aim := {}
	for who in rows:
		if rows[who].hp<=0 or not _aim.has(who): continue
		var target: String=_intel.senses.resolve(who,_aim[who],at)
		if target.is_empty() or rows[target].hp<=0: continue
		var reach: float=Field.POST_RANGE if who in Field.BLUE else Field.RANGE
		if rows[who].p.distance_to(rows[target].p)<=reach:
			aim[who]=target
	return aim

func save() -> Dictionary:
	return {"planned":_planned,"received":_received,"offered":_offered,"aim":_aim,
		"destinations":destinations,"decisions":decisions.save()}.duplicate(true)

func restore(data: Dictionary, at: int) -> bool:
	if not data.has_all(["planned","received","offered","aim","destinations","decisions"]): return false
	if not decisions.restore(data.decisions,at): return false
	# An order or a plan alone cannot prove a person's prior choice.
	var prepared := {}
	var approved := {}
	for e in decisions.log:
		if e.kind=="plan" and e.choice=="prepare":
			prepared[e.who]=e.attempt
		if e.kind=="order" and e.status=="approved":
			if e.has("origin") and prepared.get(e.who)!=e.origin: return false
			approved[e.who]=e.lane
	for who in data.planned:
		if prepared.get(who)!=data.planned[who].attempt: return false
	for who in data.destinations:
		if approved.get(who)!=data.destinations[who]: return false
	_planned=data.planned.duplicate(true)
	_received=data.received.duplicate(true)
	_offered=data.offered.duplicate()
	_aim=data.aim.duplicate()
	destinations=data.destinations.duplicate()
	return true
