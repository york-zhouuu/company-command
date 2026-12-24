extends RefCounted
## The same measured law supplies both range and ray position. A proposal
## shortened by X4 never changes the original anchor of the curve.
const Space = preload("index.gd")

static func passage_key(source: Array, slot: String, start: Dictionary) -> String:
	return JSON.stringify(["passage",source,slot,start.seq,start.at])

static func measured(track: Dictionary, cut: Dictionary, hit: Dictionary) -> Dictionary:
	var stop: float = track.seconds
	if hit.has("hold"): stop -= hit.get("tail",{}).get("seconds",0.0)
	elif not hit.get("regions",{}).is_empty(): stop = minf(stop,hit.seconds)
	var law: Dictionary = track.law
	return {"version":1,"basis":cut.duplicate(),"at":law.at,"point":law.point,
		"velocity":law.velocity,"acceleration":track.acceleration,"seconds":maxf(0.0,stop)}

static func _time(curve: Dictionary, at: int) -> float:
	return float(curve.basis.at-curve.at)*0.000001 + clampf(float(at-curve.basis.at)*0.000001,0.0,curve.seconds)

static func position(curve: Dictionary, at: int) -> Vector3:
	var dt := _time(curve,at)
	return curve.point+(curve.velocity+curve.acceleration*(0.5*dt))*dt

static func source(pulse: Dictionary, at: int) -> Vector3:
	return position(pulse.motion,at) if pulse.has("motion") else pulse.point

static func speed_bound(curve: Dictionary, first: int, last: int) -> float:
	var a := _time(curve,first)
	var b := _time(curve,last)
	return maxf((curve.velocity+curve.acceleration*a).length(),(curve.velocity+curve.acceleration*b).length())

static func travel(curve: Dictionary, first: int, last: int) -> float:
	var a := _time(curve,first)
	var b := _time(curve,last)
	return (b-a)*speed_bound(curve,first,last)

# A turn of the parent or a curved source can cross a radius twice.
# Prune intervals by bounded relative travel. Only uncertain pieces split.
static func coverage(curve: Dictionary, first: int, last: int, observer: Callable, speed: float, radius: float, spans: Array) -> void:
	var mid := first+((last-first)>>1)
	var here: Vector3 = observer.call(mid)
	var d := here.distance_to(position(curve,mid))
	var reach := travel(curve,first,last)+speed*(last-first)
	if d-reach>radius: return
	if d+reach<=radius:
		if not spans.is_empty() and spans.back().to+1==first: spans.back().to = last
		else: spans.append({"from":first,"to":last})
		return
	coverage(curve,first,mid,observer,speed,radius,spans)
	coverage(curve,mid+1,last,observer,speed,radius,spans)

# Until publication any prefix of a planned observer movement may be
# rejected. Bound all alternatives from the original pose, even if a
# passenger and the host have separate proposals.
static func edge(curve: Dictionary, links: Array, last: int, radius: float, possible: bool) -> int:
	var first: int = curve.basis.at
	var duration := last-first
	if duration<=1: return last
	var speed: float = Space.motion(links,0.0).speed/duration
	var origin := Space.transform(links,0.0).origin
	if possible and speed>0:
		var inside := origin.distance_to(position(curve,first))<=radius
		var left := first+1
		while left<last:
			var d := origin.distance_to(position(curve,left))
			var margin := (radius-d if inside else d-radius)-speed*(left-first)
			if margin<=0: return left
			var bound := speed+speed_bound(curve,left,last)*0.000001
			left += maxi(1,floori(margin/bound))
		return last
	var observer := func(at: int): return Space.transform(links,float(at-first)/duration).origin
	var spans := []
	coverage(curve,first,last,observer,speed,radius,spans)
	if spans.is_empty(): return last
	return mini(last,spans[0].to+1) if spans[0].from==first else spans[0].from
