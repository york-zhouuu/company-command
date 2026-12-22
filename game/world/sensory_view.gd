extends RefCounted
## E2. Only B2 holds this projection. Surface lookups are driven by certified
## G3 hits, never by an entity or part chosen by the consumer.
const Limits = preload("../people/sensory_limits.gd")
const Aids = preload("../equipment/capabilities.gd")
var _world
var _catalog
var _models: Dictionary
var _ambient: Dictionary
var _regions: Array

func _init(world, catalog, models: Dictionary, ambient: Dictionary, regions: Array) -> void:
	_world = world
	_catalog = catalog
	_models = models
	_ambient = ambient
	_regions = regions

func _environment(point: Vector3, cut: Dictionary) -> Dictionary:
	var climate := _ambient.duplicate(true)
	for id in _regions:
		var row: Dictionary = _world.row_at(id, cut)
		if not row.get("present", false):
			continue
		var zone: Dictionary = row.get("environment", {})
		var center: Dictionary = _world.location(id, cut)
		if center.is_empty() or point.distance_to(center.point) > zone.get("radius", -1):
			continue
		climate.brightness *= zone.get("brightness", 1.0)
		climate.noise += zone.get("noise", 0.0)
		climate.extinction += zone.get("extinction", 0.0)
		if zone.has("medium") and row.get("support", {}).get("active", false):
			if absf(point.y - center.point.y) <= zone.get("contact_height", 0):
				climate.media.append(zone.medium)
	return climate

func conditions(actor: String, cut: Dictionary, profile: Dictionary) -> Dictionary:
	if not _world.valid_point(cut):
		return {"status": "obsolete"}
	var row: Dictionary = _world.row_at(actor, cut)
	var frame: Dictionary = _world.location(actor, cut)
	if frame.is_empty() or not row.get("present", false):
		return {"status": "missing_basis" if _world.missing() else "absent"}
	var state := Limits.resolve(row)
	var ambient := _environment(frame.point, cut)
	var host: String = row.placement.get("host", "")
	if not host.is_empty():
		ambient.media.clear()
		var support: Dictionary = _world.row_at(host, cut).get("support", {})
		if support.get("active", false):
			ambient.media.append(support.span)
			var fixed: Dictionary = _world.row_at(host,cut)
			if fixed.get("kind")=="component" and fixed.placement.get("relation")=="component":
				ambient.media.append(fixed.placement.host)
	var gain := {}
	for item in row.get("members", []):
		var aid := Aids.operating(_world.row_at(item, cut), _models)
		for sense in aid:
			gain[sense] = maxf(gain.get(sense, 1.0), aid[sense])
	for sense in gain:
		state.gain[sense] = state.gain.get(sense, 1.0) * gain[sense]
	if _world.missing():
		return {"status": "missing_basis"}
	var active: Dictionary = row.get("attention", {})
	var focus := active.duplicate(true) if active.get("until", 0) > cut.at else {}
	state.load += focus.get("load", 0)
	state.focus = focus
	state.climate = ambient
	state.frame = frame.basis
	state.eye = profile.eyes.get(row.pose)
	state.status = "ok"
	return state

func _surface(entity: String, part: String, at: Dictionary, sense: String, facing: bool) -> Dictionary:
	var geometry: Dictionary = _world.row_at(entity, at).get("geometry", {})
	var exposed: Dictionary = _catalog.surface(geometry, part, sense, facing)
	if facing and exposed.has("features"):
		var frame: Dictionary = _world.location(entity, at)
		for feature in exposed.features:
			if feature.has("center") and not frame.is_empty():
				feature.center = frame.point + frame.basis * feature.center
			if feature.has("normal") and not frame.is_empty():
				feature.normal = frame.basis * feature.normal
	return exposed

func _transmission(ray: Dictionary, cut: Dictionary, sense: String) -> void:
	var scale := 1.0
	for layer in ray.segments:
		var medium := _surface(layer.object, layer.surface, cut, sense, false)
		if medium.is_empty():
			ray.missing_medium = true
			return
		scale *= pow(medium.transmission, maxf(0.001, layer.exit - layer.enter))
	ray.transmission = scale

func decorate(page: Dictionary, sense: String) -> Dictionary:
	if not page.get("status") in ["partial", "complete"]:
		return page
	for part in page.items:
		for sample in part.samples:
			var cut: Dictionary = sample.basis.duplicate()
			cut.at = sample.at
			sample.surface = _surface(part.candidate, part.part, cut, sense, true)
			for ray in sample.rays:
				_transmission(ray, cut, sense)
	for ray in page.get("sources", []):
		_transmission(ray, page.point, sense)
	return {"status": "missing_basis"} if _world.missing() else page
