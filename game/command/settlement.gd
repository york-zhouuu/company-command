extends RefCounted
## D4 source for U9. Only X4 at the stopped, settled boundary can ask for
## this decision. A recorded end is not a permission to open a replay.
static func conclude(cut: Dictionary, fleet: Dictionary, actor_row: Callable, locate: Callable, battle: String, branch: String, address: Dictionary, roster: Dictionary, rule: Dictionary, versions: Dictionary) -> Dictionary:
	if battle=="" or branch=="":
		return {"error":"unsettled_battle"}
	var proof := {"version":1,"battle":battle,"branch":branch,"at":cut.at,"seq":cut.seq,
		"versions":versions.duplicate(),"address":address.duplicate(),"withdrawn":{}}
	var zones: Array = rule.get("exits",[])
	proof.vehicles = {}
	proof.hosts = {}
	proof.aboard = {}
	for id in fleet:
		var row: Dictionary = fleet[id]
		if row.kind=="component":
			proof.hosts[id] = row.placement.host
			continue
		proof.hosts[id] = id
		var receipt: Dictionary = row.hull.get("recovery",{})
		var reason: String = receipt.get("completed","")
		var accepted: bool = row.hull.current and reason in ["self","towed","received"] and receipt.get("at",cut.at+1)<=cut.at
		if accepted and reason=="received":
			accepted = receipt.get("recipient","") in receipt.get("team",[]) and receipt.recipient!=receipt.operator
		if accepted and reason=="towed": accepted = receipt.get("attached",false) and fleet.get(receipt.tractor,{}).get("kind")=="vehicle"
		var point: Dictionary = locate.call(id,cut)
		if point.is_empty(): return {"error":"vehicle_position"}
		if accepted: accepted = receipt.get("point")==point.point
		if accepted and reason!="received":
			accepted = receipt.get("point")==point.point and zones.any(func(zone):return zone.has_point(point.point))
		proof.vehicles[id] = {"destination":"party" if accepted else "place","basis":receipt.duplicate(true),"at":cut.at}
	for actor in roster:
		var row: Dictionary = actor_row.call(actor,cut)
		if row.get("identity")!=roster[actor] or not row.get("present",false) or row.injuries.dead:
			continue
		var pose: Dictionary = locate.call(actor,cut)
		if pose.is_empty():
			return {"error":"unresolved_custody"}
		var mount: String = row.get("placement",{}).get("host","")
		if proof.hosts.has(mount):
			proof.aboard[roster[actor]] = {"seat":mount,"vehicle":proof.hosts[mount],"actor":actor,"trapped":fleet[mount].hull.get("trapped",false)}
			if proof.vehicles[proof.hosts[mount]].destination=="party": proof.withdrawn[actor] = roster[actor]
			continue
		# A scenario may end in place or require a physical extraction zone.
		if zones.is_empty() and rule.get("withdraw_present",true):
			proof.withdrawn[actor] = roster[actor]
		for zone in zones:
			if zone.has_point(pose.point):
				proof.withdrawn[actor] = roster[actor]
				break
	return proof
