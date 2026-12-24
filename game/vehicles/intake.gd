extends RefCounted
## H3. Only the hull owner interprets the opening, its capacity and the
## local storage unit. Source budgets and other vehicles stay with E2/H5.
const EnvironmentRules = preload("environment.gd")
const Measure = preload("../world/measure.gd")
var _facts
var _models: Dictionary
var _profiles: Dictionary

func install(facts,models: Dictionary,profiles: Dictionary,register: Callable) -> bool:
	_facts = facts
	_models = models
	_profiles = profiles
	return register.call(openings,request,grant)

static func _fits(available: float,step: float) -> bool:
	return available>=step or Measure.units(available,step)==1

static func _free(state: Dictionary,spec: Dictionary,room: String,medium: String) -> float:
	var free: float = spec.reservoirs[medium].rooms[room]
	for k in state.sources:
		var local: Dictionary = state.sources[k]
		var kind: String = local.external if local.has("external") else spec.parts[k].release.type
		if kind==medium: free -= local.rooms.get(room,0.0)
	return maxf(0.0,free)

func _state(root: String,cut: Dictionary) -> Dictionary:
	return _facts.read(root,["hull"],cut).get("facts",{}).get("hull",{})

func openings(cut: Dictionary,contacts: Array) -> Dictionary:
	var routes := {}
	var gates := {}
	var streams := {}
	for row in contacts:
		var state := _state(row.root,cut)
		if state.is_empty(): return {"error":"missing_intake_hull"}
		var spec: Dictionary = _models[state.model]
		var part: Dictionary = spec.parts[row.gate]
		if not EnvironmentRules.connected(state.parts[row.gate],part): continue
		var passage: Dictionary = part.passage
		var room: String = passage.sides.front()
		var types: Dictionary = _profiles[row.profile].intake
		for medium in passage.exterior.media:
			if not types.has(medium): continue
			var intake: Dictionary = types[medium]
			var face: Dictionary = passage.exterior.media[medium]
			var rate: float = row.intensity*face.fraction
			var gate := JSON.stringify([row.root,row.gate,medium])
			var stream := JSON.stringify([row.source,medium])
			var token := JSON.stringify([row.order,row.root,row.gate,medium])
			if routes.has(token): return {"error":"ambiguous_inlet"}
			var reservoir: Dictionary = spec.reservoirs[medium]
			var free := _free(state,spec,room,medium)
			# A full compartment must not bank hypothetical input or
			# reserve a share of an otherwise usable opening.
			if free<=0 or (row.quantum>0 and not _fits(free,row.quantum*intake.ratio)): continue
			var info := {"source":row.source,"stage":row.stage,"root":row.root,"gate":row.gate,
				"room":room,"medium":medium,"basin":JSON.stringify([row.root,room,medium]),
				"ratio":intake.ratio,"quantum":row.quantum,"period":spec.period,
				"storage_step":reservoir.quantum,"free":free,"rate":rate}
			routes[token] = info
			var batch: Dictionary = streams.get_or_add(stream,{"keys":[],"limit":intake.limit})
			batch.keys.append(token)
			var shared: Dictionary = gates.get_or_add(gate,{"keys":[],"limit":face.limit})
			shared.keys.append(token)
	# The source limit is in its own units. All simultaneous contributions
	# through a common face share its limit in the receiving medium's unit.
	for batch in streams.values(): _limit(routes,batch,false)
	for batch in gates.values(): _limit(routes,batch,true)
	# Between whole source units, only continuous routes can fill up
	# the basin. Every finite route already reports its next whole unit.
	var fill := {}
	var ordered := routes.keys()
	ordered.sort()
	for key in ordered:
		var pipe: Dictionary = routes[key]
		if pipe.quantum==0: fill[pipe.basin] = fill.get(pipe.basin,0.0)+pipe.rate*pipe.ratio
	for pipe in routes.values(): pipe.fill = fill.get(pipe.basin,0.0)
	return {"routes":routes}

static func _limit(routes: Dictionary,batch: Dictionary,converted: bool) -> void:
	var total := 0.0
	batch.keys.sort()
	for key in batch.keys:
		var item: Dictionary = routes[key]
		total += item.rate*(item.ratio if converted else 1.0)
	if total>batch.limit:
		for key in batch.keys: routes[key].rate *= batch.limit/total

# One fair capacity calculation per compartment. Remainders compete in
# storage units; the request sent out is always in the original unit.
func request(cut: Dictionary,lines: Dictionary) -> Dictionary:
	var rooms := {}
	var amounts := {}
	var keys := lines.keys()
	keys.sort()
	for key in keys:
		var route: Dictionary = lines[key].route
		var state := _state(route.root,cut)
		if state.is_empty(): return {"error":"lost_admission_target"}
		var free := _free(state,_models[state.model],route.room,route.medium)
		var room: Dictionary = rooms.get_or_add(route.basin,{"available":free,"total":0.0,"keys":[]})
		room.total += lines[key].volume*route.ratio
		room.keys.append(key)
	for room in rooms.values():
		var left: float = room.available
		var factor := 1.0 if room.total<=left else left/room.total
		var ranked := []
		for key in room.keys:
			var line: Dictionary = lines[key]
			var step: float = line.route.quantum
			var exact: float = line.volume*factor
			var amount := exact if step==0 else Measure.transferable(exact,step)
			amounts[key] = amount
			left -= amount*line.route.ratio
			if step>0 and amount<line.volume:
				ranked.append({"key":key,"fraction":(exact-amount)/step})
		ranked.sort_custom(func(a,b):return a.fraction>b.fraction if a.fraction!=b.fraction else a.key<b.key)
		for item in ranked:
			var route: Dictionary = lines[item.key].route
			var extra: float = route.quantum*route.ratio
			if not _fits(left,extra): continue
			amounts[item.key] = minf(amounts[item.key]+route.quantum,lines[item.key].volume)
			left -= extra
	return {"amounts":amounts}

# An intake is a finite stock already in a compartment. It has neither a
# component release valve nor any remaining supply of its own.
func grant(cut: Dictionary,items: Dictionary) -> Dictionary:
	var batches := {}
	for key in items:
		var item: Dictionary = items[key]
		if item.amount<=0: continue
		var route: Dictionary = item.route
		var root: String = route.root
		if not batches.has(root):
			var draft = _facts.begin(JSON.stringify(["admit",cut.seq]),root,"intake",cut)
			var state: Dictionary = draft.read(root,["hull"]).get("hull",{})
			if state.is_empty(): return {"error":"missing_admission_target"}
			batches[root] = {"part":draft,"state":state.duplicate(true)}
		var batch: Dictionary = batches[root]
		var spec: Dictionary = _models[batch.state.model]
		var volume: float = item.amount*route.ratio
		var token := JSON.stringify(["intake",key,item.start,cut.at])
		if spec.parts.has(token) or batch.state.sources.has(token): return {"error":"duplicate_intake_source"}
		batch.state.sources[token] = {"external":route.medium,"remaining":0.0,
			"rooms":{route.room:volume},"since":cut.at,"due":cut.at+spec.period}
		batch.part.record[key] = token
	for batch in batches.values():
		batch.state.next = EnvironmentRules.deadline(batch.state)
		batch.state.revision += 1
		batch.part.set_fact(batch.part.subject,"hull",batch.state)
	return {"parts":batches.values().map(func(batch):return batch.part)}
