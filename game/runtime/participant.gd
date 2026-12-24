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
var campaign_use := ""
var _import_origin := ""
var _prior_opening := false
var _empty_parts := []
var _evidence_cut := {}
var _evidence_own := {}

static func fragments(id: String, states: Dictionary) -> Dictionary:
	var own := {}
	for key in states:
		if key is String and key.get_slice(".",0)==id: own[key] = states[key]
	return own

func begin_evidence(point: Dictionary, own: Dictionary) -> void:
	_evidence_cut = point
	_evidence_own = own

func end_evidence() -> void:
	_evidence_cut = {}
	_evidence_own = {}

func at_evidence(point: Dictionary) -> bool:
	return not _evidence_cut.is_empty() and point == _evidence_cut

var _startup_mode: String
var startup_mode: String:
	get: return _startup_mode
	set(_value): push_error("startup_mode is fixed by X4")
var stage := "preparing"
var approvals := {}
var supplied := {}
var previous := {}

func attach(identity: Dictionary, work, imports: Dictionary, authorities: Dictionary, saved: Dictionary) -> void:
	run = identity.run
	battle = identity.battle
	branch = identity.branch
	source_branch = identity.source_branch
	restoring = identity.restoring
	campaign_use = identity.campaign_use
	_startup_mode = identity.mode
	_import_origin = identity.admission
	_prior_opening = identity.get("prior_opening",false)
	_empty_parts = identity.get("empty_parts",[])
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

# Used by owners whose authoritative stored fields did not change.
# Capability revisions still cross the same restore boundary.
func retained_fragments(own: Dictionary, receipt: Dictionary, _signed: bool) -> Dictionary:
	return {"fragments":own,"proof":receipt}

func opening_empty(_key: String, data: Dictionary) -> bool:
	return data == parts[_key].capture()

func restore_parts() -> String:
	for key in _empty_parts:
		if not parts.has(key) or previous.has(key) or not queue.matches_work(key,{}):
			return "unproven_empty/"+key
		previous[key] = parts[key].capture()
	for key in parts:
		if _prior_opening and (not queue.matches_work(key,{}) or not previous.get(key) is Dictionary or not opening_empty(key,previous[key])):
			return "opening_has_work/"+key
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
