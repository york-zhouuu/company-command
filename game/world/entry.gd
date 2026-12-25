extends "../runtime/participant.gd"

func manifest() -> Dictionary:
	return {"id":"E2","empty_from":{"E2.portions":"E5","E2.disclosure":"B4"},"after":["G6"],
		"needs":["E1.opening","G6.sensory_parts","G6.visibility","G6.propagation","G3.field_light","G3.field_exposure","G3.onboard","G3.flight_resolve","G3.review","G3.observe","G3.cabin","H4.receipt","E5.receipt"],
		"roles":["driver"],"history":history,
		"projections":{"heat":{"to":["H2"],"version":1,"fields":["loads"],"select":_exterior},
			"exterior":{"to":["H4","E5"],"version":1,"fields":["loads"],"select":_exterior},
			"cabin_balance":{"to":["H3"],"version":1,"fields":["tracks"],"select":_cabin_balance},
			"flight_match":{"to":["H5"],"version":2,"fields":["direct","delegations","balance"],"select":_flight_match},
			"motion":{"to":["B4"],"version":1,"fields":["motion"],"select":_public_motion}},
		"give":{"operation_proof":[["D1","D2","E3","H2","E5"],operation_proof,1,true],"emission":[["H5"],emission],"amended_shares":[["H4"],amended_shares],"practice_record":[["C2"],practice_record],"handoff_receipts":[["D1"],handoff_receipts],"defense_paid":[["E3"],defense_paid],"action_proof":[["D1","D2","E3","B2"],action_proof,1,true],"read":[["E1","D1","D2","E3","E4","E5","C2","C5","G3","H4","B1"],reader,1,true],
			"point":[["B1","B2","B3","B4","C2","E3","D1","D4","D5"],point],
			"location":[["H1"],location],
			"structure":[["H2"],structure],
			"moving_load":[["G3"],moving_load],
			"senses":[["B2"],senses,2],
			"observation":[["B2"],observe,2],
			"evidence":[["B1","H4","E5"],evidence,2,true],
			"fleet":[["H3"],fleet],"field":[["H3"],field],
			"impact":[["H3"],impact],
			"portions":[["H5"],allocation,2,true],
			"flight":[["H5"],flight],"flight_history":[["H5"],flight_history],
			"opening_regions":[["G3"],opening_regions],"structure_motion":[["G3"],structure_motion],"flight_basis":[["G3"],flight_basis],
			"protection":[["H4","E5"],protection,1,true],
			"release_at":[["E5"],release_at],
			"protection_receipt":[["H4"],protection_receipt],
			"layer":[["H3","H4","E5","H5"],layer,1,true],
			"contact":[["H3"],contact,1,true],
			"fact":[["D3","D4"],fact],"restore_facts":[["C2"],restore_facts,1,true],
			"surface":[["B2"],surface,2],
			"outward":[["B4"],outward],
			"memory_cut":[["B3"],memory_cut],"exit":[["D4"],withdrawal]}}

const Projection = preload("projections.gd")
var _policy := {}
var rules = preload("contract.gd").new()
var _world
var _exposure
var _split = preload("portions.gd").new()
var _observer
var _releases
var _opening_items := {}
var _mounting := false

func define(sources: Dictionary) -> String:
	var definitions := {}
	for id in sources:
		var declaration: Dictionary = sources[id].call()
		_policy[id] = declaration.rights
		definitions[id] = declaration.definition
	for id in definitions:
		var error: String = rules.declare(id,definitions[id],_policy)
		if error != "": return id + "/" + error
	return rules.freeze(_policy)

func versions() -> Dictionary:
	return rules.versions.duplicate()

func begin(_content: Dictionary, storage) -> String:
	_world = preload("world.gd").new(run,battle,rules,_policy,storage)
	return ""

func establish(plan: Dictionary, prior: Dictionary, at: int) -> String:
	return _world.recover(prior,at,startup_mode=="history") if restoring else _world.establish(plan.entities)

func mount(content: Dictionary) -> String:
	if restoring:
		_split.legacy = not previous.has("E2.portions")
	var opening: Dictionary = take("E1.opening")
	_world.exit_zones = opening.zones
	_opening_items = content.entities.get("E5",{})
	_mounting = true
	_exposure = preload("disclosure.gd").new(_world)
	_exposure.set_declared_people(opening.declared_people)
	parts["E2.disclosure"] = _exposure
	parts["E2.portions"] = _split
	var paths := {}
	for id in _policy:
		if _policy[id].get("partition",false):
			paths[id] = _policy[id].get("deliver",[]).filter(func(peer): return _policy.get(peer,{}).has("accepts"))
	var receivers := {}
	for name in ports:
		if name.ends_with(".receipt"):
			var id: String = name.get_slice(".",0)
			receivers[id] = {"kind":_policy[id].accepts,"read":ports[name]}
	var propagation: Dictionary = take("G6.propagation")
	_split.install(_world,queue,paths,receivers,ports["G3.cabin"],propagation)
	_world.fields = preload("field_ledger.gd").new(_world,_split,propagation,ports["G3.field_light"],ports["G3.field_exposure"])
	_releases = preload("releases.gd").new(_world)
	_world.flight = preload("flight_round.gd").new(_world,_split,ports["G3.flight_resolve"])
	_world.flight.onboard = ports["G3.onboard"]
	_world.bind_review(ports["G3.review"])
	_observer = preload("observation.gd").new(_world,ports["G3.observe"],_exposure,take("G6.visibility"))
	return _observer.view.install(_world,content,ports["G6.sensory_parts"])

func initialize() -> String:
	if not restoring and _world.collective != null:
		return _world.collective.initialize(point())
	return ""

func restore_facts(groups: Array, caller: String) -> Dictionary:
	if not restoring or stage!="preparing" or startup_mode=="history":
		return {}
	for group in groups:
		if group.port.owner()!=caller:
			return {}
	return _world.restore_facts(groups)

func phase(next: String) -> void:
	super.phase(next)
	if _world != null: _world.running = running()

func point() -> Dictionary:
	return _world.cursor()

func checkpoint() -> Dictionary:
	return _world.checkpoint()

var _direct := {}
var _balance := {}

var _operations

func operation_proof(cut: Dictionary, query: Dictionary, caller: String) -> bool:
	if not at_evidence(cut): return false
	if _operations==null:
		_operations = preload("operation_proof.gd").new()
		_operations.collect(_world,cut)
	return _operations.check(caller,query)

func end_evidence() -> void:
	_operations = null
	_split.legacy = false
	_direct = {}
	_balance = {}
	super.end_evidence()

func _exterior(_record: Dictionary,caller: String,request: Dictionary) -> Dictionary:
	if not at_evidence(request.point): return {}
	return {"loads":_direct[caller]}

func _cabin_balance(_record: Dictionary,_caller: String,request: Dictionary) -> Dictionary:
	return {"tracks":_balance.tracks} if at_evidence(request.point) else {}

func _flight_match(_record: Dictionary,_caller: String,request: Dictionary) -> Dictionary:
	if not at_evidence(request.point): return {}
	var direct := {"H2":preload("load_sources.gd").heat_intervals(_direct.H2.rows)}
	for id in ["H4","E5"]:
		direct[id] = preload("load_sources.gd").intervals(_direct[id].rows)
	var balance: Dictionary = _split.flight_balance(request.point)
	balance.prior = _split.legacy
	return {"direct":direct,"delegations":_balance.delegations,"balance":balance}

func flight_history() -> Dictionary:
	if stage not in ["history","finished"]: return {"error":"outside_history"}
	var data: Dictionary = _split.flight_balance(point(),true)
	if data.has("error"): return data
	return {"version":1,"point":point(),"events":data.events}

func proof(saved: Dictionary) -> Dictionary:
	var pending: Dictionary = saved["E2.portions"].requests
	for job in _split.pending():
		if pending.get(job.id) != job.data: return {"error":"partition_work"}
	_balance = _split.cabin_balance(_evidence_cut)
	if _balance.has("error"): return _balance
	_direct = _world.fields.direct(_evidence_cut,_policy.has("H5"))
	if _direct.has("error"): return _direct
	return {"motion":preload("../runtime/edition.gd").receipt(saved["E2.disclosure"].delivery)}

func _public_motion(record: Dictionary, _caller: String, request: Dictionary) -> Dictionary:
	if request.is_empty(): return {"motion":{}}
	var receipt: Dictionary = record.motion
	if request.scope!=receipt.scope: return {"motion":{"scope":receipt.scope}}
	return {"motion":{"scope":receipt.scope,"confirmed":receipt.confirmed,"rows":receipt.rows}}

func reader(scope: Dictionary, caller: String):
	return _world.access(caller,scope)

func location():
	return Projection.Location.new(_world)

func moving_load(id: String,cut: Dictionary) -> Dictionary:
	return _world.moving_load(id,cut)

func structure():
	return Projection.Structure.new(_world)

func senses():
	return {"changes":_observer.view.changes,"windows":_observer.view.windows,
		"conditions":_observer.view.conditions,"withdraw":_observer.withdraw}

func ready() -> String:
	_mounting = false
	_opening_items = {}
	return _world.reopen_sources() if restoring else ""

# X4 binds the requester. No reader or callback survives a proof window.
func evidence(use: String, args: Dictionary, caller: String) -> Dictionary:
	if _world==null or not _world.live: return {}
	if _mounting:
		if caller=="E5" and use=="initial":
			return Evidence.initial(_world,_opening_items)
		if restoring and caller=="B1" and use=="empty_history":
			return {"empty":Evidence.empty_history(_world)}
		return {}
	if not at_evidence(point()): return {}
	match caller:
		"B1":
			if use=="claims": return Evidence.claims(_world)
		"E5","H4":
			if use=="boundary": return {"point":point(),"pending":not _world.mail(caller).is_empty()}
			if caller=="E5" and use=="measurement": return _world.measured(args.item,args.effect)
			if caller=="E5" and use=="emission": return _world.confirmed_release(args.effect,args.slot)
			if caller=="E5" and use=="effect": return {"matched":_world.owned_effect(caller,args.subject,args.effect)}
			if caller=="H4" and use=="body": return Evidence.body(_world,args.subject,args.identity)
	return {}

const Evidence = preload("checkpoint_evidence.gd")

func field(openings: Callable,request: Callable,grant: Callable) -> bool:
	return _world.fields.exchange.bind(openings,request,grant)

func fleet():
	return Projection.Fleet.new(_world,ports["G3.cabin"],_split)

func observe(light: Callable, listening: Callable) -> Dictionary:
	return _observer.connect_views(light,listening)

func impact() -> Dictionary:
	return _split.vehicle_port()

func opening_regions(cut: Dictionary, ids: Array) -> Dictionary:
	if not _world.valid_point(cut): return {}
	var result := {}
	for id in ids:
		var row: Dictionary = _world.row_at(id,cut)
		var gate: Dictionary = _world.passage_view(row.get("passage",{}))
		if row.get("present",false) and gate.has("region") and not gate.get("vehicle",false) and (gate.get("open",false) or not row.has("parent_source")):
			result[id] = {"region":gate.region,"source":gate.get("leaf",id),"axis":gate.get("axis",-1),"capacity":gate.get("capacity",2147483647)}
			if gate.has("local"):
				result[id].local = gate.local
				result[id].frame = gate.original_frame if gate.has("original_frame") else _world.row_at(gate.leaf,cut).structure.frame
	return result

func structure_motion(cut: Dictionary, through: int, paid := false) -> Dictionary:
	if cut!=_world.cursor() or through<cut.at: return {"error":"obsolete"}
	if _world.collective==null: return {"paths":{},"at":through}
	if paid: return {"paths":_world.collective.reached(),"at":cut.at}
	return _world.collective.moving_members(cut,through)

func flight_basis(cut: Dictionary, through: int) -> Dictionary:
	if not running(): return {"error":"obsolete"}
	var basis: Dictionary = _world.flight_basis(cut,through)
	if not basis.has("error"):
		if not _observer.listeners.is_valid(): return {"error":"missing_attendance"}
		var ranges: Dictionary = _observer.listeners.call(cut)
		if ranges.has("error"): return ranges
		basis.listeners = ranges.listeners
	return basis

func release_at(ref: Array, slot: String) -> Dictionary:
	if not running(): return {}
	var issued: Dictionary = _world.confirmed_release(ref,slot)
	if issued.get("delegate")!="H5": return {}
	var output := {}
	for key in ["model","version","rule_version","function","mode","kind","unit","amount","life","profile","epoch","until","supported","guidance"]:
		if issued.has(key): output[key] = issued[key]
	return output

func protection_receipt(handle, cut: Dictionary, effect: Array, members: Dictionary) -> String:
	if not running(): return "obsolete"
	return _world.protection_receipt(handle,cut,effect,members)

func protection(cut: Dictionary, ref, draft, role: String):
	if not running() or _world.cursor()!=cut: return null
	return _world.reserve_protection(cut,ref,draft,role)

func layer(cut: Dictionary, stage_name: Variant, role: String) -> String:
	if not running() or cut!=_world.cursor(): return "expired"
	if role=="H3":
		if stage_name=="incoming": _split.receiving_vehicles(cut.at,true)
		elif stage_name=="collected":
			_split.receiving_vehicles(cut.at,false)
			return "ready"
		elif stage_name is Array:
			return "ready" if _split.open_prior(cut.at,stage_name,role) else "waiting"
	if not _releases.allocated(cut): return "waiting"
	if role in ["H4","E5"] and stage_name!="receive": return "forbidden"
	if role in ["H3","H5"] and stage_name not in ["next","incoming","sample"]: return "forbidden"
	return "ready" if _world.flight.closed_layer(cut.at,role,stage_name) else "waiting"

func defense_paid(effect: Array,watch: Dictionary,stage: Dictionary,expense: String,lease: int) -> bool:
	if at_evidence(point()): return _world.paid_step(effect,watch,stage,expense,lease,true)
	if not running() or _world.now!=stage.due: return false
	return _world.paid_step(effect,watch,stage,expense,lease)

func flight() -> Dictionary:
	return {"recover":_releases.resume,"field":_world.fields.delivery(),"observe":_world.flight.observe,"reading":_world.flight.reading,"origins":_releases.origins,"bind":_world.flight.bind,"prepare":_world.flight.prepare,"immediate":_world.flight.immediate,
		"ack":_world.flight.acknowledge,"receive":_world.flight.receive.bind(_releases),
		"span_result":_world.flight.result}

func allocation(caller: String) -> Dictionary:
	return _split.for_owner(caller)

func contact(caller: String):
	return Projection.Contact.new(_world,caller)

func fact() -> Callable:
	return _exposure.fact

func surface() -> Callable:
	return _observer.surface

func outward() -> Callable:
	return _exposure.outward

# An absent observer is not proof of a completed extraction. Only expose
# the personal event reference, never the other members of the group.
func memory_cut(cut: Dictionary, actor: String, person: String) -> Dictionary:
	if cut!=point() or not (running() or at_evidence(cut) or stage=="settling"): return {}
	var row: Dictionary = _world.row_at(actor,cut)
	if row.get("kind")!="person" or row.get("identity")!=person: return {}
	var reference := {}
	if not row.present:
		var receipt: Dictionary = _world.departure(actor,cut)
		if not receipt.get("ids",{}).has(actor): return {}
		row = _world.row_at(actor,{"run":cut.run,"seq":receipt.seq-1,"at":receipt.at})
		if row.get("identity")!=person: return {}
		reference = {"seq":receipt.seq,"at":receipt.at,"effect":receipt.effect}
	if preload("../people/sensory_limits.gd").resolve(row).dead: return {"state":"dead"}
	if reference.is_empty(): return {"state":"present"}
	return {"state":"departed","reference":reference}

func withdrawal(cut: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary() or cut!=point(): return {"error":"outside_end"}
	return {"row":_exit_row,"location":_exit_location}

func _exit_location(id: String, cut: Dictionary) -> Dictionary:
	if stage!="paused" or cut!=point(): return {}
	var row: Dictionary = _world.row_at(id,cut)
	if row.get("kind") not in ["vehicle","person"]: return {}
	if row.present: return _world.location(id,cut)
	var exit: Dictionary = _world.departure(id,cut)
	if not exit.get("ids",{}).has(id): return {}
	var pose: Dictionary = _world.location(id,{"run":cut.run,"seq":exit.seq-1,"at":exit.at})
	if pose.is_empty(): return {}
	pose.departure = {"at":exit.at,"seq":exit.seq,"effect":exit.effect}
	return pose

func _exit_row(actor: String,cut: Dictionary) -> Dictionary:
	if stage!="paused" or cut!=point(): return {}
	var row: Dictionary = _world.row_at(actor,cut)
	if row.get("kind")!="person": return {}
	var result := {}
	if not row.present:
		var receipt: Dictionary = _world.departure(actor,cut)
		if not receipt.get("ids",{}).has(actor): return {}
		row = _world.row_at(actor,{"run":cut.run,"seq":receipt.seq-1,"at":receipt.at})
		result.departure = {"at":receipt.at,"seq":receipt.seq,"effect":receipt.effect}
	result.identity = row.identity
	result.host = row.placement.get("host","")
	return result

func history(seq: int,ids: Array) -> Dictionary:
	return _world.structural_history(seq,ids,true,true)

func close() -> void:
	_mounting = false
	_opening_items = {}
	if _observer != null: _observer.close()
	super.close()
	if _world != null: _world.close()

# Only the scheduler consumes this driver. No world object goes into a module list.
var collective:
	get: return _world.collective

func persistable(data) -> bool:
	return _world.persistable(data)

func cursor() -> Dictionary:
	return point()

func open_boundary(at: int) -> void:
	_world.open_boundary(at)

func finish_boundary() -> void:
	_world.finish_boundary()

func publish(groups: Array) -> Dictionary:
	return _world.publish(groups)

# A cut-local comparison. No world log, location or pulse body leaves E2.
func handoff_receipts(cut: Dictionary) -> Dictionary:
	if not at_evidence(cut): return {"error":"closed_evidence"}
	var receipts := []
	var arrivals := []
	var departures := []
	var walks := {}
	var transports := {}
	var exchanges := {}
	for seq in range(2,cut.seq+1):
		var event: Dictionary = _world.entry(seq)
		if not event.has("effects"): return {"error":"missing_receipt_origin"}
		for group in event.effects.values():
			var issue := {}
			var receipt := {}
			var drive := {}
			var arrival := {}
			for part in group.intent:
				var row: Dictionary = part.get("record",{})
				if part.owner=="E3" and row.has_all(["patient","method","work","old","new","expense"]) and not group.get("physical",{}).has("stopped"):
					if exchanges.has(row.expense) or part.subject!=row.patient:
						return {"error":"foreign_exchange_receipt"}
					exchanges[row.expense] = group.ref.duplicate()
				if part.owner=="E3" and row.has("extraction"):
					departures.append({"action":row.extraction.duplicate(true),"at":event.at})
				if part.owner=="E3" and row.has("arrived") and not group.get("physical",{}).has("stopped"):
					arrivals.append({"zone":row.arrived,"step":row.index,"team":row.participants.duplicate(),"action":row.work,
						"at":event.at,"expense":row.expense,"effect":group.ref.duplicate(),"rescue":true})
				if part.owner=="E3" and row.get("outward")=="rescue" and row.get("phase")=="perform" and not part.paths.is_empty():
					if row.to!=event.at or row.from>=row.to: return {"error":"transport_interval"}
					var span: Dictionary = transports.get_or_add(row.expense,{"work":row.work,"team":row.participants,
						"step":row.index,"start":row.from,"through":row.from,"duration":0})
					if row.work!=span.work or row.index!=span.step or span.team!=row.participants or span.through>row.from:
						return {"error":"transport_origin"}
					span.through = row.to
					span.duration += row.to-row.from
				if part.owner=="E3" and row.get("outward")=="motion" and row.has("walk_edge"):
					if not row.has_all(["from","to","expense","walk_edge","elapsed","edge_done"]) or row.to!=event.at or row.from>=row.to:
						return {"error":"walk_interval"}
					var path: Array = part.paths.get(part.subject,[])
					if path.is_empty() or path.front().at!=row.from or path.back().at!=row.to: return {"error":"walk_path"}
					var walk: Dictionary = walks.get_or_add(row.expense,{"actor":part.subject,"id":row.work,"from":row.from,
						"to":row.from,"edge":row.walk_edge,"offset":row.elapsed,"done":false})
					if walk.id!=row.work or walk.actor!=part.subject or walk.to!=row.from or walk.done or walk.edge!=row.walk_edge:
						return {"error":"walk_continuity"}
					if walk.offset+(walk.to-walk.from)!=row.elapsed: return {"error":"walk_elapsed"}
					walk.to = row.to
					walk.done = row.edge_done
					walk.last = {"effect":group.ref.duplicate(),"root":group.root.duplicate()}
				if row.has("zone") and not group.get("physical",{}).has("stopped"):
					if part.owner=="E3" and row.get("work","").begins_with("E3.vehicle/"):
						if not drive.is_empty() or row.actor!=part.subject: return {"error":"ambiguous_drive"}
						drive = row
					if part.owner=="H3" and row.get("effect") in ["drive","tow"]:
						if not arrival.is_empty(): return {"error":"ambiguous_arrival"}
						arrival = row
				if not row.has("rear"): continue
				if part.owner=="E3":
					if not issue.is_empty() or row.actor!=part.subject: return {"error":"ambiguous_transfer"}
					issue = row
				if part.owner=="H3":
					if not receipt.is_empty() or row.effect!="receive" or row.rear.item!=part.subject: return {"error":"ambiguous_receipt"}
					receipt = row
			if not drive.is_empty() or not arrival.is_empty():
				if drive.is_empty() or arrival.is_empty(): return {"error":"missing_vehicle_arrival"}
				if drive.to!=event.at or drive.actor!=arrival.operator or drive.actor not in drive.team:
					return {"error":"foreign_vehicle_arrival"}
				for field in ["zone","step","method","team"]:
					if drive[field]!=arrival[field]: return {"error":"inconsistent_vehicle_arrival"}
				arrivals.append({"zone":drive.zone,"step":drive.step,"team":drive.team.duplicate(),"action":drive.work,
					"at":event.at,"expense":drive.expense,"effect":group.ref.duplicate()})
			if issue.is_empty() and receipt.is_empty(): continue
			if issue.is_empty() or receipt.is_empty() or issue.rear!=receipt.rear: return {"error":"unpaired_receipt"}
			var grant: Dictionary = issue.rear
			if grant.at!=event.at or grant.action!=issue.work or grant.step!=issue.step or grant.step!=receipt.step or grant.operator!=issue.actor or grant.operator!=receipt.operator or grant.actor!=receipt.recipient:
				return {"error":"foreign_receipt"}
			receipts.append({"grant":grant.duplicate(true),"expense":issue.expense,"effect":group.ref.duplicate()})
	return {"receipts":receipts,"arrivals":arrivals,"departures":departures,"walks":walks,"transports":transports,"exchanges":exchanges}

func practice_record(reference: Array, cut: Dictionary) -> Dictionary:
	if not (at_evidence(cut) or (running() and cut==point())):
		return {}
	return _world.practice_record(reference,cut)

func action_proof(cut: Dictionary, query: Dictionary, caller: String) -> bool:
	if not at_evidence(cut): return false
	return _world.action_receipt(caller,query)

func amended_shares(cut: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary() or point()!=cut: return {"error":"unsettled_shares"}
	return {"rows":_split.amended_shares("H4")}

func emission(ref: Array, cut: Dictionary) -> Dictionary:
	if stage!="paused" or not queue.public_boundary() or point()!=cut: return {}
	return _world.emission(ref,cut)
