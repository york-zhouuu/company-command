extends RefCounted
## E1. The session outlives any display scene. Restores are assembled off to
## the side and only published once the save and all participants are ready.
var battle: String
var run: String
var clock
var world
var phase := "preparing"

func _identity() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

func _init(parts, initial: Dictionary, original: String = "") -> void:
	battle = _identity() if original.is_empty() else original
	run = _identity()
	clock = parts.clock(run)
	world = parts.world(run, initial)

func begin(device: int) -> bool:
	if phase != "preparing" or not clock.resume(run, device):
		return false
	phase = "running"
	return true

func advance(instance: String, device: int, consume: Callable, deadline: int = -1) -> void:
	if phase != "running" or instance != run:
		return
	var span: Dictionary = clock.sample(instance, device, deadline)
	if span.is_empty():
		return
	consume.call(span.start, span.end)
	world.advance(run, span.end)
	if clock.paused:
		phase = "finished"

func pause(instance: String) -> void:
	if instance == run and phase == "running":
		clock.freeze()
		phase = "paused"

func resume(instance: String, device: int) -> bool:
	if phase != "paused" or not clock.resume(instance, device):
		return false
	phase = "running"
	return true

func finish() -> void:
	clock.freeze()
	phase = "finished"

func restore_clock(state: Dictionary, device: int) -> bool:
	if phase != "preparing" or not clock.restore(state, device):
		return false
	phase = "paused" if clock.paused else "running"
	return true
