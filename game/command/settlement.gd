extends RefCounted
## D4. The public result is deliberately separate from custody grants and draw evidence.
const Decision = preload("extraction.gd")

static func _inside(zones: Dictionary, point: Vector3) -> bool:
	for box in zones.values():
		if preload("../world/zone.gd").contains(box,point): return true
	return false

static func _alive(actor: String, roster: Dictionary, health: Dictionary) -> bool:
	var record: Dictionary = health.get(roster.get(actor,""),{})
	return record.get("status")=="present" and record.get("alive",false)

static func _fleet(rows: Dictionary, cut: Dictionary, own: Dictionary, health: Dictionary, takeover: bool, locate: Callable) -> Dictionary:
	var roots := {}
	var hosts := {}
	for id in rows:
		var row: Dictionary = rows[id]
		if row.kind=="component":
			hosts[id] = row.root
			continue
		hosts[id] = id
		var pose: Dictionary = locate.call(id,cut)
		if pose.is_empty(): return {"error":"vehicle_position"}
		var driver: bool = not row.drivers.is_empty()
		var crew: bool = row.operators.any(func(actor): return _alive(actor,own,health))
		var receipt: Dictionary = row.receipt
		var tug: Dictionary = rows.get(receipt.get("tractor",""),{})
		var pulled: bool = receipt.get("source")=="tow" and receipt.get("attached",false) and tug.get("own",false) and receipt.operator in tug.get("operators",[]) and _alive(receipt.operator,own,health)
		var extracted: bool = pose.has("departure")
		if extracted and pose.departure!=row.get("departure"): return {"error":"vehicle_receipt"}
		var accepted: bool = receipt.get("completed")=="received" and receipt.has("rear")
		var recovered: bool = extracted or (takeover and (crew or pulled or accepted))
		roots[id] = {"point":pose.point,"transport":driver,"own":row.own,"received":extracted,
			"destination":"party" if row.own and recovered else "ended"}
	return {"roots":roots,"hosts":hosts}

static func conclude(cut: Dictionary, fleet: Dictionary, sources: Dictionary, team: Dictionary, attendance: Dictionary,
		rule: Dictionary, result: Dictionary, parent: Dictionary, support: Callable) -> Dictionary:
	var prior := Decision.reveal(parent,team.missing)
	if prior.has("error"): return prior
	var carriers := _fleet(fleet,cut,team.own,attendance,result.takeover,sources.location)
	if carriers.has("error"): return carriers
	var persons := {}
	var evidence := {}
	var pending := []
	var public_list := {}
	var goods := {}
	var vehicles := {}
	for root in carriers.roots:
		var vehicle: Dictionary = carriers.roots[root]
		if vehicle.own: vehicles[root] = {"destination":vehicle.destination,"takeover":result.takeover}
	for actor in team.own:
		var id: String = team.own[actor]
		var body: Dictionary = attendance.get(id,{})
		if body.get("actor")!=actor or prior.news.has(id) or persons.has(id): return {"error":"unresolved_person/"+id}
		if body.status=="not_arrived":
			persons[id] = {"present":false,"outcome":"absent","unfit":body.unfit}
			continue
		var seen: bool = body.status!="died_before_arrival"
		var facts := {"alive":body.alive,"takeover":result.takeover,"received":false,"inside":false,
			"mobile":body.get("mobile",false),"limited":body.get("limited",false),"trapped":false,"supported":false}
		var hull := {}
		if body.status in ["present","retired"]:
			var row: Dictionary = sources.row.call(actor,cut)
			if row.get("identity")!=id: return {"error":"mismatched_attendance/"+id}
			var root: String = carriers.hosts.get(row.host,"")
			hull = carriers.roots.get(root,{})
			var pose: Dictionary = hull if root!="" else sources.location.call(actor,cut)
			if pose.is_empty(): return {"error":"unresolved_position/"+id}
			if body.status=="retired":
				if not body.has("departure") or row.get("departure")!=body.departure: return {"error":"missing_departure/"+id}
				if root!="" and (not hull.received or fleet[root].get("departure")!=body.departure): return {"error":"different_vehicle_exit/"+id}
				facts.received = true
			else:
				facts.inside = _inside(rule.zones,pose.point)
			facts.trapped = fleet.get(row.host,{}).get("trapped",false)
			if body.alive and not facts.received:
				var aid: Dictionary = support.call(actor,cut)
				if aid.has("error"): return aid
				facts.trapped = facts.trapped or aid.buried
				facts.supported = hull.get("transport",false) or not aid.carriers.is_empty()
		elif body.alive:
			return {"error":"missing_departure/"+id}
		var resolution := Decision.classify(rule,id,facts)
		if resolution.has("error"): return resolution
		var outcome: String = resolution.outcome
		if outcome=="missing": pending.append(id)
		var unavailable: bool = facts.trapped or not facts.mobile
		persons[id] = {"outcome":outcome,"present":seen,"care_required":facts.trapped,"unfit":unavailable}
		if facts.received: persons[id].departure = body.departure
		if not body.alive: persons[id].death_at = body.death_at
		if seen:
			goods[actor] = {"person":id,"outcome":outcome,"retained":facts.received or hull.get("destination")=="party" or result.takeover}
		public_list[id] = {"outcome":outcome,"basis":resolution.basis}
		evidence[id] = {"conditions":facts,"decision":resolution}
	return {"persons":persons,"pending":pending,"evidence":evidence,"public_list":public_list,"revealed":prior.news,
		"vehicles":vehicles,"hosts":carriers.hosts,"goods":goods}
