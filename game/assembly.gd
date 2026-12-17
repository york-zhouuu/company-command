extends RefCounted
## One assembly point. Consumers only see clock spans and world operations.
const Clock = preload("res://core/clock.gd")
const World = preload("res://core/world.gd")
const Elapsed = preload("res://core/elapsed.gd")
const Intervals = preload("res://core/intervals.gd")
const Table = preload("res://core/table.gd")
const Streams = preload("res://core/streams.gd")

var time_source = Elapsed
var storage = Table

static func from_launch_options():
	var parts = new()
	var options = OS.get_cmdline_user_args()
	if "--interval-clock" in options:
		parts.time_source = Intervals
	if "--history-world" in options:
		parts.storage = Streams
	return parts

func clock(run: String):
	return Clock.new(run, time_source.new())

func world(run: String, initial: Dictionary):
	return World.new(run, initial, storage)
