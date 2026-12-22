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

# Size competing contacts before publishing any of them. The direct
# contacts draw their proportional share, H4 commits the rest with the body.
func divide(notices: Dictionary, cut: Dictionary, body: Callable) -> Dictionary:
	var by_actor := {}
	for id in notices:
		for letter in notices[id]:
			if letter.data.type!="impact":
				continue
			var basis: Dictionary = gear.facts.delivered(letter.id)
			if basis.is_empty():
				return {"error":"missing_delivery"}
			var item: Dictionary = gear.row(id,basis.cut)
			if item.is_empty() or not item.placement.get("worn",false):
				continue
			var spec: Dictionary = gear.definition(item.model).get("protection",{})
			if spec.is_empty() or not item.functions.get(spec.function,false):
				continue
			var totals: Dictionary = by_actor.get_or_add(item.placement.host,{})
			totals[id] = totals.get(id,0.0)+letter.data.basis.work*spec.fraction
	var direct := {}
	for actor in by_actor:
		var pending: Dictionary = body.call(actor,cut)
		if pending.has("error"):
			return pending
		if not pending.demands.is_empty():
			var split := protect(actor,pending.demands,cut,by_actor[actor])
			if split.has("error"):
				return split
			direct.merge(split.direct)
	return {"direct":direct}

func receive(id: String, item: Dictionary, letters: Array, cut: Dictionary, direct: Dictionary) -> Dictionary:
	var model: Dictionary = gear.definition(item.model)
	var state: Dictionary = item.service
	var report := {"answers":{},"record":{"issues":{}}}
	var contacts := {}
	var requested := {}
	var layer: Dictionary = model.get("protection",{})
	var layer_total := 0.0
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
				if frame.status!="ok":
					return {"error":"device_contact_pose"}
				var transform := Transform3D(frame.pose.get("basis",Basis.IDENTITY),frame.pose.point)
				var relative: Vector3 = transform.affine_inverse()*hit.get("point",frame.pose.point)
				var portions := weights(model,relative)
				if notice.from=="H3" and not hit.get("zones",{}).is_empty() and model.get("parts",{}).has_all(hit.zones.keys()):
					var total := 0.0
					for value in hit.zones.values(): total += value
					if total<=0: return {"error":"invalid_exposure"}
					portions.clear()
					for zone in hit.zones: portions[zone] = hit.zones[zone]/total
				state.pressure[hit.part].weights = portions
			continue
		var position: Dictionary = gear.facts.position(id,evidence.cut)
		if position.status!="ok":
			return {"error":"device_contact_pose"}
		var pose: Dictionary = position.pose
		var original: Dictionary = gear.row(id,evidence.cut)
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
		var local: Vector3 = Transform3D(pose.get("basis",Basis.IDENTITY),pose.point).affine_inverse()*hit.point
		var mapped := weights(model,local)
		if notice.from=="H3" and data.has("zone") and model.get("parts",{}).has(data.zone):
			if not mapped.has(data.zone): return {"error":"coverage_changed"}
			mapped = {data.zone:1.0}
		var demands := {}
		var protected_work := 0.0
		if not layer.is_empty() and original.functions.get(layer.function,false) and original.placement.get("worn",false):
			protected_work = hit.work*layer.fraction
			layer_total += protected_work
		for part in mapped:
			var response: Dictionary = model.parts[part].get("response",{}).get(data.get("kind","impact"),{})
			var work: float = hit.work*mapped[part]
			var demand: float = work*response.get("absorb",1.0)
			requested[part] = requested.get(part,0.0)+demand
			demands[part] = {"need":demand,"scale":response.get("damage",1.0)}
		contacts[key] = {"source":notice,"demands":demands,"original":original,"protection":protected_work}
	var left: float = maxf(0,layer.get("capacity",0)-state.absorbed)
	left = minf(left,direct.get(id,left))
	var fraction := minf(1.0,left/layer_total) if layer_total>0 else 0.0
	var prior: Dictionary = state.damage.duplicate()
	var keys := contacts.keys()
	keys.sort()
	for key in keys:
		var event: Dictionary = contacts[key]
		var data: Dictionary = event.source.data
		var hit: Dictionary = data.basis
		var used: float = event.protection*fraction
		state.absorbed += used
		var body_fraction: float = 1.0-used/hit.work if hit.work>0 else 0.0
		for part in event.demands:
			var demand: Dictionary = event.demands[part]
			var capacity: float = maxf(0,model.parts[part].strength-prior.get(part,0.0))
			var actual: float = demand.need*body_fraction*minf(1.0,capacity/requested[part]) if requested[part]>0 else 0.0
			state.damage[part] = state.damage.get(part,0.0)+actual*demand.scale
			if actual*demand.scale>0:
				state.patch.erase(part)
			used += actual
		var remaining: float = maxf(0,hit.work-used)
		var reply := {"status":"contact","used":used,"remaining":0.0,"stopped":remaining,
			"at":cut.at,"version":event.original.service.revision,"share":data.get("share",event.source.branch),
			"unit":data.get("unit",""),"point":hit.point}
		if hit.get("exit") is Vector3 and remaining>0 and data.has("parent"):
			var slot := key
			var offer := {"delegate":event.source.from,"kind":data.kind,"amount":remaining,"unit":data.unit,"until":data.until,"exit":hit.exit}
			if event.protection>0:
				var worn: Dictionary = event.original
				offer.coverage = {"subject":worn.placement.host,"item":id,"epoch":worn.service.epoch,"layer":layer.order,
					"zones":layer.zones,"at":cut.at,"point":hit.exit,"parent":data.parent,"portion":data.share}
			if event.source.from=="H3": offer.residual = {"key":data.allocation,"share":data.share}
			report.record.issues[slot] = offer
			reply.remaining = remaining
			reply.stopped = 0.0
			reply.exit = hit.exit
			reply.slot = slot
		report.answers[key] = {"owner":event.source.from,"reply":reply}
	return report

# Every contact in this effective instant is collected before any layer
# is consumed. Equal demands see the same fraction of the remaining reserve.
func protect(actor: String, impacts: Dictionary, cut: Dictionary, competing := {}) -> Dictionary:
	var direct := {}
	var layers := {}
	var results := {}
	for key in impacts:
		var input: Dictionary = impacts[key]
		var host: Dictionary = gear.facts.read(actor,["members"],input.cut)
		if host.status!="present":
			return {"error":"wearer_basis"}
		var proof: Dictionary = input.get("coverage",{})
		var verified := proof.is_empty()
		results[key] = {"used":0.0,"processed":[],"portions":input.portions.duplicate()}
		for id in host.facts.get("members",[]):
			var item: Dictionary = gear.row(id,input.cut)
			if item.is_empty() or not item.placement.get("worn",false) or item.placement.get("host")!=actor:
				continue
			var spec: Dictionary = gear.definition(item.model).get("protection",{})
			if spec.is_empty():
				continue
			var prior := []
			if proof.get("item")==id:
				if proof.get("subject")!=actor or proof.get("epoch")!=item.service.epoch or proof.get("layer")!=spec.order or proof.get("zones")!=spec.zones or proof.get("at")!=cut.at or input.point!=proof.get("point"):
					return {"error":"wrong_layer_receipt"}
				prior = proof.zones
				verified = true
				results[key].processed.append(id)
			if item.functions.get(spec.function,false):
				var group: Dictionary = layers.get_or_add(id,{"id":id,"rule":spec,"requests":{}})
				group.requests[key] = prior
		if not verified:
			return {"error":"missing_layer_receipt"}
	var ordered := layers.values()
	ordered.sort_custom(func(a,b):return a.rule.order<b.rule.order if a.rule.order!=b.rule.order else a.id<b.id)
	var ledger := {}
	for layer in ordered:
		var current: Dictionary = gear.row(layer.id,cut)
		if current.is_empty():
			return {"error":"no_layer"}
		var requests := {}
		var total := 0.0
		var keys: Array = layer.requests.keys()
		keys.sort()
		for key in keys:
			var zones: Dictionary = results[key].portions
			for zone in zones:
				if zone in layer.rule.zones and zone not in layer.requests[key]:
					var demand: float = zones[zone]*layer.rule.fraction
					total += demand
					requests.get_or_add(key,{})[zone] = demand
		if total<=0:
			continue
		var outside: float = competing.get(layer.id,0.0)
		var ratio := minf(1.0,maxf(0,layer.rule.capacity-current.service.absorbed)/(total+outside))
		var used: float = total*ratio
		direct[layer.id] = outside*ratio
		for key in requests:
			for zone in requests[key]:
				var amount: float = requests[key][zone]*(used/total)
				results[key].portions[zone] -= amount
				results[key].used += amount
			results[key].processed.append(layer.id)
		if used>0:
			ledger[layer.id] = used
	return {"ledger":ledger,"results":results,"direct":direct}

func apply_layers(draft, ledger: Dictionary, cut: Dictionary) -> void:
	for id in ledger:
		var part = gear.facts.begin(draft.key,id,"worn_response",cut)
		var current: Dictionary = gear.row(id,cut)
		var service: Dictionary = current.service.duplicate(true)
		service.absorbed += ledger[id]
		service.revision += 1
		part.set_fact(id,"service",service)
		part.record = {"absorbed":ledger[id],"wearer":draft.subject,"epoch":service.epoch}
		draft.include(part)
