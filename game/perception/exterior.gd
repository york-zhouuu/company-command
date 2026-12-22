extends RefCounted
## U11 and P13 have separate grants. Neither reads the private delivery stream.
const Vault = preload("../runtime/vault.gd")
var windows := {}
var surfaces := {}
var personal := {}
var encounters := {}
var _flashes := {}
var rules := {}
var resolve: Callable
var edition = preload("../runtime/edition.gd").new()

func bind(settings: Dictionary, basis: Callable) -> void:
	rules = settings
	resolve = basis

func close() -> void:
	resolve = Callable()
	rules = {}
	windows = {}
	surfaces = {}
	personal = {}
	encounters = {}
	_flashes.clear()

func observe(actor: String, decision: Dictionary, now: int) -> void:
	var m: Dictionary = decision.material
	if m.sense=="body" or decision.proof.is_empty(): return
	var evidence: Dictionary = resolve.call(actor,decision.proof,m,decision.exposed,rules)
	if evidence.is_empty(): return
	var expires: int = m.to+(rules.sound if m.sense=="sound" else rules.observation)
	personal.get_or_add(actor,{})[decision.fragment] = {"location":evidence.location,"until":expires,"sense":m.sense}
	var features := []
	for f in m.features:
		if f.kind in ["sentence","word","instrument","contact_marker","clear_sightlines","finding","sensation","travel","relative_shift"]: continue
		features.append(f)
	var data := {"kind":"observation","sense":m.sense,"features":features,"limits":m.limits,
		"from":m.from,"at":m.to,"available":now,"until":expires,"location":evidence.location}
	var subject: String = evidence.subject
	if not evidence.get("patch",{}).is_empty():
		surfaces.get_or_add(actor,{})[decision.fragment] = {"patch":evidence.patch,"until":expires}
		data.surface = evidence.patch
	var id := JSON.stringify([actor,subject,m.sense,evidence.part]) if subject!="" and m.sense=="light" and decision.proof[0]=="surface" else decision.fragment
	if evidence.get("engaged",false) and m.source=="direct" and not features.is_empty() and not evidence.location.is_empty() and decision.related.is_empty():
		_flashes.get_or_add(actor,[]).append({"subject":subject,"at":m.to,"location":evidence.location,"ref":decision.fragment})
	if not decision.visual.is_empty():
		_joint_sighting(actor,decision,m)
	if expires<=now: return
	var seen: Dictionary = windows.get_or_add(actor,{})
	if seen.get(id,{}).get("data",{}).get("at",-1)>m.to: return
	seen[id] = {"subject":subject,"data":data,"instant":m.sense!="light" or decision.proof[0]=="pulse","observer":actor,"id":decision.fragment}

func _joint_sighting(actor: String, decision: Dictionary, material: Dictionary) -> void:
	var persons := {}
	var discharges := []
	for sample in decision.visual:
		var impression := material.duplicate()
		impression.location = sample.place
		var evidence: Dictionary = resolve.call(actor,sample.proof,impression,[],rules)
		if evidence.is_empty() or not evidence.location.has("point"): continue
		if sample.proof[0]=="surface": persons[evidence.subject] = evidence.location
		elif evidence.engaged: discharges.append(evidence)
	if persons.size()!=1 or discharges.size()!=1: return
	var flash: Dictionary = discharges.front()
	var place: Dictionary = persons.get(flash.subject,{})
	if place.is_empty() or place.point.distance_to(flash.location.point)>place.error+flash.location.error: return
	encounters[decision.fragment] = {"subject":flash.subject,"at":material.to,"observer":actor}

func patch(actor: String, ref: String, now: int) -> Dictionary:
	var basis: Dictionary = personal.get(actor,{}).get(ref,{})
	if basis.is_empty(): return {}
	var grant: Dictionary = surfaces.get(actor,{}).get(ref,{})
	var value := basis.duplicate(true)
	if now<grant.get("until",0): value.surface = grant.patch.duplicate(true)
	return value

func release(actor: String, now: int) -> void:
	personal.erase(actor)
	windows.erase(actor)
	surfaces.erase(actor)

func end_interval(actor: String, now: int) -> void:
	var seen: Dictionary = windows.get(actor,{})
	# Light on an item and an attentive sighting of its operator must agree.
	for flash in _flashes.get(actor,[]):
		for item in seen.values():
			if item.subject!=flash.subject or item.data.sense!="light" or item.data.features.is_empty(): continue
			if item.id==flash.ref or item.data.from>flash.at or flash.at>item.data.at: continue
			var place: Dictionary = item.data.location
			if not place.has("point") or not flash.location.has("point"): continue
			if place.point.distance_to(flash.location.point)>place.error+flash.location.error: continue
			encounters[flash.ref] = {"subject":item.subject,"at":flash.at,"observer":actor}
			break
	_flashes.erase(actor)
	for id in seen.keys():
		var row: Dictionary = seen[id]
		if row.data.until<=now or (not row.instant and row.data.available<now):
			seen.erase(id)
	for ref in surfaces.get(actor,{}).keys():
		if surfaces[actor][ref].until<=now: surfaces[actor].erase(ref)

func publish(grant: Dictionary, links: Dictionary, now: int) -> Dictionary:
	var data := {}
	for actor in links:
		# The commander's own evidence already arrives through P5.
		if actor==grant.get("actor"): continue
		for id in windows.get(actor,{}):
			var row: Dictionary = windows[actor][id]
			if row.data.at>=links[actor].since and row.data.until>now:
				data[id] = row
	edition.publish(grant,data)
	return edition.port()

func engagements(observers: Array) -> Array:
	var items := []
	for item in encounters.values():
		if item.observer in observers: items.append(item.duplicate())
	return items

func capture() -> Dictionary:
	return {"windows":windows,"surfaces":surfaces,"personal":personal,"encounters":encounters,"edition":edition.capture()}

func restore(state: Dictionary) -> bool:
	if state.is_empty(): return true
	if not edition.restore(state.get("edition",{})): return false
	windows = state.windows
	surfaces = state.surfaces
	personal = state.personal
	encounters = state.encounters
	return true
