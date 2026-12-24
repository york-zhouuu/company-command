extends RefCounted
## U11 and P13 have separate grants. Neither reads the private delivery stream.
const Vault = preload("../runtime/vault.gd")
var windows := {}
var surfaces := {}
var personal := {}
var encounters := {}
var _sightings := {}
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
	_sightings.clear()

func observe(actor: String, decision: Dictionary, now: int) -> void:
	var m: Dictionary = decision.material
	if m.sense=="body" or decision.proof.is_empty(): return
	var evidence: Dictionary = resolve.call(actor,decision.ticket,m,decision.exposed)
	# A merged impression can have a private first sample. Resolve each
	# distinguishable component while this observer's grant is still live.
	for sample in decision.visual:
		var impression := m.duplicate()
		impression.location = sample.place
		_sight(actor,decision,sample.proof[0],resolve.call(actor,sample.ticket,impression,[]))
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
	if m.sense=="light" and m.source=="direct" and decision.related.is_empty() and not features.is_empty():
		_sight(actor,decision,decision.proof[0],evidence)
	if expires<=now: return
	var seen: Dictionary = windows.get_or_add(actor,{})
	if seen.get(id,{}).get("data",{}).get("at",-1)>m.to: return
	seen[id] = {"subject":subject,"data":data,"instant":m.sense!="light" or decision.proof[0]=="pulse","observer":actor,"id":decision.fragment}

# Attention splits all regions on the same edges. A later sighting can
# replace a public window but cannot change what overlapped an earlier flash.
func _sight(actor: String, decision: Dictionary, kind: String, evidence: Dictionary) -> void:
	if evidence.get("subject","")=="" or not evidence.location.has("point"): return
	if kind!="surface" and not (kind=="pulse" and evidence.engaged): return
	var m: Dictionary = decision.material
	var slices: Dictionary = _sightings.get_or_add(actor,{})
	var span: Dictionary = slices.get_or_add([m.from,m.to],{"places":[],"flashes":[]})
	var item := {"subject":evidence.subject,"location":evidence.location}
	if kind=="surface":
		span.places.append(item)
	else:
		item.ref = decision.fragment
		span.flashes.append(item)

func _settle_sightings(actor: String, at: int, span: Dictionary) -> void:
	var matches := []
	var by_subject := {}
	var by_fragment := {}
	for flash in span.flashes:
		var candidates := {}
		for item in span.places:
			var place: Dictionary = item.location
			if place.point.distance_to(flash.location.point)<=place.error+flash.location.error:
				candidates[item.subject] = true
		for subject in candidates:
			by_subject[subject] = by_subject.get(subject,0)+1
		by_fragment[flash.ref] = by_fragment.get(flash.ref,0)+1
		if candidates.size()==1 and candidates.has(flash.subject):
			matches.append(flash)
	for flash in matches:
		if by_subject[flash.subject]==1 and by_fragment[flash.ref]==1:
			encounters[flash.ref] = {"subject":flash.subject,"at":at,"observer":actor}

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
	_sightings.erase(actor)

func end_interval(actor: String, now: int) -> void:
	var seen: Dictionary = windows.get(actor,{})
	var slices: Dictionary = _sightings.get(actor,{})
	for edge in slices:
		_settle_sightings(actor,edge[1],slices[edge])
	_sightings.erase(actor)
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
