extends RefCounted
## E5 sizes direct and worn demands on one immutable incident layer.
## A material reserve is shared by item even if the wearer changed.

const Measure = preload("../world/measure.gd")

static func _award(requests: Dictionary, available: float, unit: float, order: Dictionary) -> Dictionary:
	var keys := requests.keys()
	keys.sort_custom(func(a,b):return order[a]<order[b])
	var counts := {}
	var result := {}
	var total := 0.0
	for key in keys:
		var requested: float = requests[key]
		counts[key] = roundi(Measure.transferable(requested,unit)/unit) if unit>0 else requested
		total += counts[key]
	var capacity := float(roundi(Measure.transferable(available,unit)/unit)) if unit>0 else available
	var budget := minf(total,capacity)
	var remaining := budget
	var open := keys.duplicate()
	while not open.is_empty() and remaining>0.0:
		var weight := 0.0
		for key in open: weight += requests[key]
		if weight<=0.0: break
		var capped := []
		for key in open:
			if requests[key]*remaining/weight>=counts[key]: capped.append(key)
		if capped.is_empty():
			for key in open: result[key] = requests[key]*remaining/weight
			break
		for key in capped:
			result[key] = counts[key]
			remaining -= counts[key]
			open.erase(key)
	remaining = budget
	var rank := []
	for key in keys:
		var share: float = result.get(key,0.0)
		var amount := share if unit<=0 else floorf(share)
		result[key] = amount
		remaining -= amount
		if amount<counts[key] and unit>0: rank.append({"id":key,"fraction":share-amount})
	rank.sort_custom(func(a,b):return a.fraction>b.fraction if a.fraction!=b.fraction else order[a.id]<order[b.id])
	for r in rank:
		if remaining<1: break
		result[r.id] += 1
		remaining -= 1
	if unit>0:
		for key in result: result[key] = minf(requests[key],result[key]*unit)
	return result

static func _layer(layers: Dictionary, gear, id: String, item: Dictionary, actor: String) -> Dictionary:
	if item.is_empty() or not item.placement.get("worn",false) or item.placement.get("host")!=actor: return {}
	var rule: Dictionary = gear.definition(item.model).get("protection",{})
	if rule.is_empty() or not item.functions.get(rule.function,false): return {}
	return layers.get_or_add(id,{"id":id,"rule":rule,"direct":{},"body":{}})

static func allocate(gear, notices: Dictionary, cut: Dictionary, bodies: Dictionary, current: Dictionary, versions: Dictionary) -> Dictionary:
	var layers := {}
	var order := {}
	for id in notices:
		for letter in notices[id]:
			if letter.data.type!="impact": continue
			var proof: Dictionary = gear.facts.delivered(letter.id)
			if proof.get("letter")!=letter: return {"error":"missing_device_wave"}
			var item: Dictionary = gear.incident(id,proof.cut,versions)
			if item.is_empty(): return {"error":"missing_incident_item"}
			var layer := _layer(layers,gear,id,item,item.placement.get("host",""))
			if layer.is_empty(): continue
			var prior := {}
			for stamp in letter.data.get("coverage",{}).values():
				if stamp.item==id and stamp.epoch==item.service.epoch and stamp.subject==item.placement.host and stamp.layer==layer.rule.order:
					for zone in stamp.zones: prior[zone] = true
			var reached: Array = letter.data.basis.get("worn",[]).filter(func(zone):return zone in layer.rule.zones)
			if not reached.is_empty() and reached.all(func(zone):return prior.has(zone)): continue
			var token := JSON.stringify([id,letter.data.get("allocation",letter.effect),letter.data.get("share",letter.branch)])
			order[token] = JSON.stringify(["direct",letter.data.get("incident",[letter.from,letter.at,id,letter.data.basis,letter.branch])])
			layer.direct[token] = letter.data.basis.work*layer.rule.fraction
	var answers := {}
	var links := {}
	for actor in bodies:
		for token in bodies[actor]:
			var input: Dictionary = bodies[actor][token]
			var host: Dictionary = gear.facts.read(actor,["members"],input.cut)
			if host.status!="present": return {"error":"missing_wearer_cut"}
			var result := {"used":0.0,"processed":[],"portions":input.portions.duplicate()}
			answers.get_or_add(actor,{})[token] = result
			for id in host.facts.get("members",[]):
				var item: Dictionary = gear.incident(id,input.cut,versions)
				var layer := _layer(layers,gear,id,item,actor)
				if layer.is_empty(): continue
				var excluded := {}
				for proof in input.coverage.values():
					if proof.item!=id or proof.subject!=actor or proof.epoch!=item.service.epoch or proof.layer!=layer.rule.order: continue
					for zone in proof.zones:
						if result.portions.has(zone): excluded[zone] = true
				layer.body[token] = {"result":result,"excluded":excluded,"incident":input.incident,"actor":actor,"epoch":item.service.epoch}
				links.get_or_add(actor,{})[id] = true
	var ordered := layers.values()
	ordered.sort_custom(func(a,b):return a.rule.order<b.rule.order if a.rule.order!=b.rule.order else a.id<b.id)
	var direct := {}
	var ledger := {}
	for layer in ordered:
		if not current.has(layer.id): return {"error":"missing_layer"}
		var item: Dictionary = current[layer.id]
		var all: Dictionary = layer.direct.duplicate()
		var targets := {}
		var stamps := {}
		for token in layer.body:
			var entry: Dictionary = layer.body[token]
			for zone in entry.result.portions:
				if zone not in layer.rule.zones: continue
				if layer.id not in entry.result.processed: entry.result.processed.append(layer.id)
				if entry.excluded.has(zone): continue
				stamps.get_or_add(token,{"item":layer.id,"subject":entry.actor,"layer":layer.rule.order,
					"epoch":entry.epoch,"zones":[],"at":cut.at}).zones.append(zone)
				var name := JSON.stringify([token,zone])
				order[name] = JSON.stringify(["worn",entry.incident,zone])
				all[name] = entry.result.portions[zone]*layer.rule.fraction
				targets[name] = {"result":entry.result,"zone":zone}
		var available := maxf(0.0,layer.rule.capacity-item.service.absorbed)
		var paid := _award(all,available,layer.rule.get("quantum",0.0),order)
		var absorbed := 0.0
		for key in paid:
			if targets.has(key):
				var target: Dictionary = targets[key]
				target.result.used += paid[key]
				target.result.portions[target.zone] -= paid[key]
			else: direct[key] = paid[key]
			absorbed += paid[key]
		item.service.absorbed += absorbed
		ledger[layer.id] = {"used":absorbed,"payments":paid,"processed":stamps}
	# Only actors sharing an actual item belong to the same publication.
	var groups := []
	var owners := {}
	for actor in links:
		var batch := {"actors":{actor:answers[actor]},"items":links[actor].duplicate()}
		for id in links[actor]:
			if not owners.has(id): continue
			var prior: Dictionary = owners[id]
			if is_same(prior,batch): continue
			batch.actors.merge(prior.actors)
			batch.items.merge(prior.items)
			groups.erase(prior)
		for id in batch.items: owners[id] = batch
		groups.append(batch)
	return {"groups":groups,"direct":direct,"ledger":ledger}
