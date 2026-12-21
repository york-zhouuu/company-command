extends RefCounted
## P8. Campaign keys name originals, not templates or the person carrying
## them. A checkpoint restores its own opening, never today's campaign book.
var _opening := {}

func capture() -> Dictionary:
	return _opening.duplicate(true)

func open(address: Dictionary, storage, rows: Dictionary, content: Dictionary, saved: Dictionary) -> String:
	var places := address.duplicate()
	var people: Dictionary = content.get("modules",{}).get("C2",{})
	if places.is_empty() and people.get("campaign","")!="":
		places = {"id":people.campaign,"location":""}
	var previous: Dictionary = saved.get("owners",{}).get("E5",{}).get("campaign",{})
	if not saved.is_empty():
		if previous.get("address")!=places or previous.get("version")!=1 or not previous.get("seed") is Dictionary or not previous.get("prior") is Dictionary:
			return "incompatible_origin"
		if previous.seed.size()!=previous.prior.size() or not previous.seed.keys().all(func(id):return previous.prior.get(id,-1)>=0):
			return "incompatible_origin"
		_opening = previous.duplicate(true)
		rows.clear()
		rows.merge(previous.seed.duplicate(true))
		return ""
	var book: Dictionary = storage.campaign.call(places.get("id",""))
	if book.has("error"):
		return book.error
	var people_here := {}
	for actor in content.entities.get("C2",{}):
		people_here[content.entities.C2[actor].identity] = actor
	var prior := {}
	var originals: Dictionary = book.get("equipment",{})
	for id in originals:
		var record: Dictionary = originals[id]
		var deployment: Dictionary = rows.get(id,{})
		if not deployment.is_empty() and deployment.model!=record.model:
			return "reused_original/"+id
		rows.erase(id)
		if record.destination=="place":
			if record.location!=places.get("location",""):
				continue
		elif record.destination=="vehicle":
			if not content.entities.get("H3",{}).has(record.custodian): continue
		elif record.destination=="party":
			if not people_here.has(record.custodian):
				continue
		else:
			continue
		if content.get("equipment",{}).get(record.model)!=record.catalog:
			return "missing_equipment_revision/"+id
		var resumed: Dictionary = record.row.duplicate(true)
		if record.destination=="party" and record.root==id:
			resumed.placement.host = people_here[record.custodian]
		resumed.owner = people_here.get(record.get("assigned",""),"")
		var state: Dictionary = resumed.service
		state.epoch += 1
		var interval = content.get("modules",{}).get("E5",{}).get("elapsed",{}).get(id,0)
		if not interval is int or interval<0:
			return "invalid_interval/"+id
		for key in resumed.inscriptions.keys():
			var entry = resumed.inscriptions[key]
			if entry is Dictionary:
				entry.until -= record.at+interval
				if entry.until<=0:
					resumed.inscriptions.erase(key)
		for limits in [state.cooldown,state.patch]:
			for field in limits.keys():
				var remaining: int = limits[field]-record.at-interval
				if remaining<=0:
					limits.erase(field)
				else:
					limits[field] = remaining
		# Only newly assigned subscriptions can start with the next visit.
		state.subscriptions = deployment.get("service",{}).get("subscriptions",{}).duplicate(true)
		rows[id] = resumed
		prior[id] = record.revision
	for id in rows:
		var state: Dictionary = rows[id].get("service",{})
		if prior.has(id):
			for port in state.ports.keys():
				if not rows.has(state.ports[port]):
					state.ports.erase(port)
		else:
			prior[id] = 0
	_opening = {"version":1,"address":places,"prior":prior,"seed":rows.duplicate(true)}
	return ""

func seal(gear, battle: String, branch: String, proof: Dictionary) -> Dictionary:
	var cut: Dictionary = gear.facts.cursor()
	var address: Dictionary = _opening.address
	if proof.get("version")!=1 or proof.get("battle")!=battle or proof.get("branch")!=branch or proof.get("at")!=cut.at or proof.get("seq")!=cut.seq or proof.get("versions",{}).get("E5")!=3:
		return {"error":"unconfirmed_end"}
	if address.get("location","")!="" and proof.address!=address:
		return {"error":"foreign_place"}
	var settlement := {"id":address.get("id",""),"proof":proof.duplicate(true),"items":{}}
	if settlement.id.is_empty():
		return settlement
	var rows: Dictionary = gear.closing_rows(cut)
	for id in _opening.prior:
		if not rows.has(id):
			return {"error":"unresolved_original/"+id}
		var item: Dictionary = rows[id]
		var root: String = id
		var host: String = item.placement.get("host","")
		while rows.has(host):
			root = host
			host = rows[host].placement.get("host","")
		var holder: String = proof.withdrawn.get(host,"")
		var destination := "unresolved"
		if item.service.scrap:
			destination = "retired"
		elif proof.get("hosts",{}).has(host) and not rows[root].service.scrap:
			destination = "vehicle"
			holder = proof.hosts[host]
		elif holder!="" and not rows[root].service.scrap:
			destination = "party"
		elif address.get("location","")!="":
			destination = "place"
			if root!=id and rows[root].service.scrap:
				var dropped: Dictionary = gear.facts.position(id,cut)
				if dropped.status!="ok":
					return {"error":"unresolved_detachment/"+id}
				item.placement = {"point":dropped.pose.point,"basis":dropped.pose.get("basis",Basis.IDENTITY)}
				root = id
				host = ""
			if root==id and host!="":
				var binding: Dictionary = gear.facts.read(host,["kind"],cut).get("facts",{})
				if binding.get("kind") not in ["building","fixture"]:
					var location: Dictionary = gear.facts.position(id,cut)
					if location.status!="ok":
						return {"error":"unresolved_location/"+id}
					item.placement = {"point":location.pose.point,"basis":location.pose.get("basis",Basis.IDENTITY)}
		for key in ["backup","subscriptions","sampled","last_work","pressure","falling"]:
			item.service.erase(key)
		item.erase("functions")
		var owner: Dictionary = gear.facts.read(item.get("owner",""),["identity"],cut).get("facts",{})
		settlement.items[id] = {"version":1,"revision":_opening.prior[id]+1,"battle":battle,"branch":branch,
			"at":cut.at,"model":item.model,"catalog":gear.definition(item.model).duplicate(true),"root":root,
			"location":address.get("location","") if destination=="place" else "","custodian":holder if destination in ["party","vehicle"] else "",
			"assigned":owner.get("identity",""),"destination":destination,"row":item}
	return settlement
