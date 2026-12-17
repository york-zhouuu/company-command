extends RefCounted
## Accumulate consecutive active intervals. Device stamps never enter a save.
var _total: int
var _previous: int

func anchor(now: int, device: int) -> void:
	_total = now
	_previous = device

func read(device: int) -> int:
	_total += device - _previous
	_previous = device
	return _total
