extends RefCounted
## One live issue per synchronous call. A saved request cannot recreate a grant.
var _serial := 0
var _open := {}

func approve(reference: Dictionary, purpose: String):
	var active: Dictionary = _open.get(purpose, {})
	if active.is_empty() or reference != active.reference:
		return null
	return active.scope.duplicate(true)

func acquire(issue: Callable, purpose: String, scope: Dictionary):
	if not issue.is_valid() or _open.has(purpose):
		return null
	_serial += 1
	var reference := {"purpose": purpose, "serial": _serial}
	_open[purpose] = {"scope": scope, "reference": reference}
	var port = issue.call(reference)
	if port == null:
		_open.erase(purpose)
	return port

func release(purpose: String, port) -> void:
	_open.erase(purpose)
	port.revoke()

func close() -> void:
	_open.clear()
