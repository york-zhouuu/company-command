extends RefCounted
# The product changes the whole reader/writer cohort together after P8.
const WRITE_VERSION := 4

# Each row names exactly the owners changed from one supported release.
# All others must match the current manifest, including owners with converters.
const BEFORE_FLIGHT := ["H5"]
const BEFORE_INFERENCE := ["B1","B3","X3","H5"]
const PREDECESSORS := [BEFORE_FLIGHT,BEFORE_INFERENCE]

## Registration is checked before any participant receives a live port.
const REGISTERS := {
	"unit":"C2", "vehicles":"H3", "equipment":"E5", "people":"H4", "continuity":"C2",
}
const RECORD_VERSIONS := {"unit":1,"vehicles":3,"equipment":1,"people":1,"continuity":2}

## Trusted constructors only. Content and saved data cannot select code.
const BUILD = [
	preload("resources/entry.gd"),
	preload("scenario/entry.gd"),
	preload("structures/layout_entry.gd"),
	preload("structures/damage_entry.gd"),
	preload("world/entry.gd"),
	preload("spatial/entry.gd"),
	preload("traversal/entry.gd"),
	preload("people/entry.gd"),
	preload("people/stress_entry.gd"),
	preload("action/authority_entry.gd"),
	preload("action/reservation_entry.gd"),
	preload("perception/entry.gd"),
	preload("equipment/entry.gd"),
	preload("health/entry.gd"),
	preload("vehicles/entry.gd"),
	preload("projectiles/entry.gd"),
	preload("communication/entry.gd"),
	preload("action/entry.gd"),
	preload("memory/entry.gd"),
	preload("inference/entry.gd"),
	preload("command/assessment_entry.gd"),
	preload("command/orders_entry.gd"),
	preload("command/objectives_entry.gd"),
	preload("visibility/entry.gd"),
]
