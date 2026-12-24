extends RefCounted
## R1–R4. Local material response and simultaneous wearable layers.
const Rules = preload("capabilities.gd")
var _owner: WeakRef
var gear:
	get: return _owner.get_ref()
var _receipts := {}

func install(service) -> void:
	_owner = weakref(service)

func receipt(subject: String, allocation: String, share: String, role: String) -> Dictionary:
	var key := JSON.stringify([subject,allocation,share])
	var item: Dictionary = _receipts.get(key,{})
	if gear==null or item.get("owner")!=role:
		return {"status":"unknown"}
	return item.reply.duplicate(true)

func confirm(effect: Dictionary, result: Dictionary) -> void:
	for key in effect.get("answers",{}):
		var entry: Dictionary = effect.answers[key]
		entry.reply.confirmed = result.effect.duplicate()
		_receipts[key] = entry

func capture() -> Dictionary:
	return _receipts.duplicate(true)

func restore(saved: Dictionary) -> bool:
	for reply in saved.values():
		if not reply.get("reply",{}).has("confirmed"):
			return false
	_receipts = saved.duplicate(true)
	return true

static func weights(rule: Dictionary, local: Vector3) -> Dictionary:
	var map := {}
	var total := 0.0
	for zone in rule.get("parts",{}):
		var part: Dictionary = rule.parts[zone]
		if not part.has("region") or part.region.has_point(local):
			map[zone] = part.get("weight",1.0)
			total += map[zone]
	if total>0:
		for zone in map:
			map[zone] /= total
	return map

static func _pressure(state: Dictionary, basis: Dictionary, at: int) -> bool:
	var key: String = basis.part
	var old: Dictionary = state.pressure.get(key,{})
	if basis.change in ["change","end"] and old.get("since")!=basis.from:
		return false
	if basis.change=="end":
		state.pressure.erase(key)
	else:
		state.pressure[key] = {"since":at,"load":basis.load,"medium":basis.get("medium","pressure"),"point":basis.get("point",Vector3.ZERO)}
	return true

static func distribution(model: Dictionary,hit: Dictionary,origin: String,frame: Dictionary) -> Dictionary:
	if frame.status!="ok": return {"error":"device_contact_pose"}
	if origin in ["H3","H5"] and not hit.get("zones",{}).is_empty() and model.get("parts",{}).has_all(hit.zones.keys()):
		var portions := preload("../world/load_sources.gd").fractions(hit.zones)
		if portions.is_empty(): return {"error":"invalid_exposure"}
		return {"weights":portions}
	var transform := Transform3D(frame.pose.get("basis",Basis.IDENTITY),frame.pose.point)
	var relative: Vector3 = transform.affine_inverse()*hit.get("point",frame.pose.point)
	return {"weights":weights(model,relative)}

func receive(id: String, item: Dictionary, letters: Array, cut: Dictionary, direct: Dictionary, versions: Dictionary) -> Dictionary:
	var model: Dictionary = gear.definition(item.model)
	var state: Dictionary = item.service
	var report := {"answers":{},"record":{"issues":{}}}
	var contacts := {}
	var requested := {}
	var layer: Dictionary = model.get("protection",{})
	for notice in letters:
		var evidence: Dictionary = gear.facts.delivered(notice.id)
		if evidence.get("letter")!=notice or notice.at!=cut.at:
			return {"error":"missing_device_contact"}
		var data: Dictionary = notice.data
		var hit: Dictionary = data.get("basis",{})
		if data.type=="pressure":
			if not _pressure(state,hit,cut.at):
				return {"error":"device_pressure_gap"}
			if hit.change!="end":
				var frame: Dictionary = gear.facts.position(id,evidence.cut)
				var measure := distribution(model,hit,notice.from,frame)
				if measure.has("error"): return measure
				state.pressure[hit.part].weights = measure.weights
			continue
		var position: Dictionary = gear.facts.position(id,evidence.cut)
		if position.status!="ok":
			return {"error":"device_contact_pose"}
		var pose: Dictionary = position.pose
		var original: Dictionary = gear.incident(id,evidence.cut,versions)
		if original.is_empty(): return {"error":"missing_incident_equipment"}
		if data.type in ["mount_lost","lost_support","support_failed","acquisition_lost"]:
			if original.service.epoch==state.epoch and original.placement.get("host")==item.placement.get("host"):
				item.placement = {"point":pose.point,"basis":pose.get("basis",Basis.IDENTITY)}
				if item.get("geometry",{}).get("physical",false):
					state.falling = notice.effect
			continue
		if data.type!="impact" or hit.has("processed") or hit.get("work",-1)<0 or not hit.get("point") is Vector3:
			return {"error":"invalid_device_contact"}
		if notice.from=="E3":
			state.erase("falling")
		var key := JSON.stringify([id,data.get("allocation",notice.effect),data.get("share",notice.branch)])
		if contacts.has(key) or _receipts.has(key):
			return {"error":"conflicting_contact"}
		var frame: Transform3D = hit.frame if notice.from=="H5" else Transform3D(pose.get("basis",Basis.IDENTITY),pose.point)
		var local: Vector3 = frame.affine_inverse()*hit.point
		var mapped := weights(model,local)
		if notice.from in ["H3","H5"] and data.has("zone") and model.get("parts",{}).has(data.zone):
			mapped = {data.zone:1.0}
		var demands := {}
		var protected_work := 0.0
		if not layer.is_empty() and original.functions.get(layer.function,false) and original.placement.get("worn",false):
			protected_work = hit.work*layer.fraction if direct.has(key) else 0.0
		for part in mapped:
			var response: Dictionary = model.parts[part].get("response",{}).get(data.get("kind","impact"),{})
			var work: float = maxf(0.0,hit.work-direct.get(key,0.0))*mapped[part]
			var demand: float = work*response.get("absorb",1.0)
			requested[part] = requested.get(part,0.0)+demand
			demands[part] = {"need":demand,"scale":response.get("damage",1.0)}
		contacts[key] = {"source":notice,"demands":demands,"original":original,"protection":protected_work}
	var prior: Dictionary = state.damage.duplicate()
	var keys := contacts.keys()
	keys.sort()
	for key in keys:
		var event: Dictionary = contacts[key]
		var data: Dictionary = event.source.data
		var hit: Dictionary = data.basis
		var used: float = direct.get(key,0.0)
		for part in event.demands:
			var demand: Dictionary = event.demands[part]
			var capacity: float = maxf(0,model.parts[part].strength-prior.get(part,0.0))
			var actual: float = demand.need*minf(1.0,capacity/requested[part]) if requested[part]>0 else 0.0
			state.damage[part] = state.damage.get(part,0.0)+actual*demand.scale
			if actual*demand.scale>0:
				state.patch.erase(part)
			used += actual
		var remaining: float = maxf(0,hit.work-used)
		var reply := {"status":"contact","used":used,"remaining":0.0,"stopped":remaining,
			"at":cut.at,"version":event.original.service.revision,"share":data.get("share",event.source.branch),
			"unit":data.get("unit",""),"point":hit.point}
		if hit.get("exit") is Vector3 and remaining>0 and data.has("parent"):
			var transmitted := preload("../world/measure.gd").transferable(remaining,data.quantum) if event.source.from=="H5" else remaining
			if transmitted<=0:
				report.answers[key] = {"owner":event.source.from,"reply":reply}
				continue
			var slot := key
			var offer := {"delegate":event.source.from,"kind":data.kind,"amount":transmitted,"unit":data.unit,"until":data.until,"exit":hit.exit}
			if event.protection>0 and event.source.from=="H5":
				var worn: Dictionary = event.original
				offer.coverage = {"subject":worn.placement.host,"item":id,"epoch":worn.service.epoch,"layer":layer.order,
					"zones":hit.worn.filter(func(zone):return zone in layer.zones),"at":cut.at,"point":hit.exit,
					"face":hit.face,"parent":data.parent,"portion":data.share}
			if event.source.from in ["H3","H5"]: offer.residual = {"key":data.allocation,"share":data.share}
			report.record.issues[slot] = offer
			reply.remaining = transmitted
			reply.stopped = remaining-transmitted
			reply.exit = hit.exit
			reply.slot = slot
		report.answers[key] = {"owner":event.source.from,"reply":reply}
	return report

