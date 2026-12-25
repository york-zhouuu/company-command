extends RefCounted
## E2 local exposure on the published, integer-microsecond timeline.
## A page is disposable. The only persistent inputs are the original effects
## and placements in the world history, including movement of every host.
const SignalPath = preload("../spatial/signal_path.gd")
const Track = preload("trajectory.gd")
const FORMAT := "stimuli/2"
var _history
var _run: String
var _observer: String
var _since: int
var _frames := {}
var _fault := ""

var _eyes: Dictionary

func _init(history, run: String, observer: String, since: int, eyes: Dictionary) -> void:
	_eyes = eyes
	_history = history
	_run = run
	_observer = observer
	_since = since

func _cut(seq: int, at: int) -> Dictionary:
	return {"run": _run, "seq": seq, "at": at}

func page(after: Dictionary, through: Dictionary, senses: Array, radius: float, precision: float, limit: int) -> Dictionary:
	var result := {"format": FORMAT, "status": "ok", "items": [], "precision": precision,
		"point": through.duplicate(), "through": through.duplicate()}
	var commits: Array = _history.signal_commits(senses, after.seq, through.seq, _observer, _since)
	for seq in commits:
		var event: Dictionary = _history.record(seq)
		if event.is_empty():
			return {"status": "missing_basis"}
		for index in range(event.pulses.size()):
			var pulse: Dictionary = event.pulses[index]
			if not senses.has(pulse.kind) or pulse.end < _since or pulse.get("recipient", _observer) != _observer:
				continue
			var spans := _intersections(seq, event.at, pulse, radius)
			if not _fault.is_empty() or _history.fault == "missing_history":
				return {"status": "missing_basis"}
			if spans.is_empty():
				continue
			var position := SignalPath.source(pulse,spans.front().from)
			if precision > 0:
				position = position.snapped(Vector3.ONE * precision)
			# An ordinal identifies the original pulse without disclosing its
			# producer's ID (which may contain equipment and task identities).
			result.items.append({"ref": [seq, index], "published": _cut(seq, event.at),
				"kind": pulse.kind, "contacts": spans,
				"root": pulse.root.duplicate(), "effect": pulse.effect.duplicate(),
				"branch": pulse.branch.duplicate(), "segment": [pulse.start, pulse.end],
				"position": position, "data": pulse.data.duplicate(true)})
			if pulse.has("touch") and pulse.kind=="body" and pulse.recipient==_observer:
				result.items.back().touch = pulse.touch.duplicate(true)
			if pulse.has("motion"): result.items.back().flow = pulse.flow
			if pulse.has("collision"): result.items.back().collision = true
		if result.items.size() >= limit and seq < through.seq:
			result.status = "partial"
			result.point = _cut(seq, event.at)
			break
	return result

func _intersections(seq: int, published: int, pulse: Dictionary, radius: float) -> Array:
	var spans := []
	var first := maxi(_since, pulse.start)
	var last: int = pulse.end
	var cursor: int = seq if first == published else _history.at_time(first)
	if pulse.has("site") and _history.record(pulse.site).get("at") == first:
		# A late physical report can refer to an earlier cut within the same
		# microsecond. Later changes at that instant do not move the site.
		cursor = pulse.site
		var frame := _frame(cursor, {})
		if not frame.is_empty():
			_trace(spans, cursor, frame, first, first, pulse, minf(radius, pulse.radius))
		first += 1
		if first > last:
			return spans
		cursor = seq if first == published else _history.at_time(first)
	if cursor < 1:
		_fault = "missing_basis"
		return spans
	# Evaluate each continuous stretch against the state on its left. At a
	# jump the new placement takes effect at the exact commit, never earlier.
	while cursor <= seq and first <= last:
		var following := {}
		var finish := last
		if cursor < seq:
			following = _history.record(cursor + 1)
			if following.is_empty():
				_fault = "missing_basis"
				break
			finish = mini(last, following.at - 1)
		if first <= finish:
			var frame := _frame(cursor, following)
			if not frame.is_empty():
				if pulse.has("recipient") and pulse.kind == "body":
					_add(spans, cursor, first, finish)
				else:
					_trace(spans, cursor, frame, first, finish, pulse, minf(radius, pulse.radius))
		if finish >= last or not _fault.is_empty():
			break
		first = following.at
		cursor += 1
	return spans

func _frame(seq: int, following: Dictionary) -> Dictionary:
	# An instant at the publication cut has no right-hand motion. A later
	# pulse in this page may cover the whole interval after that same cut.
	if not following.is_empty() and _frames.has(seq):
		return _frames[seq]
	var paths: Dictionary = following.get("paths", {})
	var id := _observer
	var links := []
	var breaks := {}
	while not id.is_empty():
		var row: Dictionary = _history.row(id, seq)
		if not row.get("present", false):
			if id != _observer or _history.fault == "missing_history":
				_fault = "missing_basis"
			return {}
		if not row.has("placement"):
			_fault = "missing_basis"
			return {}
		var path: Array = paths.get(id, [])
		for knot in path:
			breaks[knot.at] = true
		links.push_front({"place": row.placement, "path": path})
		id = row.placement.get("host", "")
	var times := breaks.keys()
	times.sort()
	var frame := {"links": links, "breaks": times,"pose":_history.row(_observer,seq).get("pose")}
	if not following.is_empty():
		_frames[seq] = frame
	return frame

static func _add(spans: Array, seq: int, first: int, last: int) -> void:
	if not spans.is_empty() and spans.back().seq == seq and first - spans.back().to == 1:
		spans.back().to = last
	else:
		spans.append({"seq": seq, "from": first, "to": last})

func _trace(spans: Array, seq: int, frame: Dictionary, first: int, last: int, source: Dictionary, radius: float) -> void:
	var start := first
	for at in frame.breaks:
		if at > start and at <= last:
			_portion(spans,seq,frame,start,at-1,source,radius)
			start = at
	_portion(spans,seq,frame,start,last,source,radius)

func _portion(spans: Array,seq: int,frame: Dictionary,first: int,last: int,pulse: Dictionary,radius: float) -> void:
	var links: Array = frame.links
	if (pulse.has("motion") or pulse.has("collision")) and pulse.kind=="light":
		var path: Array = links.back().path
		var pose = frame.pose
		if not path.is_empty() and path.front().at<first and first<path.back().at:
			pose = Track.interpolate(path,first).get("pose",pose)
		if not _eyes.has(pose):
			_fault = "missing_eye"
			return
		links = links+[{"place":{"point":_eyes[pose]},"path":[]}]
	_piece(spans,seq,links,first,last,pulse,radius)

static func _local(link: Dictionary, at: int) -> Transform3D:
	var place: Dictionary = link.place
	if not link.path.is_empty() and at > link.path.front().at:
		place = Track.interpolate(link.path, at)
	return Transform3D(place.get("basis", Basis.IDENTITY), place.point)

static func _location(links: Array, at: int) -> Vector3:
	var transform := Transform3D.IDENTITY
	for link in links:
		transform = transform * _local(link, at)
	return transform.origin

# With fixed parent orientations the path is a line. Its squared distance
# decreases to a minimum then increases. Find the first and last in-range
# ticks without sampling at a fixed cadence or sweeping past a discontinuity.
static func _straight(spans: Array, seq: int, links: Array, first: int, last: int, source: Vector3, radius: float) -> void:
	var a := _location(links, first)
	var b := _location(links, last)
	var delta := b - a
	if delta == Vector3.ZERO:
		if a.distance_to(source) <= radius:
			_add(spans, seq, first, last)
		return
	var offset := source - a
	var projection := offset.x * delta.x + offset.y * delta.y + offset.z * delta.z
	var length_sq := delta.x * delta.x + delta.y * delta.y + delta.z * delta.z
	var u := clampf(projection / length_sq, 0.0, 1.0)
	var nearest := first + floori(u * (last - first))
	if _location(links, nearest).distance_to(source) > radius:
		nearest += 1
		if nearest > last or _location(links, nearest).distance_to(source) > radius:
			return
	var left := first
	var right := nearest
	while left < right:
		var mid := left + ((right - left) >> 1)
		if _location(links, mid).distance_to(source) <= radius:
			right = mid
		else:
			left = mid + 1
	var begin := left
	right = last
	left = nearest
	while left < right:
		var mid := left + ((right - left + 1) >> 1)
		if _location(links, mid).distance_to(source) <= radius:
			left = mid
		else:
			right = mid - 1
	_add(spans, seq, begin, left)

# A passenger offset from a turning host may enter and leave even if the
# endpoints coincide. Bound travel from the child outwards, then subdivide
# only when the whole interval cannot be classified from that bound.
static func _piece(spans: Array, seq: int, links: Array, first: int, last: int, source: Dictionary, radius: float) -> void:
	if first == last:
		if _location(links, first).distance_to(SignalPath.source(source,first)) <= radius:
			_add(spans, seq, first, last)
		return
	var arm := 0.0
	var travel := 0.0
	var turning := false
	for i in range(links.size() - 1, -1, -1):
		var a := _local(links[i], first)
		var b := _local(links[i], last)
		travel += a.origin.distance_to(b.origin)
		if arm > 0 and a.basis != b.basis:
			turning = true
			var rotation := a.basis.get_rotation_quaternion().inverse() * b.basis.get_rotation_quaternion()
			travel += arm * 2.0 * atan2(Vector3(rotation.x, rotation.y, rotation.z).length(), absf(rotation.w))
		arm += maxf(a.origin.length(), b.origin.length())
	if source.has("motion"):
		var exposed := []
		var observer := func(at: int): return _location(links,at)
		SignalPath.coverage(source.motion,first,last,observer,travel/(last-first),radius,exposed)
		for span in exposed: _add(spans,seq,span.from,span.to)
		return
	if not turning:
		_straight(spans, seq, links, first, last, source.point, radius)
		return
	var middle := first + ((last - first) >> 1)
	var distance := _location(links, middle).distance_to(source.point)
	if distance - travel > radius:
		return
	if distance + travel <= radius:
		_add(spans, seq, first, last)
		return
	_piece(spans, seq, links, first, middle, source, radius)
	_piece(spans, seq, links, middle + 1, last, source, radius)
