extends RefCounted
## A debit and an exit must agree on how many whole units fit.
static func units(value: float, quantum: float) -> int:
	if not is_finite(value) or value<0 or quantum<=0: return -1
	var count := value/quantum
	if count>=9007199254740992.0 or absf(count-round(count))>maxf(0.0000001,absf(count)*2.3e-16): return -1
	return roundi(count)

static func transferable(value: float, quantum: float) -> float:
	var whole := units(value,quantum)
	if whole<0: whole = floori(value/quantum)
	return minf(value,whole*quantum)
