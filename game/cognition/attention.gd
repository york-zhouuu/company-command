extends RefCounted
## Scene calibration, not a universal probability or a forced action.
var forced := false
var break_time := 750000

func sound(strength: float, focus: float, condition: float) -> String:
	var signal_level := strength * condition
	if forced and strength >= 0.65 and focus > 0:
		return "interrupt"
	if signal_level < 0.18 + 0.7 * focus:
		return "miss"
	if focus > 0 and signal_level > 0.6 + 0.55 * focus:
		return "interrupt"
	return "heard"
