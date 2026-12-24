extends RefCounted
## Find entry, not the closest point. For two quadratic paths the
## squared separation is quartic. Split it at all stationary points.
static func _value(coefficients: Array, t: float) -> float:
	var result := 0.0
	for k in range(coefficients.size()-1,-1,-1): result = result*t+coefficients[k]
	return result

static func _roots(c: Array, extent: float) -> Array:
	while c.size()>1 and c.back()==0: c.pop_back()
	if c.size()<2: return []
	if c.size()==2:
		var single: float = -c[0]/c[1]
		return [single] if single>0 and single<extent else []
	var derivative := []
	for i in range(1,c.size()): derivative.append(i*c[i])
	var knots := _roots(derivative,extent)
	knots.append(extent)
	var result := []
	var start := 0.0
	for finish in knots:
		var a := start
		var b: float = finish
		var lower := _value(c,a)
		var upper := _value(c,b)
		if (lower<0 and upper>0) or (lower>0 and upper<0):
			while true:
				var mid := a+(b-a)*0.5
				if mid<=a or mid>=b: break
				var value := _value(c,mid)
				if value==0:
					a = mid
					break
				if (value<0)==(lower<0): a = mid
				else: b = mid
			result.append(a)
		if upper==0 and b<extent: result.append(finish)
		start = finish
	return result

static func first(a: Dictionary,b: Dictionary) -> float:
	var end := minf(a.seconds,b.seconds)
	var radius: float = a.radius+b.radius
	var p: Vector3 = a.point-b.point
	var v: Vector3 = a.velocity-b.velocity
	var h: Vector3 = (a.acceleration-b.acceleration)*0.5
	if p.length()>radius+end*(v.length()+end*h.length()): return -1
	var c := [-radius*radius,0.0,0.0,0.0,0.0]
	for i in 3:
		c[0] += p[i]*p[i]
		c[1] += 2*p[i]*v[i]
		c[2] += v[i]*v[i]+2*p[i]*h[i]
		c[3] += 2*v[i]*h[i]
		c[4] += h[i]*h[i]
	var ignore: bool = a.met.has(b.line) and b.met.has(a.line)
	if c[0]<=0 and not ignore: return 0.0
	var knots := _roots([c[1],2*c[2],3*c[3],4*c[4]],end)
	knots.append(end)
	var start := 0.0
	for finish in knots:
		if _value(c,start)>0 and _value(c,finish)<=0:
			var high: float = finish
			while true:
				var middle := (start+high)*0.5
				if middle==start or middle==high: return high
				if _value(c,middle)<=0: high = middle
				else: start = middle
		start = finish
	return -1

# All offsets are relative to the same original sweep. A just emitted
# segment starts at the cut itself, even if an older segment ended early.
static func offset(track: Dictionary, duration: float) -> float:
	if track.tail: return track.history.start*duration
	return duration if track.seconds==0 else 0.0

static func pairs(spans: Dictionary, profiles: Dictionary, duration: float) -> Array:
	var keys := spans.keys()
	keys.sort_custom(func(a,b):return spans[a].order<spans[b].order)
	var result := []
	for i in keys.size():
		var a: Dictionary = spans[keys[i]]
		for j in range(i+1,keys.size()):
			var b: Dictionary = spans[keys[j]]
			if a.get("passing",false) and b.get("passing",false): continue
			if not profiles[a.profile].get("interaction",{}).has(b.profile) and not profiles[b.profile].get("interaction",{}).has(a.profile): continue
			var left := offset(a,duration)
			var right := offset(b,duration)
			var at := maxf(left,right)
			var x := _after(a,at-left)
			var y := _after(b,at-right)
			if at==duration and a.tail and a.history.finish==1.0: x.seconds = 0.0
			if at==duration and b.tail and b.history.finish==1.0: y.seconds = 0.0
			if minf(x.seconds,y.seconds)<0.0: continue
			var meet := first(x,y)
			if meet<0: continue
			result.append({"a":keys[i],"b":keys[j],"seconds":at+meet,"first":at-left+meet,"second":at-right+meet})
	result.sort_custom(func(a,b):
		if a.seconds!=b.seconds: return a.seconds<b.seconds
		if a.a!=b.a: return spans[a.a].order<spans[b.a].order
		return spans[a.b].order<spans[b.b].order)
	return result

static func _after(track: Dictionary, delta: float) -> Dictionary:
	if delta==0: return track.duplicate()
	var copy := track.duplicate()
	copy.point = track.point+(track.velocity+0.5*track.acceleration*delta)*delta
	copy.velocity = track.velocity+track.acceleration*delta
	copy.seconds -= delta
	return copy
