extends RefCounted
## E2. The proposal stays immutable for idempotence. Only the published
## release at the resolved placement confers an entitlement.
static func pose(entities: Dictionary, patch: Dictionary, id: String) -> Transform3D:
	var result := Transform3D.IDENTITY
	while id!="":
		var node: Dictionary = patch.get(id,{}).get("placement",entities[id].placement)
		result = Transform3D(node.get("basis",Basis.IDENTITY),node.point)*result
		id = node.get("host","")
	return result

# Only declared supplements need to look back. The last actual occurrence
# of that earlier step defines the physical operation, including a takeover.
static func earlier(world, source: Dictionary, before: int) -> Dictionary:
	if not source.has("supplements"): return {}
	for seq in range(before-1,0,-1):
		var entry: Dictionary = world.entry(seq)
		if entry.is_empty(): return {"error":"missing_release_history"}
		for event in entry.effects.values():
			for slot in event.get("releases",{}):
				var item: Dictionary = event.releases[slot]
				if item.subject!=source.item or item.method!=source.method or item.ordinal!=source.supplements: continue
				if item.action!=source.action: return {}
				if item.kind!=source.kind or item.unit!=source.unit: return {"error":"incompatible_supplement"}
				return {"source":event.ref.duplicate(),"slot":slot}
	var opening: Dictionary = world.row_at(source.item,{"run":world.run,"seq":1,"at":0})
	var progress: int = opening.get("service",{}).get("repairs",{}).get(source.method,0)
	if progress>source.supplements and progress<=source.ordinal: return {}
	return {"error":"missing_prior_operation"}

static func authorize(staged: Dictionary, entities: Dictionary, at: int, world) -> String:
	for part in staged.intent:
		if part.owner!="E5" or not part.record.has("projectile_output"): continue
		var item: Dictionary = entities[part.subject]
		var source: Dictionary = part.record.projectile_output
		var change: Dictionary = staged.patch.get(part.subject,{})
		if source.epoch!=item.service.epoch or source.model!=item.model or source.version!=item.service.version:
			return "release_version"
		if change.get("placement",item.placement).get("host","")!=source.host or not change.has("service"):
			return "release_attachment"
		if not source.direction.is_normalized() or not source.offset.is_finite(): return "invalid_release_axis"
		if at+source.life<=at: return "invalid_release_window"
		if source.item!=part.subject or source.method!=part.record.method or source.ordinal!=part.record.step: return "unrelated_release"
		if source.has("supplements") or source.has("prior"):
			var previous := earlier(world,source,world.cursor().seq+1)
			if previous.has("error"): return previous.error
			if previous!=source.get("prior",{}): return "unconfirmed_previous_release"
	return ""

static func seal(entry: Dictionary, entities: Dictionary) -> void:
	for effect in entry.effects.values():
		if effect.get("physical",{}).has("stopped"): continue
		var releases := {}
		for index in effect.intent.size():
			var part: Dictionary = effect.intent[index]
			if part.owner!="E5" or not part.record.has("projectile_output"): continue
			var id: String = part.subject
			var source: Dictionary = part.record.projectile_output
			var transform := pose(entities,entry.patch,id)
			var start: Vector3 = transform*source.offset
			var direction: Vector3 = source.direction if source.frame=="world" else transform.basis*source.direction
			var slot := JSON.stringify(["emission",part.key,source.ordinal])
			var token := source.duplicate(true)
			token.incident = [source.item,source.action,source.ordinal,entry.at,source.operation]
			token.merge({"subject":id,"exit":start,"direction":direction.normalized(),
				"at":entry.at,"until":entry.at+source.life,"delegate":"H5"},true)
			releases[slot] = token
			for pulse in entry.pulses:
				if pulse.effect==effect.ref and pulse.branch[-2]==index and pulse.get("anchor")==id:
					pulse.erase("anchor")
					pulse.point = start
		if not releases.is_empty(): effect.releases = releases

var _source: WeakRef

func _init(world) -> void:
	_source = weakref(world)

var _seen := 0

func receive(cut: Dictionary) -> bool:
	var world = _source.get_ref()
	if world==null or not world.running or not world.valid_point(cut) or world.now!=cut.at or cut.seq<_seen: return false
	_seen = cut.seq
	return true

func allocated(cut: Dictionary) -> bool:
	var world = _source.get_ref()
	if world==null or world.cursor()!=cut: return false
	for seq in range(cut.seq,_seen,-1):
		var entry: Dictionary = world.entry(seq)
		if entry.is_empty(): return false
		if entry.at!=cut.at: break
		for effect in entry.effects.values():
			if effect.has("releases"): return false
	return true

func origins(after: int, cut: Dictionary) -> Dictionary:
	var world = _source.get_ref()
	if world==null or not world.running or cut!=world.cursor() or after<0 or after>cut.seq:
		return {"error":"obsolete_release_cursor"}
	var outputs := []
	for seq in range(after+1,cut.seq+1):
		var event: Dictionary = world.entry(seq)
		if event.is_empty(): return {"error":"missing_release_history"}
		for effect in event.effects.values():
			for slot in effect.get("releases",{}):
				var release: Dictionary = effect.releases[slot]
				outputs.append({"source":effect.ref.duplicate(),"slot":slot,"at":event.at,
					"start":release.exit,"direction":release.direction,"ordinal":release.ordinal})
	return {"through":cut.seq,"outputs":outputs}


func resume(through: int) -> bool:
	var world = _source.get_ref()
	if world==null or world.running or through<0 or through>world.cursor().seq: return false
	_seen = through
	return true
