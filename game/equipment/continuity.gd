extends RefCounted
## E5 owns the identity of each physical item. A deployment supplies its new
## placement and subscriptions. Only the item carries damage and paid work.
var _opening := {}

func capture() -> Dictionary:
	return _opening.duplicate(true)

func open(_address: Dictionary, storage, rows: Dictionary, content: Dictionary, saved: Dictionary, profiles: Dictionary) -> String:
	var source: Dictionary = storage.equipment.call() if storage.has("equipment") else {"records":{},"start":0}
	if source.has("error"): return source.error
	if not saved.is_empty():
		var previous: Dictionary = saved.owners.get("E5",{}).get("campaign",{})
		if previous.get("version")==1 and not storage.has("equipment"):
			if previous.get("seed")!={} or previous.get("prior")!={} or not rows.is_empty(): return "unproven_equipment_origin"
			_opening = previous.duplicate(true)
			return ""
		if previous.get("version")!=2 or not previous.get("seed") is Dictionary or not previous.get("prior") is Dictionary:
			return "incompatible_origin"
		if storage.has("equipment") and (source.references!=previous.prior or previous.start!=source.start):
			return "different_equipment_origin"
		_opening = previous.duplicate(true)
		rows.clear()
		rows.merge(previous.seed.duplicate(true))
		return ""
	if not content.modules.get("E5",{}).get("additions",[]) is Array: return "invalid_additions"
	var prior := {}
	for id in source.records:
		var row: Dictionary = source.records[id]
		if not rows.has(id): return "incomplete_equipment_tree/"+id
		prior[id] = row.get("revision","")
		if row.status=="unseen":
			if not source.initial and id not in content.modules.E5.get("additions",[]): return "unissued_equipment/"+id
			continue
		if row.status!="found" or row.version!=1: return "equipment_unavailable/"+id
		var spec: Dictionary = rows[id]
		var data: Dictionary = row.data
		var model = spec.get("model")
		if data.get("id")!=id or data.get("model")!=model or row.get("definition",{}).get("data")!=content.equipment.get(model):
			return "incompatible_equipment/"+id
		var restored: Dictionary = data.item.duplicate(true)
		var interval: int = source.start-row.at
		if interval<0 or restored.service.scrap: return "unavailable_original/"+id
		if data.root!=id and (not rows.has(data.root) or not source.records.has(data.root)):
			return "missing_equipment_root/"+id
		if data.root==id: restored.placement = spec.placement.duplicate(true)
		elif restored.placement.host!=spec.placement.get("host"): return "changed_attachment/"+id
		restored.owner = spec.get("owner","")
		var state: Dictionary = restored.service
		preload("defense.gd").end_watches(state,row.definition.data,profiles)
		state.epoch += 1
		state.subscriptions = spec.get("service",{}).get("subscriptions",{}).duplicate(true)
		state.ports = spec.get("service",{}).get("ports",{}).duplicate(true)
		_cool(restored,interval)
		rows[id] = restored
	_opening = {"version":2,"start":source.start,"prior":prior,"seed":rows.duplicate(true)}
	return ""

static func _cool(item: Dictionary, elapsed: int) -> void:
	for limits in [item.service.cooldown,item.service.patch]:
		for key in limits.keys():
			if limits[key]<=elapsed: limits.erase(key)
			else: limits[key] -= elapsed
	for key in item.get("inscriptions",{}).keys():
		var entry = item.inscriptions[key]
		if entry is Dictionary and entry.has("until"):
			entry.until -= elapsed
			if entry.until<=0: item.inscriptions.erase(key)

# Establish actual custody first. A scrapped ancestor separates the intact
# subtree immediately below it without changing who recovered that subtree.
func _tree(id: String, rows: Dictionary, proof: Dictionary) -> Dictionary:
	var top := id
	var root := id
	var split := false
	var seen := {}
	while true:
		if seen.has(top): return {"error":"cyclic_equipment"}
		seen[top] = true
		var host: String = rows[top].placement.get("host","")
		if not rows.has(host):
			var person: Dictionary = proof.goods.get(host,{})
			var vehicle: Dictionary = proof.hosts.get(host,{})
			var keep := false
			var missing := ""
			var links := {}
			if not person.is_empty():
				keep = person.outcome in ["returned","missing"] or person.retained
				if person.outcome=="missing": missing = person.person
				if person.outcome!="dead" and not split: links.people = [person.person]
			elif vehicle.get("retained",false):
				keep = true
				if not split: links.vehicles = [vehicle.id]
			if root!=id: links.equipment = [root]
			if not keep or rows[id].service.scrap:
				var loss := {"cause":"not_recovered"}
				if rows[id].service.scrap: loss.cause = "scrap"
				elif not person.is_empty(): loss = {"cause":"lost_with_person","person":person.person}
				elif not vehicle.is_empty(): loss = {"cause":"lost_with_vehicle","vehicle":vehicle.id}
				return {"root":id,"destination":"ended","loss":loss,"links":{},"held":""}
			return {"root":root,"destination":"party","links":links,"held":missing}
		top = host
		if rows[top].service.scrap or not _opening.prior.has(top): split = true
		elif not split: root = top
	return {"error":"unresolved_original"}

func seal(gear, battle: String, branch: String, proof: Dictionary) -> Dictionary:
	var cut: Dictionary = gear.facts.cursor()
	if proof.get("version")!=2 or proof.battle!=battle or proof.branch!=branch or proof.at!=cut.at or proof.seq!=cut.seq:
		return {"error":"unconfirmed_end"}
	var rows: Dictionary = gear.closing_rows(cut)
	var records := {}
	var definitions := {}
	for id in _opening.prior:
		if not rows.has(id): return {"error":"unresolved_original/"+id}
		var item: Dictionary = rows[id].duplicate(true)
		var fate := _tree(id,rows,proof)
		if fate.has("error"): return fate
		if not _opening.prior.has(fate.root): return {"error":"unregistered_equipment_root/"+id}
		var spec: Dictionary = gear.definition(item.model)
		definitions[id] = {"version":1,"original":item.model,"data":spec}
		_cool(item,cut.at)
		preload("defense.gd").end_watches(item.service,spec,gear.propagation.profiles)
		for key in ["backup","subscriptions","sampled","last_work","falling"]: item.service.erase(key)
		item.service.pressure = {}
		item.service.ports = {}
		item.erase("functions")
		item.erase("owner")
		if fate.root==id: item.erase("placement")
		var data := {"id":id,"model":item.model,"root":fate.root,"item":item}
		if fate.has("loss"): data.loss = fate.loss
		var change := {"op":"write","version":1,"prior":_opening.prior[id],"at":proof.end_us,
			"links":fate.links,"destination":fate.destination,"definition":id,"data":data}
		if fate.held!="": change.held = fate.held
		records[id] = change
	for id in proof.suspended:
		var row: Dictionary = proof.suspended[id]
		var node: String = id
		var visited := {}
		while node!=row.data.root:
			if visited.has(node): return {"error":"cyclic_suspended_tree"}
			visited[node] = true
			node = proof.suspended[node].data.item.get("placement",{}).get("host","")
			var ancestor: Dictionary = proof.suspended.get(node,{})
			if ancestor.get("held")!=row.held or ancestor.data.root!=row.data.root: return {"error":"broken_suspended_tree"}
		if proof.suspended[node].data.item.has("placement"): return {"error":"attached_suspended_root"}
	for id in proof.suspended:
		var old: Dictionary = proof.suspended[id]
		var data: Dictionary = old.data.duplicate(true)
		var returned: bool = proof.revealed[old.held]=="returned"
		if data.id!=id or data.item.service.scrap: return {"error":"invalid_suspended_item"}
		var links := {}
		if returned:
			_cool(data.item,proof.end_us-old.at)
			if data.root!=id: links.equipment = [data.root]
		else:
			data.loss = {"cause":"confirmed_loss","person":old.held}
			data.root = id
			data.item.erase("placement")
		definitions[id] = old.definition
		records[id] = {"op":"write","version":1,"prior":old.revision,"at":proof.end_us,"links":links,
			"destination":"party" if returned else "ended","definition":id,"data":data}
	return {"version":1,"battle":battle,"branch":branch,"at":cut.at,"seq":cut.seq,"added":[],
		"records":records,"definitions":definitions}

# Resolve the actual component chain before rebinding a deployment actor.
# party is also the original format for evacuated riders' belongings.
static func legacy_carriage(items: Dictionary, id: String, proof: Dictionary) -> bool:
	var item: Dictionary = items[id]
	var cursor := id
	var seen := {}
	while items.has(cursor):
		if seen.has(cursor): return false
		seen[cursor] = true
		var part = items[cursor]
		if not part is Dictionary or not part.get("row") is Dictionary or not part.row.get("placement") is Dictionary: return false
		for key in ["root","destination","branch","battle","custodian","bearer"]:
			if part.get(key)!=item.get(key): return false
		var host = part.row.placement.get("host")
		if not host is String: return false
		if cursor!=item.get("root"):
			cursor = host
			continue
		if not item.get("custodian") is String: return false
		if item.destination=="party":
			if not proof.get("withdrawn") is Dictionary or proof.withdrawn.get(host)!=item.custodian: return false
			var riders: Dictionary = proof.get("aboard",{})
			if riders.has(item.custodian):
				var seat: Dictionary = riders[item.custodian]
				var hull = proof.vehicles.get(seat.vehicle)
				return seat.get("actor")==host and hull is Dictionary and hull.get("destination")=="party"
			return not riders.values().any(func(seat): return seat.get("actor")==host)
		if item.has("bearer"):
			var rider = proof.get("aboard",{}).get(item.bearer)
			return rider is Dictionary and rider.get("vehicle")==item.custodian and rider.get("actor")==host
		return proof.get("hosts") is Dictionary and proof.hosts.get(host)==item.custodian
	return false
