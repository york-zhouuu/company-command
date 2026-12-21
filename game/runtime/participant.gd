extends RefCounted
## Private to one owner. Imports are operations with the caller already selected.
var ports := {}
var parts := {}
var queue
var run: String
var battle: String
var branch: String
var source_branch: String
var restoring := false
var stage := "preparing"
var approvals := {}
var supplied := {}
var sealed_info := {}
var previous := {}

func attach(identity: Dictionary, work, imports: Dictionary, authorities: Dictionary, saved: Dictionary) -> void:
	run = identity.run
	battle = identity.battle
	branch = identity.branch
	source_branch = identity.source_branch
	restoring = identity.restoring
	queue = work
	ports = imports
	approvals = authorities
	previous = saved

func take(key: String, args: Array = []):
	return ports[key].callv(args)

func begin(_content: Dictionary, _storage) -> String:
	return ""

func progress(_amount: int) -> String:
	return ""

func deploy(_plan: Dictionary) -> String:
	return ""

func mount(_content: Dictionary) -> String:
	return ""

func ready() -> String:
	return ""

func phase(next: String) -> void:
	stage = next

func running() -> bool:
	return stage == "running"

func restore_defaults(keys: Array) -> void:
	for key in parts:
		if key in keys and not previous.has(key):
			previous[key] = parts[key].capture()

func restore_parts() -> String:
	for key in parts:
		if not previous.get(key) is Dictionary or not parts[key].restore(previous[key]):
			return "restore/" + key
	previous.clear()
	return ""

func proof(_saved: Dictionary) -> Dictionary:
	return {}

func reconcile(_records: Dictionary, _point: Dictionary) -> String:
	return ""

func capture() -> Dictionary:
	var data := {}
	for key in parts:
		data[key] = parts[key].capture()
	return data

func collect() -> void:
	pass

func close() -> void:
	var names := parts.keys()
	names.reverse()
	for key in names:
		if parts[key].has_method("close"):
			parts[key].close()
	parts.clear()
	ports.clear()
	approvals.clear()
	queue = null
