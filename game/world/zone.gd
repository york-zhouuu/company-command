extends RefCounted
## Closed world-space extraction boundaries. Ordinary objective boxes retain
## their own half-open semantics. Use the same poses as actual movement.
const Track = preload("trajectory.gd")

static func contains(box: AABB, point: Vector3) -> bool:
	return point.clamp(box.position,box.end)==point

# A linear path is monotone on each axis. Find the first representable
# instant satisfying each entering face, then check every leaving face.
# Rounding an analytic intersection can disagree with the published pose.
static func first_common(box: AABB, paths: Dictionary) -> int:
	if paths.is_empty(): return -1
	var first: int = 0
	var last: int = 9223372036854775807
	for path in paths.values():
		if path.size()!=2: return -1
		first = maxi(first,path.front().at)
		last = mini(last,path.back().at)
	if first>last: return -1
	for path in paths.values():
		for axis in 3:
			var a: float = Track.interpolate(path,first).point[axis]
			var low: float = box.position[axis]
			var high: float = box.end[axis]
			if a>=low and a<=high: continue
			var rising := a<low
			var left := first
			var right := last
			while left<right:
				var middle := left+((right-left)>>1)
				var value: float = Track.interpolate(path,middle).point[axis]
				if (value<low if rising else value>high): left = middle+1
				else: right = middle
			first = left
	for path in paths.values():
		if not contains(box,Track.interpolate(path,first).point): return -1
	return first
