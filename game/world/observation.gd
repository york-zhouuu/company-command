extends RefCounted
## E2 owns the lifetime of the G3 endpoint. B2 can use a personal
## contact stream and the bounded samples, never submit a hit for enrichment.
var view = preload("sensory_view.gd").new()
var _world
var _geometry: Callable
var _exposure
var _limits: Dictionary
var _light: Callable
var listeners: Callable
var _readers := {}
var _batches := {}

func _init(world,geometry: Callable,exposure,limits: Dictionary) -> void:
	_world = world
	_geometry = geometry
	_exposure = exposure
	_limits = limits

func connect_views(light: Callable,ranges: Callable) -> Dictionary:
	if not light.is_valid() or not ranges.is_valid() or listeners.is_valid(): return {}
	_light = light
	listeners = ranges
	return {"reader":issue,"feedback":feedback,"begin":begin,"observe":observe,"changed":changed,"finish":finish}

class Listener:
	var cursor: Callable
	var _contacts: Callable
	var _release: Callable
	var _end: Callable

	func stimuli(after: Dictionary,through: Dictionary,radius: float,senses: Array) -> Dictionary:
		return _contacts.call(after,through,radius,senses) if _contacts.is_valid() else {"status":"obsolete"}

	func release_stimuli(seq: int) -> void:
		if _release.is_valid(): _release.call(seq)

	func revoke() -> void:
		if _end.is_valid(): _end.call(self)
		_end = Callable()
		_contacts = Callable()
		_release = Callable()
		cursor = Callable()

func issue(approval: Dictionary):
	if _world==null: return null
	var actor: String = approval.observer
	var first := {"run":_world.run,"at":approval.since,"seq":approval.entry}
	var profile: Dictionary = view.profile(actor,first)
	if profile.is_empty() or _world.entry(first.seq).at!=first.at: return null
	var scope := {"observer":actor,"since":first.at,"range":profile.range,"precision":profile.precision,
		"eyes":profile.eyes,"senses":profile.channels.keys()}
	var port = _world.access("B2",scope)
	if port==null: return null
	var reader := Listener.new()
	reader.cursor = port.cursor
	reader._contacts = _contacts.bind(weakref(reader))
	reader._release = port.release_stimuli
	reader._end = _release
	_readers[reader] = {"port":port,"actor":actor,"first":first,"profile":profile}
	return reader

func _contacts(after: Dictionary,through: Dictionary,radius: float,senses: Array,ref: WeakRef) -> Dictionary:
	var record := _scope(ref.get_ref())
	if record.is_empty() or not _world.interval(record.first,after): return {"status":"obsolete"}
	# stimuli/2 is the original contact evidence used by recovery. Its
	# rounded coordinate is never used as an observation request.
	return record.port.stimuli(after,through,radius,senses)

func _scope(reader) -> Dictionary:
	var record: Dictionary = _readers.get(reader,{})
	if record.is_empty() or not _world.issued(record.port): return {}
	return record

func _active(port: WeakRef) -> bool:
	return _world!=null and _world.accepting_receipts() and not _scope(port.get_ref()).is_empty()

func feedback(reader,outbox):
	var record := _scope(reader)
	if record.is_empty(): return null
	return outbox.personal(record.actor,record.first.at,_world.run,_active.bind(weakref(reader)))

func begin(reader,start: Dictionary,end: Dictionary) -> Array:
	var record := _scope(reader)
	if record.is_empty() or end!=_world.cursor() or not _world.interval(record.first,start): return []
	var spans: Array = view.windows(start,end)
	if spans.is_empty() or _batches.has(record.actor): return []
	var queries := []
	for span in spans:
		queries.append({"sense":"light","point":span[0],"through":span[1],"spacing":record.profile.spacing})
	_batches[record.actor] = {"actor":record.actor,"reader":reader,"profile":record.profile,
		"start":start.duplicate(),"head":end.duplicate(),"windows":queries.duplicate(true),
		"samples":{},"tracks":{},"paths":{}}
	return spans

func _batch(reader) -> Dictionary:
	var record := _scope(reader)
	if record.is_empty(): return {}
	var batch: Dictionary = _batches.get(record.actor,{})
	if batch.get("reader")!=reader or batch.head!=_world.cursor() or not _world.running: return {}
	return batch

# Only original spans and exact subdivisions of a returned hole are
# admissible. G3 calls this again on each page, with the original input.
func _approve(req: Dictionary,reader) -> Dictionary:
	var batch := _batch(reader)
	if batch.is_empty(): return {"status":"obsolete"}
	var sense: String = req.sense
	var point: Dictionary = req.point
	var grant := {"purpose":"observe","actor":batch.actor,"senses":[sense],
		"since":point.at,"until":batch.head.at,"radius":batch.profile.range}
	if req.has("ref"):
		if req.ref.size()!=2 or not req.ref[0] is int or req.ref[0]<=batch.start.seq or req.ref[0]>batch.head.seq:
			return {"status":"forbidden"}
		var exposure: Dictionary = _world.stimulus_source(_readers[reader].port,batch.actor,req.ref,point)
		if exposure.status=="missing_basis": return {"status":"missing_contact_basis"}
		if exposure.status!="ok": return {"status":exposure.status}
		if exposure.source.sense!=sense: return {"status":"forbidden"}
		grant.sources = {"signal":exposure.source}
		grant.source_only = true
	elif not batch.windows.has(req):
		return {"status":"forbidden"}
	if sense=="light":
		var sight: Dictionary = _light.call(batch.actor,point)
		if sight.is_empty(): return {"status":"missing_observer_basis"}
		grant.merge(sight)
		if not req.has("ref"):
			var field: Dictionary = _world.fields.media(point)
			if field.has("error"): return {"status":field.error}
			field.resolution = batch.profile.channels.light.resolution
			field.foreground = req.spacing==batch.profile.spacing
			grant.field = field
	return grant

func observe(reader,grant: Dictionary,query: Dictionary) -> Dictionary:
	var batch := _batch(reader)
	if batch.is_empty(): return {"status":"obsolete"}
	var req := query.duplicate(true)
	if grant.has("ref"):
		if not grant.ref is Array or query!={"point":grant.basis,"sense":grant.sense,"source":"signal","spacing":batch.profile.spacing}:
			return {"status":"forbidden"}
		req.ref = grant.ref.duplicate()
	elif not batch.windows.has(query): return {"status":"forbidden"}
	var approval := _approve(req,reader)
	if approval.has("status"): return approval
	var endpoint = _geometry.call(_approve.bind(reader),req)
	if endpoint==null: return {"status":"forbidden"}
	var request := query.duplicate(true)
	request.merge({"id":"sample","version":1,"actor":batch.actor})
	batch.endpoint = endpoint
	var page: Dictionary = endpoint.observe(request)
	if page.status=="pending": page = endpoint.resume_request(request.id,0)
	var items := []
	while page.status in ["partial","complete"]:
		for part in page.items:
			if part.get("medium",false):
				var last := {}
				for sample in part.samples:
					if sample.basis.seq!=req.point.seq: continue
					var foreground: Dictionary = view.foreground(batch,sample)
					if foreground.has("error"):
						page = {"status":foreground.error}
						break
					for direction in foreground.patches:
						var patch: Dictionary = foreground.patches[direction]
						if not last.has(direction) and sample.at>sample.enter: patch.enter = sample.at
						var region := JSON.stringify(["medium",direction])
						items.append({"track":batch.tracks.get_or_add(region,batch.tracks.size()),"samples":[patch]})
					last = foreground.patches
				if not page.has("items"): break
				continue
			var track: String = JSON.stringify([part.candidate,part.part])
			var samples := []
			for sample in part.samples:
				# The next publication gets its own grant and new eye.
				if sample.basis.seq!=req.point.seq: continue
				var projected: Dictionary = view.visual(batch,part,sample)
				if projected.has("error"):
					page = {"status":projected.error}
					break
				samples.append(projected)
			if not page.has("items"): break
			if not samples.is_empty():
				items.append({"track":batch.tracks.get_or_add(track,batch.tracks.size()),"samples":samples})
		if not page.has("next"): break
		page = endpoint.resume_request(request.id,page.next)
	if page.status=="pending": endpoint.cancel(request.id)
	endpoint.revoke()
	batch.erase("endpoint")
	if page.status not in ["partial","complete"]: return {"status":page.status}
	if _batch(reader).is_empty(): return {"status":"obsolete"}
	var sources := []
	if req.has("ref"):
		var key := _key(req.ref,req.point)
		batch.paths[key] = page.sources
		for ray in page.sources:
			var sample: Dictionary = view.signal_sample(batch,req.ref,req.point,ray)
			if sample.has("error"): return {"status":sample.error}
			sources.append(sample)
	if _world.missing(): return {"status":"missing_observer_basis"}
	var gaps := []
	for hole in page.coverage.uncovered:
		gaps.append({"from":hole.get("from",req.point.at),"to":hole.get("to",page.through.at),
			"reason":hole.get("reason","missing_geometry")})
	var finer := []
	if not req.has("ref") and req.spacing==batch.profile.spacing:
		finer = _refine(req,gaps)
		batch.windows.append_array(finer.duplicate(true))
	return {"status":page.status,"items":items,"sources":sources,"through":page.through,
		"coverage":{"count":page.coverage.ranges.size(),"uncovered":gaps},"refinements":finer}

static func _refine(req: Dictionary,holes: Array) -> Array:
	var result := []
	for hole in holes:
		var left: Dictionary = req.point.duplicate()
		var right: Dictionary = req.through.duplicate()
		left.at = maxi(left.at,hole.from)
		right.at = mini(right.at,hole.to)
		if left.at>right.at: continue
		if right.at<req.through.at: right.seq = left.seq
		var split := [left,right]
		if right.at-left.at>1:
			var mid := left.duplicate()
			mid.at += (right.at-left.at)>>1
			split.insert(1,mid)
		for i in range(1,split.size()):
			var next := {"sense":"light","point":split[i-1],"through":split[i],"spacing":req.spacing*0.5}
			if not result.has(next): result.append(next)
	return result

static func _key(ref: Array,cut: Dictionary) -> Array:
	return [ref[0],ref[1],cut.run,cut.seq,cut.at]

func changed(reader,left: Array,a: Dictionary,right: Array,b: Dictionary) -> Dictionary:
	var batch := _batch(reader)
	if batch.is_empty() or b.at!=a.at+1 or not _world.interval(a,b): return {"error":"obsolete"}
	var paths := []
	var first := {}
	for pair in [[left,a],[right,b]]:
		var ref: Array = pair[0]
		if ref.size()!=2: return {"error":"forbidden"}
		var rays = batch.paths.get(_key(ref,pair[1]))
		if rays==null: return {"error":"missing_path"}
		var pulse: Dictionary = _world.entry(ref[0]).pulses[ref[1]]
		if first.is_empty(): first = pulse
		elif pulse.kind!=first.kind or (left!=right and (not first.has("flow") or first.flow!=pulse.get("flow"))):
			return {"error":"unrelated_paths"}
		paths.append_array(rays)
	return view.changed(batch.actor,a,b,paths,first.kind)

func surface(actor: String,ticket,impression: Dictionary,exposed: Array) -> Dictionary:
	var batch: Dictionary = _batches.get(actor,{})
	if batch.is_empty() or _batch(batch.reader).is_empty(): return {}
	var sample: Dictionary = batch.samples.get(ticket,{})
	if sample.is_empty() or sample.sense!=impression.sense: return {}
	if not impression.location.is_empty() and impression.location!=sample.location: return {}
	for point in exposed:
		if not sample.points.has(point): return {}
	return _exposure.observe(sample,impression,exposed,_limits)

func finish(reader) -> void:
	var record: Dictionary = _readers.get(reader,{})
	if record.is_empty(): return
	var batch: Dictionary = _batches.get(record.actor,{})
	if batch.get("reader")!=reader: return
	if batch.has("endpoint"):
		batch.endpoint.cancel("sample")
		batch.endpoint.revoke()
	_batches.erase(record.actor)

func _release(reader) -> void:
	finish(reader)
	if _readers.has(reader):
		_readers[reader].port.revoke()
		_readers.erase(reader)

func withdraw(actor: String) -> void:
	for reader in _readers.keys():
		if _readers[reader].actor==actor: reader.revoke()

func close() -> void:
	for reader in _readers.keys(): reader.revoke()
	listeners = Callable()
	_light = Callable()
	_geometry = Callable()
	view.close()
	_exposure = null
	_world = null
