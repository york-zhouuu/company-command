extends RefCounted
# The product changes the whole reader/writer cohort together after P8.
const WRITE_VERSION := 4
# Device owners are outside the persisted cohort.
# The future personnel page is not loaded by the assembly.
const MANAGEMENT_PAGE := "res://client/personnel.gd"
const CLIENT_NEEDS := {"G1":["X3.device_status","X3.remote_policy"],"G2":["G6.scene","X3.device_status"]}

# The explicit edges first restore the pre-qualification cohort, then
# publish certified qualifications on the checked candidate.
const BEFORE_QUALIFICATIONS := ["C2","D1","E3","D5","B1","B3","D3","D4","E5"]
const BEFORE_FLIGHT := ["H5"]
const BEFORE_INFERENCE := ["B1","B3","X3","H5"]
const BEFORE_DECISION_RESTORE := ["X3"]
const BEFORE_DUAL := ["X3"]
const BEFORE_FIELD_WORK := ["D1","D2","E3","H1","H2"]
const PREDECESSORS := [
	[BEFORE_FIELD_WORK],
	[BEFORE_DUAL,BEFORE_FIELD_WORK],
	[BEFORE_DECISION_RESTORE,BEFORE_DUAL,BEFORE_FIELD_WORK],
	[BEFORE_QUALIFICATIONS,BEFORE_DECISION_RESTORE,BEFORE_DUAL,BEFORE_FIELD_WORK],
	[BEFORE_FLIGHT,BEFORE_QUALIFICATIONS,BEFORE_DECISION_RESTORE,BEFORE_DUAL,BEFORE_FIELD_WORK],
	[BEFORE_INFERENCE,BEFORE_QUALIFICATIONS,BEFORE_DECISION_RESTORE,BEFORE_DUAL,BEFORE_FIELD_WORK],
]
const UNSIGNED_PREDECESSOR := [BEFORE_INFERENCE,BEFORE_QUALIFICATIONS,BEFORE_DECISION_RESTORE,BEFORE_DUAL,BEFORE_FIELD_WORK]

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
