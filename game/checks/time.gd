extends SceneTree
const Session = preload("res://core/session.gd")
const Assembly = preload("res://assembly.gd")
const SECOND = 1000000
var spans := []

func collect(a: int, b: int) -> void:
	spans.append([a,b])

func _initialize() -> void:
	call_deferred("exercise")

func exercise() -> void:
	var parts = Assembly.new()
	var s = Session.new(parts, {"entry": {"clear": true}})
	s.advance(s.run, SECOND, collect)
	assert(s.clock.now == 0 and spans.is_empty())
	assert(s.begin(2 * SECOND))
	var first_view = Control.new()
	root.add_child(first_view)
	first_view.set_meta("battle", s.battle)
	s.advance(s.run, 3 * SECOND, collect)
	var second_view = Control.new()
	root.add_child(second_view)
	second_view.set_meta("battle", s.battle)
	assert(second_view.get_meta("battle") == first_view.get_meta("battle"))
	first_view.free()
	second_view.free()
	s.advance(s.run, 3 * SECOND, collect)
	s.advance(s.run, SECOND, collect)
	assert(spans == [[0, SECOND]])
	s.pause(s.run)
	s.advance(s.run, 33 * SECOND, collect)
	assert(s.clock.now == SECOND)
	var saved = s.clock.save()
	var loaded = Session.new(parts, {}, s.battle)
	assert(loaded.battle == s.battle and loaded.run != s.run)
	assert(loaded.restore_clock(saved, 50))
	assert(loaded.phase == "paused" and not loaded.resume(s.run, SECOND))
	assert(loaded.resume(loaded.run, 51))
	loaded.advance(s.run, 100 * SECOND, collect)
	assert(loaded.clock.now == SECOND)
	for interval in [100000, 50000, 850000]:
		loaded.advance(loaded.run, loaded.clock.now - SECOND + 51 + interval, collect)
	assert(loaded.clock.now == 2 * SECOND)
	assert(s.resume(s.run, 33 * SECOND))
	s.advance(s.run, 34 * SECOND, collect)
	assert(s.clock.now == loaded.clock.now)
	for i in 5:
		s.pause(s.run)
		assert(s.resume(s.run, (35 + i) * SECOND))
	assert(s.clock.now == 2 * SECOND)
	var other = Session.new(parts, {})
	assert(other.battle != s.battle and other.run != s.run)
	s.advance(s.run, 50 * SECOND, collect, 3 * SECOND)
	assert(s.phase == "finished" and s.clock.now == 3 * SECOND)
	print("PASS prepare / display replacement / pause x6 / reload / restart / refresh partition")
	quit()
