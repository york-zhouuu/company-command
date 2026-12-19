extends RefCounted
## One assembly point. Consumers only see clock spans and world operations.
const Clock = preload("res://core/clock.gd")
const World = preload("res://core/world.gd")
const Elapsed = preload("res://core/elapsed.gd")
const Intervals = preload("res://core/intervals.gd")
const Table = preload("res://core/table.gd")
const Streams = preload("res://core/streams.gd")
const Perception = preload("res://cognition/perception.gd")
const Memory = preload("res://cognition/memory.gd")

var strategy = preload("res://bridges/policy.gd")
var on_choice: Callable
var exercise := {}
var time_source = Elapsed
var storage = Table
var perception_provider = Perception
var memory_provider = Memory
var local_sight := true
var indexed_memory := true

static func from_launch_options():
	var parts = new()
	var options = OS.get_cmdline_user_args()
	if "--interval-clock" in options:
		parts.time_source = Intervals
	if "--history-world" in options:
		parts.storage = Streams
	parts.local_sight = "--full-sight" not in options
	parts.indexed_memory = "--scan-memory" not in options
	return parts

func perception(run: String, ids: Array):
	var observer = perception_provider.new(run,ids)
	observer.local = local_sight
	return observer

func memory(ids: Array):
	var ledger = memory_provider.new(ids)
	ledger.indexed = indexed_memory
	return ledger

func clock(run: String):
	return Clock.new(run, time_source.new())

func world(run: String, initial: Dictionary):
	return World.new(run, initial, storage)

# The battle keeps its consumers when either provider changes.
var delivery_provider = preload("res://communication/delivery.gd")
var knowledge_provider = preload("res://communication/knowledge.gd")

var passage_provider=preload("res://action/passage.gd")

# Map decision purpose to a nonblocking adapter. Empty means local exercise.
var decision_ports:Dictionary={}
