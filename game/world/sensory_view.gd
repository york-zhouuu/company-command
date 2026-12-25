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

var _roster = preload("../people/attendance.gd").new()
var _parts: Callable

func install(world, content: Dictionary, parts: Callable) -> String:
	_world = world
	_parts = parts
	var modules: Dictionary = content.get("modules",{})
	_catalog = preload("../resources/sensory_catalog.gd").new()
	var issue: String = _catalog.load_content(modules.get("G6",{}).get("sensory",{}))
	if issue!="": return "G6/"+issue
	issue = _roster.configure(modules.get("C2",{}))
	if issue!="": return "C2/"+issue
	_models = content.get("equipment",{})
	_ambient = modules.get("E1",{}).get("ambient",{}).duplicate(true)
	_ambient.media = []
	_regions = content.entities.get("E1",{}).keys()
	return ""

func close() -> void:
	_world = null
	_parts = Callable()

func _materials(row: Dictionary) -> String:
	if _catalog.revision.is_empty() or not row.get("present",false) or not row.has("geometry"): return ""
	var result: Dictionary = _parts.call(row.geometry,row.get("pose",""))
	if result.status!="ok": return "G6/"+result.status
	for shape in result.parts:
		for sense in ["light","sound","vibration"]:
			if sense in shape.uses and _catalog.surface(row.geometry,shape.id,sense,false).is_empty():
				return "G6/missing_medium/"+row.geometry.get("id","inline")+"/"+shape.id
	return ""

# Empty steps certify coverage too. Never expose the changed object list.
func changes(after: int, head: Dictionary) -> Dictionary:
	if _world==null or not _world.valid_point(head) or after<0 or after>head.seq: return {"error":"E2/obsolete"}
	var steps := []
	for seq in range(after+1,head.seq+1):
		var event: Dictionary = _world.entry(seq)
		if not event.has("patch"): return {"error":"E2/missing_basis"}
		var step := {"at":event.at,"seq":seq,"people":{}}
		var cut := {"at":event.at,"seq":seq,"run":head.run}
		for id in event.patch:
			var row: Dictionary = _world.row_at(id,cut)
			if row.is_empty(): return {"error":"E2/missing_basis"}
			var delta: Dictionary = event.patch[id]
			if delta.has("geometry") or delta.has("pose") or delta.has("present"):
				var error := _materials(row)
				if error!="": return {"error":error}
			if row.get("kind")!="person": continue
			if not row.present or Limits.resolve(row).dead:
				step.people[id] = {}
				continue
			var key: String = _roster.profile_for(row)
			for field in ["brightness","noise","extinction"]:
				var value = _ambient.get(field)
				if not (value is float or value is int) or value<0 or not is_finite(value): return {"error":"E1/ambient/"+field}
			step.people[id] = {"identity":row.identity,"pose":row.pose,"key":key,
				"profile":_catalog.profile(key),"revision":_catalog.revision}
		steps.append(step)
	if _world.missing(): return {"error":"E2/missing_basis"}
	return {"steps":steps}

func windows(start: Dictionary, end: Dictionary) -> Array:
	if _world==null or not _world.interval(start,end): return []
	var spans := []
	var left := start
	for seq in range(start.seq+1,end.seq+1):
		var event: Dictionary = _world.entry(seq)
		if event.is_empty() or event.at<left.at or event.at>end.at: return []
		var next := {"run":end.run,"at":event.at,"seq":seq}
		spans.append([left,next])
		left = next
	spans.append([left,end])
	return [] if _world.missing() else spans

func profile(actor: String,cut: Dictionary) -> Dictionary:
	if _world==null or not _world.valid_point(cut): return {}
	return _catalog.profile(_roster.profile_for(_world.row_at(actor,cut)))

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

# Crossing a fixed zone belongs to continuous motion. Compare environmental
# revisions at the same listener position so paging cannot create an onset.
func climate_changed(actor: String, a: Dictionary, b: Dictionary) -> bool:
	var here: Dictionary = _world.location(actor,b)
	if here.is_empty(): return true
	var host: String = _world.row_at(actor,b).placement.get("host","")
	if host!=_world.row_at(actor,a).placement.get("host",""): return true
	if not host.is_empty() and _world.row_at(host,a).get("support")!=_world.row_at(host,b).get("support"): return true
	for id in _regions:
		var before: Dictionary = _world.row_at(id,a)
		var after: Dictionary = _world.row_at(id,b)
		for field in ["environment","support","present"]:
			if before.get(field)!=after.get(field):
				return _environment(here.point,a)!=_environment(here.point,b)
	return false

func conditions(actor: String, cut: Dictionary) -> Dictionary:
	if _world==null or not _world.valid_point(cut): return {"status":"obsolete"}
	return _conditions(actor,cut,_world.location(actor,cut))

func _conditions(actor: String,cut: Dictionary,frame: Dictionary) -> Dictionary:
	if _world==null or not _world.valid_point(cut):
		return {"status": "obsolete"}
	var row: Dictionary = _world.row_at(actor, cut)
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
	var personal := profile(actor,cut)
	if personal.is_empty() or not personal.eyes.has(row.pose): return {"status":"missing_basis"}
	state.eye = personal.eyes[row.pose]
	state.status = "ok"
	return state

func _surface(entity: String, part: String, at: Dictionary, sense: String, facing: bool) -> Dictionary:
	var geometry: Dictionary = _world.row_at(entity, at).get("geometry", {})
	return _catalog.surface(geometry,part,sense,facing)

const Measure = preload("../perception/sensitivity.gd")

func _transmission(ray: Dictionary,cut: Dictionary,sense: String,origin: Vector3,target: Vector3) -> Dictionary:
	var scale := 1.0
	for layer in ray.segments:
		var medium := _surface(layer.object,layer.surface,cut,sense,false)
		if medium.is_empty(): return {"error":"missing_medium"}
		scale *= pow(medium.transmission,maxf(0.001,layer.exit-layer.enter))
	if sense=="light":
		var field: Dictionary = ray.optical if ray.has("optical") else _world.fields.optics(cut,origin,target)
		if field.has("error"): return {"error":"missing_field_basis"}
		scale *= field.transmission
	return {"scale":scale}

# Combine overlapping bands before applying any perceptual threshold.
# Split only at physical boundaries so a wall clips the far side, not
# the part of the foreground on this side of the wall.
func _contrast(ray: Dictionary, cut: Dictionary, state: Dictionary, profile: Dictionary) -> Dictionary:
	var changes := {}
	for band in ray.bands:
		if band.density<=0: continue
		changes[band.enter] = changes.get(band.enter,0.0)+band.density
		changes[band.exit] = changes.get(band.exit,0.0)-band.density
	if changes.is_empty(): return {}
	var stop := INF
	for segment in ray.segments:
		var material := _surface(segment.object,segment.surface,cut,"light",false)
		if material.is_empty(): return {"error":"missing_medium"}
		if material.transmission==0:
			stop = segment.enter
			break
		var attenuation := -log(float(material.transmission))
		for point in [segment.enter,segment.exit]:
			if not changes.has(point): changes[point] = 0.0
		segment.attenuation = attenuation
	var edges := changes.keys()
	edges.sort()
	var density := 0.0
	var through := 1.0
	var near := INF
	var far := 0.0
	var level := 0.0
	for i in range(edges.size()-1):
		var left: float = edges[i]
		if left>=stop: break
		var right := minf(edges[i+1],stop)
		density += changes[left]
		var attenuation := 0.0
		for segment in ray.segments:
			if segment.enter<=left and segment.exit>left: attenuation += segment.attenuation
		var light := Measure.reflected(profile,state.climate,through,left)
		var incoming := Measure.strength(profile,state,"light",light)
		if incoming<1: break
		var rate: float = density+attenuation+state.climate.extinction
		if density>0.0 and rate>0:
			var length := right-left
			level += light*(1.0-exp(-rate*length))*density/rate
			near = minf(near,left)
			far = left+minf(length,log(incoming)/rate)
		through *= exp(-(density+attenuation)*(right-left))
	if Measure.strength(profile,state,"light",level)<1: return {}
	return {"near":near,"far":far,"level":level}

# Only the measurable foreground reaches the listener. A surface behind
# a band may be completely dark. Its identity never labels the medium.
func foreground(batch: Dictionary, sample: Dictionary) -> Dictionary:
	var cut: Dictionary = sample.basis.duplicate()
	cut.at = sample.at
	var frame := {"point":sample.observer.origin,"basis":sample.observer.basis}
	var state := _conditions(batch.actor,cut,frame)
	if state.status!="ok": return {"error":"missing_observer_basis"}
	var patches := {}
	if not state.awake: return {"patches":patches}
	var profile: Dictionary = batch.profile
	var inverse: Basis = frame.basis.inverse()
	var eye: Vector3 = inverse*(sample.origin-frame.point)
	for ray in sample.rays:
		var facing: Vector3 = inverse*ray.direction
		var direction := facing.snapped(Vector3.ONE*profile.channels.light.resolution)
		var contact := _contrast(ray,cut,state,profile)
		if contact.has("error"): return contact
		if contact.is_empty(): continue
		var strength := Measure.strength(profile,state,"light",contact.level)
		var location := Measure.location(profile,"light",strength,facing*contact.near,eye)
		var step: float = location.get("error",profile.precision)
		var bounds := [snappedf(contact.near,step),snappedf(contact.far,step)]
		if not patches.has(direction) or bounds[0]<patches[direction].bounds[0]:
			patches[direction] = {"medium":true,"basis":cut,"at":cut.at,"enter":sample.enter,
				"origin":eye,"direction":direction,"bounds":bounds,"level":contact.level}
	return {"patches":patches}

# Location tickets retain original world points only inside the window.
# The observer sees the very same samples and feature axes in body space.
func visual(batch: Dictionary,part: Dictionary,sample: Dictionary) -> Dictionary:
	var cut: Dictionary = sample.basis.duplicate()
	cut.at = sample.at
	var frame := {"point":sample.observer.origin,"basis":sample.observer.basis}
	var state := _conditions(batch.actor,cut,frame)
	if state.status!="ok": return {"error":"missing_observer_basis"}
	var inverse: Basis = frame.basis.inverse()
	var origin: Vector3 = inverse*(sample.origin-frame.point)
	var material := _surface(part.candidate,part.part,cut,"light",true)
	if material.is_empty(): return {"error":"missing_surface"}
	for feature in material.features:
		if feature.has("area") and feature.kind=="control":
			feature.local = sample.target_frame.affine_inverse()*Transform3D(frame.basis,frame.point)
		if feature.has("center"): feature.center = inverse*(sample.target_frame*feature.center-frame.point)
		if feature.has("normal"): feature.normal = inverse*sample.target_frame.basis*feature.normal
	var rays := []
	var points := {}
	var location := {}
	var highest := 0.0
	for ray in sample.rays:
		var medium := _transmission(ray,cut,"light",sample.origin,ray.position)
		if medium.has("error"): return medium
		var local: Vector3 = inverse*(ray.position-frame.point)
		var delta := local-origin
		var level := Measure.reflected(batch.profile,state.climate,medium.scale,delta.length())
		var strength := Measure.strength(batch.profile,state,"light",level)
		if strength>=1 and state.awake:
			points[local] = ray.position
			if strength>highest:
				highest = strength
				location = Measure.location(batch.profile,"light",strength,delta,origin)
			rays.append({"position":local,"normal":inverse*ray.normal,"transmission":medium.scale})
	if rays.is_empty():
		return {"basis":cut,"at":sample.at,"obscured":true}
	var ticket := RefCounted.new()
	batch.samples[ticket] = {"basis":cut.duplicate(),"frame":frame,"sense":"light","subject":part.candidate,"part":part.part,
		"points":points,"location":location}
	return {"ticket":ticket,"basis":cut,"at":sample.at,"enter":sample.enter,"contact":sample.contact,
		"origin":origin,"surface":material,"rays":rays,"climate":state.climate}

func signal_sample(batch: Dictionary,ref: Array,cut: Dictionary,ray: Dictionary) -> Dictionary:
	var pulse: Dictionary = _world.entry(ref[0]).pulses[ref[1]]
	var frame: Dictionary = _world.location(batch.actor,cut)
	var state := conditions(batch.actor,cut)
	if frame.is_empty() or state.status!="ok": return {"error":"missing_observer_basis"}
	var target: Vector3 = ray.origin+ray.delta
	var medium := _transmission(ray,cut,pulse.kind,ray.origin,target)
	if medium.has("error"): return medium
	var motion: bool = pulse.has("motion") or pulse.has("collision")
	var displacement: Vector3 = ray.delta
	if not motion:
		# Round the original source before subtracting the listener origin.
		displacement = pulse.point.snapped(Vector3.ONE*batch.profile.precision)-ray.origin
	var delta: Vector3 = frame.basis.inverse()*displacement
	var offset: Vector3 = state.eye if pulse.kind=="light" else Vector3.ZERO
	var level := Measure.signal_level(pulse.kind,pulse.data.get("intensity",pulse.data.get("force",0)),medium.scale,delta.length(),state.climate)
	var strength := Measure.strength(batch.profile,state,pulse.kind,level)
	if strength<1 or not state.awake: return {"below_threshold":true}
	var ticket := RefCounted.new()
	batch.samples[ticket] = {"basis":cut.duplicate(),"frame":frame,"sense":pulse.kind,"ref":ref.duplicate(),"points":{},
		"location":Measure.location(batch.profile,pulse.kind,strength,delta,offset)}
	return {"ticket":ticket,"delta":delta,"transmission":medium.scale}

func _jump(id: String,a: Dictionary,b: Dictionary) -> bool:
	for seq in _world.changes(id,a.seq,b.seq):
		var event: Dictionary = _world.entry(seq)
		var fields: Dictionary = event.patch.get(id,{})
		if fields.has("geometry") or fields.has("pose") or fields.has("present"): return true
		if fields.has("placement") and not event.get("paths",{}).has(id): return true
	return false

func changed(actor: String,a: Dictionary,b: Dictionary,paths: Array,sense: String) -> Dictionary:
	var first := conditions(actor,a)
	var last := conditions(actor,b)
	if first.status!="ok" or last.status!="ok": return {"error":"missing_observer_basis"}
	var split := _jump(actor,a,b)
	if first.climate!=last.climate and climate_changed(actor,a,b): split = true
	for ray in paths:
		for layer in ray.segments:
			if _jump(layer.object,a,b): split = true
		if sense=="light":
			var field: Dictionary = _world.fields.changed(a,b,ray.origin,ray.origin+ray.delta)
			if field.has("error"): return {"error":"missing_field_basis"}
			if field.changed: split = true
	return {"error":"missing_basis"} if _world.missing() else {"changed":split}
