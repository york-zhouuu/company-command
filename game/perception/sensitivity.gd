extends RefCounted
## B2's physical resolution rule, also used to bound a sample's location.
## No attention, recognition or choice is implied by a measurable signal.

static func signal_level(sense: String, energy: float, path: float, distance: float, climate: Dictionary) -> float:
	var value := energy * path / (1.0 + distance * distance)
	if sense=="light": value *= exp(-climate.extinction * distance)
	if sense=="sound": value /= 1.0 + climate.noise
	return value

static func reflected(profile: Dictionary, climate: Dictionary, path: float, distance: float) -> float:
	return climate.brightness * path * exp(-climate.extinction * maxf(profile.precision,distance))

static func strength(p: Dictionary, state: Dictionary, sense: String, level: float) -> float:
	return level * state.gain.get(sense,1.0) / p.channels[sense].threshold

static func location(p: Dictionary, sense: String, strength_value: float, delta: Vector3, eye: Vector3) -> Dictionary:
	if strength_value<1: return {}
	var step: float = p.precision * maxf(1.0,ceilf(delta.length()*p.channels[sense].resolution/(sqrt(strength_value)*p.precision)))
	var point := delta+eye
	if point.length()<=step: return {}
	return {"relative":point.snapped(Vector3.ONE*step),"error":step,"frame":"self"}
