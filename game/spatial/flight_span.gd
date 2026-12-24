extends RefCounted
## One provisional window. G3 keeps actual geometry and the motion revisions.
## The emitter receives only a reference and an upper bound. Only E2 can
## present accepted paths to resolve that reference.
const Crossing = preload("flight_crossing.gd")
const SignalPath = preload("signal_path.gd")
const Space = preload("index.gd")
const Geometry = preload("geometry.gd")
var _query
var _zones
var _motion: Callable
var _basis: Callable
var _rules := {}
var _vehicles := {}
var _bounds := {}
var _models: Dictionary
var _serial := 0
var _sweep := {}
var _window := {}

func install(query, zones, movement: Callable, basis: Callable, content: Dictionary, vehicles: Dictionary) -> void:
	_models = vehicles
	for model in vehicles: _bounds[model] = vehicles[model].bounds
	_query = query
	_zones = zones
	_motion = movement
	_basis = basis
	_rules = content.profiles

# H2 reports a normalized depth on the measured segment. On accelerated
# paths the chord must be corrected back to the original world trajectory.
static func spent_point(segment: Dictionary, depth: float) -> Vector3:
	return segment.center.lerp(segment.end,depth)-segment.arc*depth*(1.0-depth)

func _scene(cut: Dictionary, through: int, environment: Dictionary) -> Dictionary:
	if through<cut.at or _query.synchronize()!="": return {"error":"missing_flight_cut"}
	if environment.has("error"): return environment
	if environment.at<through: return {"edge":environment.at}
	var motion: Dictionary = {"work":{},"cut":cut,"paths":{}} if through==cut.at else _motion.call(cut,through,false)
	if motion.has("error"): return motion
	var view = _query.context().timeline.current
	if view.point!=cut or motion.cut!=cut: return {"error":"stale_motion"}
	var paths: Dictionary = motion.paths.duplicate(true)
	for id in environment.paths:
		if paths.has(id): return {"error":"competing_flight_motion"}
		paths[id] = environment.paths[id]
	var edge := through
	for samples in paths.values():
		for sample in samples:
			if sample.at>cut.at:
				edge = mini(edge,sample.at)
				break
	if edge<through: return {"edge":edge}
	return {"view":view,"paths":paths,"work":motion.work}

# A field query never mutates the outstanding flight ticket or predictive
# window. E2 supplies only the physical cut, without the observer roster.
func field_exposure(cut: Dictionary,through: int,environment: Dictionary,fields: Dictionary) -> Dictionary:
	var frame := _scene(cut,through,environment)
	if not frame.has("view"): return frame
	var survey = preload("field_survey.gd").new()
	var issue: String = survey.open(frame.view,_zones,_models,environment,frame.paths,through)
	if issue!="": return {"error":issue}
	var result: Dictionary = survey.survey(fields,environment)
	if through>cut.at and result.get("edge")==through:
		result.confirm = preload("field_survey.gd").confirm.bind(frame.paths,cut.at,through)
	return result

func certify(cut: Dictionary, through: int, spans: Dictionary) -> Dictionary:
	_window.clear()
	if _sweep.get("until")!=cut.at: _sweep.clear()
	var environment: Dictionary = _basis.call(cut,through)
	var frame := _scene(cut,through,environment)
	if not frame.has("view"): return frame
	var view = frame.view
	var paths: Dictionary = frame.paths
	_vehicles = environment.vehicles
	var domains := _domains(view,environment.entities,cut,{})
	if domains.has("error"): return domains
	_serial += 1
	_window = {"id":[cut.run,cut.seq,cut.at,through,_serial],"cut":cut.duplicate(),"through":through,
		"view":view,"domains":domains,"paths":paths,"work":frame.work,"structure":environment.revision,"listeners":environment.listeners,
		"spans":spans.duplicate(true)}
	var elapsed := float(through-cut.at)*0.000001
	if elapsed==0 and not _sweep.is_empty(): elapsed = float(_sweep.proof[3]-_sweep.proof[2])*0.000001
	_window.elapsed = elapsed
	_window.pairs = Crossing.pairs(spans,_rules,elapsed)
	if through>cut.at and not _window.pairs.is_empty():
		var meet: int = cut.at+maxi(1,ceili(_window.pairs.front().seconds*1000000.0))
		if meet<through: return {"edge":meet}
	var bound := _measure(paths,true)
	if bound.has("error"): return bound
	if bound.edge<through: return {"edge":bound.edge}
	if through>cut.at:
		var first := _exposure_edge(paths,through,true)
		if first<through: return {"edge":first}
	var planned := _measure(paths,false)
	if planned.has("error"): return planned
	_window.planned = planned.hits
	return {"edge":bound.edge,"id":_window.id.duplicate(),"planned":planned.hits.duplicate(true)}

func _exposure_edge(paths: Dictionary, through: int, possible: bool) -> int:
	var listeners: Dictionary = _window.listeners
	var edge := through
	for track in _window.spans.values():
		if track.signals.is_empty(): continue
		var curve := SignalPath.measured(track,_window.cut,{})
		for id in listeners:
			var links: Array = _window.view.chain(id,paths,_window.cut.at,through)
			if links.is_empty(): continue
			for kind in track.signals:
				if not listeners[id].has(kind): continue
				var reach := minf(listeners[id][kind],track.signals[kind].radius)
				var observer := links
				if kind=="light":
					var eyes: Dictionary = listeners[id].eyes
					var pose = _window.view.rows[id].get("pose")
					if not eyes.has(pose): continue
					var eye := Transform3D(Basis.IDENTITY,eyes[pose])
					observer = links+[[eye,eye]]
				edge = mini(edge,SignalPath.edge(curve,observer,through,reach,possible))
	return edge

func _domains(view, selected: Dictionary, cut: Dictionary, patch: Dictionary) -> Dictionary:
	var domains := {}
	for id in selected:
		var row: Dictionary = patch.get(id,view.rows.get(id,{}))
		if not row.get("present",true): continue
		if not row.has("geometry") or not row.has("kind"): return {"error":"missing_flight_geometry/"+id}
		var kind: String = row.kind
		if kind!=selected[id]: return {"error":"changed_contact_class"}
		var domain := {"kind":kind,"epoch":-1}
		if kind=="vehicle":
			var model: String = _vehicles.get(id,"")
			if not _bounds.has(model): return {"error":"missing_cabin/"+id}
			domain.boxes = {"cabin":_bounds[model]}
		elif kind in ["person","device","component"]:
			var boxes = _zones.regions(id,row,cut,domain)
			if boxes==null: return {"error":"missing_contact_coverage/"+id}
			if boxes.is_empty(): continue
			domain.boxes = boxes
			if kind=="device" and row.placement.get("worn",false): domain.wearer = row.placement.host
		elif not row.geometry.get("physical",false):
			continue
		domains[id] = domain
	return domains

func resolve(proof: Array, cut: Dictionary, reached: Dictionary) -> Dictionary:
	if _window.get("id")!=proof or cut.run!=proof[0] or cut.seq!=proof[1] or cut.at!=proof[3]:
		return {"error":"expired_span"}
	var paths: Dictionary = reached.get("paths",{})
	for id in paths:
		if not _window.paths.has(id): return {"error":"unplanned_motion/"+id}
	if cut.at>_window.cut.at and _exposure_edge(paths,cut.at,false)<cut.at: return {"error":"earlier_signal"}
	var final := _measure(paths,false)
	if final.has("error"): return final
	if final.edge<cut.at: return {"error":"earlier_contact"}
	var patch := {}
	var view = _window.view
	for id in reached.get("final",{}):
		var row: Dictionary = view.rows.get(id,{}).duplicate()
		row.merge(reached.final[id],true)
		patch[id] = row
	if not patch.is_empty():
		var affected: Dictionary = view.subtree(patch.keys())
		var targets := {}
		for id in affected:
			var row: Dictionary = patch.get(id,view.rows.get(id,{}))
			if row.has("geometry") and row.has("placement"): targets[id] = row.kind
		var domains := _domains(view,targets,_window.cut,patch)
		if domains.has("error"): return domains
		var end := _measure({},false,patch,domains,final.hits)
		if end.has("error"): return end
		for key in end.hits:
			var past: Dictionary = final.hits.get(key,{})
			if not past.is_empty() and not past.leaving: continue
			var contact: Dictionary = end.hits[key]
			contact.departing = past.get("departing",[]).duplicate()
			final.hits[key] = contact
	if _window.spans.values().any(func(track):return track.tail and track.history.finish==1.0):
		var landed := _measure({},false,{},_window.domains,final.hits,true)
		if landed.has("error"): return landed
		for key in landed.hits:
			var before: Dictionary = final.hits.get(key,{})
			if not before.is_empty() and not before.leaving: continue
			landed.hits[key].departing = before.get("departing",[]).duplicate()
			final.hits[key] = landed.hits[key]
	# Keep the verified interval private to G3 while a later material
	# layer can still consume a fraction of the same tick.
	if proof[3]>proof[2]:
		for hit in final.hits.values():
			if hit.get("regions",{}).values().any(func(face):return face.get("material",{}).has("tail") or face.has("tail")):
				_sweep = {"until":proof[3],"proof":proof.duplicate(),"frames":{},"domains":_window.domains.duplicate(true)}
				for id in _window.domains:
					_sweep.frames[id] = view.chain(id,paths,proof[2],proof[3])
				break
	var crossings := _next_layer(final.hits)
	return {"id":proof.duplicate(),"hits":final.hits,"crossings":crossings,"planned":_window.planned,"from":_window.cut,"tracks":_window.spans.duplicate(true)}

func _remaining(track: Dictionary, elapsed: float, point: Vector3, microseconds: float) -> Dictionary:
	var history: Dictionary = track.history.duplicate() if track.tail else {
		"proof":_window.id.duplicate(),"start":0.0,"finish":1.0 if track.seconds==microseconds*0.000001 else track.seconds*1000000.0/microseconds}
	history.start = lerpf(history.start,history.finish,elapsed/track.seconds)
	return {"point":point,"seconds":track.seconds-elapsed,"velocity":track.velocity+track.acceleration*elapsed,"history":history}

func _slice(surface: Dictionary, history: Dictionary) -> Dictionary:
	var links: Array = _sweep.frames.get(surface.entity,[])
	if links.is_empty(): return surface
	var path := []
	for pair in links:
		path.append([Space.transform([pair],history.start),Space.transform([pair],history.finish)])
	var extent: float
	if surface.has("shape"):
		path.append([surface.shape.local,surface.shape.local])
		extent = surface.shape.extent
	else:
		extent = surface.region.get_center().length()+surface.region.size.length()
	var clipped := surface.duplicate()
	clipped.path = path
	clipped.speed = Space.motion(path,extent).speed
	clipped.box = AABB(Space.transform(path,0).origin,Vector3.ZERO).grow(extent+clipped.speed)
	return clipped

func _measure(paths: Dictionary, possible: bool, patch := {}, endpoints := {}, reached := {}, tail_endpoint := false) -> Dictionary:
	var first: int = _window.cut.at
	var last: int = _window.through
	var edge := last
	var hits := {}
	var surfaces := []
	var view = _window.view
	var instantaneous := not patch.is_empty() or tail_endpoint
	var domains: Dictionary = endpoints if instantaneous else _window.domains
	var duration := last-first
	if instantaneous: first = last
	for id in domains:
		var domain: Dictionary = domains[id]
		var chain: Array = view.chain(id,paths,first,last,patch)
		if chain.is_empty(): return {"error":"missing_contact_frame/"+id}
		if domain.has("boxes"):
			for zone in domain.boxes:
				var box: AABB = domain.boxes[zone]
				var bound := Space.motion(chain,box.get_center().length()+box.size.length())
				surfaces.append({"entity":id,"part":zone,"region":box,"path":chain,
					"speed":bound.speed,"box":(Space.transform(chain,0.0)*box).grow(bound.speed)})
		else:
			var pieces: Dictionary = view.moving(id,paths,first,last,patch)
			if pieces.status!="ok": return {"error":pieces.status}
			for piece in pieces.parts:
				if not "physical" in piece.shape.uses: continue
				if domain.kind=="fixture":
					var row: Dictionary = patch.get(id,view.rows.get(id,{}))
					piece.solid_box = row.geometry.solids[piece.part].box
				surfaces.append(piece)
	for key in _window.spans:
		var branch: Dictionary = _window.spans[key]
		if branch.get("passing",false): continue
		if instantaneous:
			if tail_endpoint and (not branch.tail or branch.history.finish!=1.0): continue
			var dt: float = branch.seconds if tail_endpoint else duration*0.000001
			if branch.seconds<dt: continue
			branch = branch.duplicate(true)
			for face in reached.get(key,{}).get("departing",[]): branch.inside.erase(face)
			branch.point = branch.end
			branch.velocity += branch.acceleration*dt
			branch.seconds = 0.0
			branch.tail = false
		var rule: Dictionary = _rules.get(branch.profile,{})
		if rule.is_empty() or rule.radius!=branch.radius or rule.tolerance!=branch.error:
			return {"error":"unbound_flight_shape"}
		var reach: float = branch.velocity.length()*branch.seconds+0.5*branch.acceleration.length()*branch.seconds*branch.seconds
		var area := AABB(branch.point,Vector3.ZERO).grow(reach+branch.radius+branch.error)
		var contacts := {}
		var exits := {}
		var earliest := INF
		var missing: Dictionary = {} if instantaneous else branch.inside.duplicate()
		if branch.tail and (not _sweep.has("proof") or branch.history.proof!=_sweep.proof):
			return {"error":"missing_tail_motion"}
		var candidates := surfaces
		var active := domains
		if branch.tail:
			active = domains.duplicate()
			candidates = surfaces.filter(func(surface):return not surface.has("region"))
			for id in _sweep.domains:
				var frozen: Dictionary = _sweep.domains[id]
				if not frozen.has("boxes"): continue
				active[id] = frozen
				for zone in frozen.boxes:
					candidates.append({"entity":id,"part":zone,"region":frozen.boxes[zone]})
		for surface in candidates:
			var piece: Dictionary = _slice(surface,branch.history) if branch.tail else surface
			if not Space.meets(area,piece.box): continue
			var kind: String = active[piece.entity].kind
			if not rule.targets.has(kind): return {"error":"unknown_contact_target/"+kind}
			var face: String = _zones.face(piece.entity,piece.part,active[piece.entity].epoch)
			missing.erase(face)
			var leaving: bool = branch.inside.has(face)
			# A prior material segment only excludes its own reached length.
			# Re-measure the intact remainder as soon as time advances.
			if kind=="fixture" and last>first: leaving = false
			var interval_us: float = branch.seconds*1000000.0 if branch.tail else last-first
			var hit := _first(branch,piece,leaving,possible,interval_us)
			if hit.has("error"): return hit
			if hit.is_empty(): continue
			var at := first if last==first else first+maxi(1,ceili(hit.seconds*1000000.0))
			edge = mini(edge,at)
			if possible: continue
			if leaving:
				exits[face] = hit.seconds
				hit = _first(branch,piece,false,false,interval_us,hit.seconds)
				if hit.has("error"): return hit
				if hit.is_empty(): continue
				at = first if last==first else first+maxi(1,ceili(hit.seconds*1000000.0))
			if instantaneous:
				hit.endpoint = true
				hit.seconds = _window.spans[key].seconds if tail_endpoint else duration*0.000001
			hit.merge({"face":face,"zone":piece.part,"subject":piece.entity,"owner":rule.targets[kind],
				"kind":kind,"leaving":false,"at":at,"tolerance":branch.error})
			if hit.owner=="H2":
				var row: Dictionary = patch.get(piece.entity,view.rows.get(piece.entity,{}))
				var box: AABB = row.geometry.solids[piece.part].box
				var local: Transform3D = piece.shape.local
				var final: Transform3D = Space.transform(piece.path,0.0 if interval_us==0 else branch.seconds*1000000.0/interval_us)
				var a: Vector3 = local*(hit.frame.affine_inverse()*hit.center)
				var b: Vector3 = local*(final.affine_inverse()*branch.end)
				var interval := Geometry.box_span(box.grow(branch.radius),a,b-a)
				if interval.x<0.0 or interval.x>1.0: return {"error":"unconfirmed_material_extent"}
				var fraction := minf(1.0,interval.y)
				var until: float = lerpf(hit.seconds,branch.seconds,fraction)
				var end: Vector3 = branch.end
				var material := {"from":a,"to":a.lerp(b,fraction),"radius":branch.radius,"region":box,
					"terminal":branch.terminal,"end":end,"center":hit.center,
					"arc":branch.acceleration*(0.5*(until-hit.seconds)*(until-hit.seconds))}
				if not instantaneous and until<branch.seconds:
					# Complete any part of this microsecond behind the first
					# face in a new same-instant layer, even at end of life.
					end = branch.point+(branch.velocity+0.5*branch.acceleration*until)*until
					material.end = end
					material.tail = _remaining(branch,until,end,interval_us)
					material.terminal = false
				if rule.get("deposit")=="area":
					material.area = AABB(local*(hit.frame.affine_inverse()*hit.point),Vector3.ZERO).grow(branch.radius)
				hit.material = material
			if kind in ["device","person"] and not instantaneous:
				hit.original = branch.history.proof[1] if branch.tail else _window.cut.seq
				if hit.seconds<branch.seconds:
					hit.tail = _remaining(branch,hit.seconds,hit.center,interval_us)
			if kind=="device":
				hit.worn = []
				var wearer: String = active[piece.entity].get("wearer","")
				if wearer!="":
					var body: Dictionary = active.get(wearer,_window.domains.get(wearer,{}))
					if not body.has("boxes"): return {"error":"missing_wearer_shape"}
					var links: Array = _sweep.frames.get(wearer,[]) if branch.tail else view.chain(wearer,paths,first,last,patch)
					if links.is_empty(): return {"error":"missing_wearer_motion"}
					var ratio := 0.0 if interval_us==0 else clampf(hit.seconds*1000000.0/interval_us,0.0,1.0)
					if branch.tail:
						links = _slice({"entity":wearer,"region":AABB(),"path":links},branch.history).path
					var wearer_pose := Space.transform(links,ratio)
					var local := wearer_pose.affine_inverse()
					var start: Vector3 = local*hit.point
					var ray: Vector3 = local.basis*hit.direction
					var inv: Transform3D = hit.frame.affine_inverse()
					var envelope := Geometry.box_span(piece.region.grow(branch.radius),inv*hit.point,inv.basis*hit.direction)
					for zone in body.boxes:
						var span := Geometry.box_span(body.boxes[zone].grow(branch.radius),start,ray)
						if span.x>=0 and span.x<=envelope.y: hit.worn.append(zone)
			if kind in ["vehicle","component"]:
				hit.vehicle = piece.entity if kind=="vehicle" else view.rows[piece.entity].placement.host
				hit.continuous = []
			if hit.seconds<earliest:
				earliest = hit.seconds
				contacts.clear()
			if hit.seconds==earliest: contacts[face] = {"piece":piece,"hit":hit}
		for face in missing: exits[face] = 0.0
		var departing := exits.keys().filter(func(face): return exits[face]<=earliest)
		if not contacts.is_empty():
			hits[key] = _front(contacts,branch,branch.seconds*1000000.0 if branch.tail else (0 if instantaneous else duration))
			hits[key].departing = departing
			for section in hits[key].regions.values():
				section.continuous = branch.inside.keys().filter(func(id): return id not in departing)
		elif not departing.is_empty():
			hits[key] = {"leaving":true,"departing":departing,"regions":{}}
		if not exits.is_empty(): hits[key].exits = exits
	return {"edge":edge,"hits":hits}

# Lipschitz bound for relative travel over an interval. For an unconfirmed
# movement every prefix, including remaining still, is admissible. Refine
# uncertainty only in the neighbourhood that could first change contact.
static func _first(track: Dictionary, piece: Dictionary, leaving: bool, possible: bool, duration: float, start := 0.0) -> Dictionary:
	# Use the same half-open upper face as H2. In a nonrotating
	# frame the normal path is quadratic. It lies on this face only
	# when the relative normal displacement and acceleration vanish.
	if piece.has("solid_box") and track.radius==0 and not piece.path.any(func(pair):return pair[0].basis!=pair[1].basis):
		var first := Space.transform(piece.path,0)
		var last := Space.transform(piece.path,1)
		var inverse := first.affine_inverse()
		var start_at: Vector3 = piece.shape.local*(inverse*track.point)
		var drift: Vector3 = track.velocity*(duration*0.000001)-(last.origin-first.origin)
		var delta: Vector3 = piece.shape.local.basis*inverse.basis*drift
		var curve: Vector3 = piece.shape.local.basis*inverse.basis*track.acceleration
		for axis in 3:
			if delta[axis]==0 and (curve[axis]==0 or duration==0) and start_at[axis]==piece.solid_box.end[axis]: return {}
	if duration==0:
		# A new origin already inside an occupied region is a real contact.
		if leaving: return {}
		var found := _gap(piece,track.point,0.0,track.radius)
		if found.gap>0 or (found.gap==0 and track.velocity.dot(found.normal)>0): return {}
		return {"seconds":0.0,"center":track.point,"point":found.point,"frame":found.frame,"normal":found.normal,"speed":track.velocity.length(),
			"direction":track.velocity.normalized(),"uncertainty":0.0}
	var scale := 1000000.0/duration
	var v: Vector3 = track.velocity
	var a: Vector3 = track.acceleration
	var rate: float = maxf(v.length(),(v+a*track.seconds).length())+piece.speed*scale
	if not possible and not leaving and track.radius==0 and a==Vector3.ZERO and not piece.path.any(func(pair):return pair[0].basis!=pair[1].basis):
		return _chord(track,piece,start,track.seconds,scale,0.0)
	var spans := [Vector2dRange.new(start,track.seconds)]
	while not spans.is_empty():
		var interval = spans.pop_back()
		var mid: float = 0.5*(interval.lo+interval.hi)
		var ratio := clampf(mid*scale,0.0,1.0)
		var center: Vector3 = track.point+(v+0.5*a*mid)*mid
		var sample := _gap(piece,center,ratio,track.radius)
		var gap: float = -sample.gap if leaving else sample.gap
		var travel: float = 0.5*rate*(interval.hi-interval.lo)
		var uncertainty: float = piece.speed*ratio if possible else 0.0
		if gap>travel+uncertainty: continue
		if possible and interval.hi-interval.lo<=0.0000005:
			return {"seconds":interval.lo}
		if travel<=track.error*0.25 and interval.hi-interval.lo<=0.000000001:
			# A conservative bound only shrinks the time window. Confirm
			# occupation or strict separation on the actual curve.
			if not leaving and track.radius==0:
				var crossing := _chord(track,piece,interval.lo,interval.hi,scale,2.0*travel)
				if not crossing.is_empty(): return crossing
			var lower := interval.lo
			var upper := interval.hi
			for t in [lower,mid,upper]:
				var velocity: Vector3 = v+a*t
				var point: Vector3 = track.point+(v+0.5*a*t)*t
				var witness := _gap(piece,point,clampf(t*scale,0.0,1.0),track.radius)
				if leaving:
					if witness.gap<=0: continue
				elif witness.gap>0 or (witness.gap==0 and t==start and velocity.dot(witness.normal)>0):
					continue
				if velocity.is_zero_approx(): velocity = v
				return {"seconds":t,"center":point,"point":witness.point,"frame":witness.frame,
					"normal":witness.normal,"speed":velocity.length(),"direction":velocity.normalized(),"uncertainty":2.0*travel,"earliest":lower}
			continue
		if mid==interval.lo or mid==interval.hi: return {"error":"unresolved_flight_interval"}
		spans.append(Vector2dRange.new(mid,interval.hi))
		spans.append(Vector2dRange.new(interval.lo,mid))
	return {}

# Clip the entire relative path in the part's frame, including surfaces
# with zero thickness. A curved interval is already bounded by uncertainty.
static func _chord(track: Dictionary, piece: Dictionary, lo: float, hi: float, scale: float, uncertainty: float) -> Dictionary:
	var v: Vector3 = track.velocity
	var a: Vector3 = track.acceleration
	var first := Space.transform(piece.path,clampf(lo*scale,0,1))
	var last := Space.transform(piece.path,clampf(hi*scale,0,1))
	var p: Vector3 = first.affine_inverse()*(track.point+(v+0.5*a*lo)*lo)
	var q: Vector3 = last.affine_inverse()*(track.point+(v+0.5*a*hi)*hi)
	var u := 0.0
	var normal := Vector3.ZERO
	if piece.has("region"):
		var limits := Geometry.box_span(piece.region,p,q-p)
		if limits.x<0 or limits.x>1: return {}
		u = limits.x
	elif p!=q:
		var form: Dictionary = piece.shape
		var span := p.distance_to(q)
		var stretch := maxf(1.0,1.0/span) if form.faces.size()==1 else 1.0
		var hit := Geometry.clip(form,p,p+(q-p)*stretch)
		if hit.is_empty(): return {}
		u = hit.enter*stretch
		if u>1.0: return {}
		normal = hit.normal
	var t := lerpf(lo,hi,u)
	var velocity := v+a*t
	var center: Vector3 = track.point+(v+0.5*a*t)*t
	var witness := _gap(piece,center,clampf(t*scale,0,1),0.0)
	if normal==Vector3.ZERO: normal = witness.frame.basis.inverse()*witness.normal
	if u==0.0 and (witness.gap>uncertainty or (witness.gap>=0.0 and normal.dot(q-p)>0)): return {}
	if velocity.is_zero_approx(): velocity = v
	# Geometry carries Vector2/3 precision. A rounded upward entry
	# fraction is not evidence of a strictly earlier interception.
	var fraction_error := 1.0/8388608.0
	var travel := absf(normal.dot(q-p))
	var frame_error := fraction_error*maxf(p.length(),q.length())
	var lower := lo
	if uncertainty==0 and travel>0:
		lower = lerpf(lo,hi,maxf(0,u-fraction_error-frame_error/travel))
	return {"seconds":t,"center":center,"point":witness.point,"frame":witness.frame,
		"normal":(witness.frame.basis*normal).normalized(),"speed":velocity.length(),
		"direction":velocity.normalized(),"uncertainty":uncertainty,"earliest":lower}

class Vector2dRange:
	var lo: float
	var hi: float
	func _init(left: float,right: float) -> void:
		lo = left
		hi = right

static func _gap(piece: Dictionary, center: Vector3, ratio: float, radius: float) -> Dictionary:
	if not piece.has("region"):
		var sphere := {"center":center,"points":[center],"edges":[],"faces":[],"normals":[],"radius":radius}
		var surface := Geometry.separate(sphere,Geometry.sample(piece,ratio))
		var frame := Space.transform(piece.path,ratio)
		surface.point = center-surface.normal*maxf(0.0,radius+surface.gap)
		surface.frame = frame
		return surface
	var frame := Space.transform(piece.path,ratio)
	var local := frame.affine_inverse()*center
	var box: AABB = piece.region
	var delta := local-local.clamp(box.position,box.end)
	var gap := delta.length()
	if gap==0.0:
		var margin := (local-box.position).min(box.end-local)
		var axis := margin.min_axis_index()
		gap = -margin[axis]
		delta[axis] = 1.0 if local[axis]>=box.get_center()[axis] else -1.0
	return {"gap":gap-radius,"normal":(frame.basis*delta).normalized(),
		"point":frame*local.clamp(box.position,box.end),"frame":frame}

# Partition the common front into disjoint samples. Only the first material
# along a sample can receive it. Collapse a point boundary by stable face id.
static func _front(candidates: Dictionary, track: Dictionary, duration: float) -> Dictionary:
	var keys := candidates.keys()
	keys.sort()
	var owners := {}
	for face in keys: owners[face] = 0
	var faces := keys
	var first: Dictionary = candidates[faces.front()].hit
	var radius: float = track.radius
	if owners.size()>1 and radius>0:
		var normal: Vector3 = first.direction
		var u := normal.cross(Vector3.UP if absf(normal.y)<0.9 else Vector3.RIGHT).normalized()
		var v := normal.cross(u)
		var width := maxi(2,ceili(2*radius/track.error))
		var fraction := 0.0 if duration==0 else clampf(first.seconds*1000000.0/duration,0.0,1.0)
		for x in width:
			for y in width:
				var offset := Vector2(x+0.5,y+0.5)*(2.0/width)-Vector2.ONE
				if offset.length_squared()>1: continue
				var ray: Vector3 = normal*(2.0*radius)
				var origin: Vector3 = first.center+(u*offset.x+v*offset.y)*radius-ray*0.5
				var nearest := INF
				var owner := ""
				for face in faces:
					var piece: Dictionary = candidates[face].piece
					var depth := INF
					if piece.has("region"):
						var inverse := Space.transform(piece.path,fraction).affine_inverse()
						var pair := Geometry.box_span(piece.region,inverse*origin,inverse.basis*ray)
						if pair.x>=0.0: depth = pair.x
					else:
						depth = Geometry.clip(Geometry.sample(piece,fraction),origin,origin+ray).get("enter",INF)
					if depth<=1.0 and depth<nearest:
						nearest = depth
						owner = face
				if owner!="": owners[owner] += 1
	var regions := {}
	for face in faces:
		if owners[face]<=0: continue
		var region: Dictionary = candidates[face].hit.duplicate()
		region.weight = owners[face]
		regions[face] = region
	if regions.is_empty():
		var boundary := first.duplicate()
		boundary.weight = 1
		regions[first.face] = boundary
	var result: Dictionary = regions.values().front().duplicate()
	result.regions = regions
	result.departing = []
	return result

# A body or material layer may return a balance in this very sweep.
# Only the paths that can still meet it must wait for that receipt.
func _next_layer(hits: Dictionary) -> Array:
	var stop := INF
	var spans: Dictionary = _window.spans
	var duration: float = _window.elapsed
	for pair in _window.pairs:
		for id in [pair.a,pair.b]:
			var surface: Dictionary = hits.get(id,{})
			if surface.get("regions",{}).is_empty(): continue
			var local: float = pair.first if pair.a==id else pair.second
			if surface.seconds>=local: continue
			for face in surface.regions.values():
				if face.has("tail") or face.get("material",{}).has("tail"):
					stop = minf(stop,Crossing.offset(spans[id],duration)+surface.seconds)
					break
	if stop==INF: return _window.pairs.duplicate(true)
	var now := []
	var later := {}
	for pair in _window.pairs:
		if pair.seconds<=stop:
			now.append(pair)
			continue
		later[pair.a] = true
		later[pair.b] = true
	for id in later:
		var track: Dictionary = spans[id]
		var hit: Dictionary = hits.get(id,{})
		var start := Crossing.offset(track,duration)
		var delta := maxf(0.0,stop-start)
		if not hit.get("regions",{}).is_empty() and start+hit.seconds<=stop: continue
		if track.seconds>0 and delta>=track.seconds: continue
		var point: Vector3 = track.point+(track.velocity+0.5*track.acceleration*delta)*delta
		var left := []
		for face in hit.get("exits",{}):
			if hit.exits[face]<=delta: left.append(face)
		var deferred := {"leaving":true,"departing":left,"regions":{},"hold":point}
		if track.seconds>0:
			deferred.tail = _remaining(track,delta,point,duration*1000000.0)
		hits[id] = deferred
	return now
