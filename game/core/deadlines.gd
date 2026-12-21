extends RefCounted
## All arguments are effective simulation microseconds. Absence is decided by the owner.
static func before(at: int, first_invalid: int) -> bool:
	return at < first_invalid

static func through(at: int, last_valid: int) -> bool:
	return at <= last_valid
