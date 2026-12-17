extends RefCounted
## Alternate X1 implementation. The current reading is relative to the
## beginning of the uninterrupted active interval, never the previous frame.
var _offset: int

func anchor(now: int, device: int) -> void:
	_offset = device - now

func read(device: int) -> int:
	return device - _offset
