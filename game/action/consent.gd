extends RefCounted
## D1 issues a non-transferable input at actor binding. No request may name its
## own signer or carry an "approved" boolean.
var _votes := {}
var _delegations := {}
var _facts
var _active: Callable

func _init(port, active: Callable) -> void:
	_facts = port
	_active = active

func bind_actor(actor: String) -> Callable:
	return _respond.bind(actor)

func _respond(slot: String, permit: String, holder: String, recipient: String, agree: bool, actor: String) -> String:
	if not _active.call() or not actor in [holder, recipient] or holder == recipient:
		return "not_authorized"
	var current: Dictionary = _facts.read(slot, ["reservation"])
	var grant: Dictionary = current.get("facts", {}).get("reservation", {})
	if grant.get("token") != permit or grant.holder != holder or grant.until < _facts.cursor().at:
		return "obsolete"
	var key := JSON.stringify([slot, permit, holder, recipient])
	if not _votes.has(key):
		_votes[key] = {}
	if agree:
		_votes[key][actor] = _facts.cursor().seq
	else:
		_votes[key].erase(actor)
	return "recorded"

func contribute(job: Dictionary, grant: Dictionary, point: Dictionary):
	var input: Dictionary = job.data
	var key := JSON.stringify([input.slot, grant.token, grant.holder, input.actor])
	var consent: Dictionary = _votes.get(key, {})
	if not grant.order.is_empty() or not grant.personal or grant.holder == input.actor:
		return null
	var proof = _facts.begin(job.id, input.slot, "transfer_consent", point)
	for actor in [grant.holder, input.actor]:
		if not consent.has(actor):
			return null
		var duty: Dictionary = proof.read(actor, ["duties"])
		if not duty.has("duties"):
			return null
		for promise in duty.duties:
			if promise.get("exclusive", false) or promise.get("resource") == input.slot:
				return null
		proof.cause(consent[actor])
	proof.require("D2")
	return proof

# Only an E1-bound decision owner receives this input. A proposal naming
# an actor cannot issue advance permission on the actor's behalf.
func bind_delegation(actor: String) -> Callable:
	return _delegate.bind(actor)

func _delegate(action: String, revision: int, limits: Dictionary, advance: Dictionary, until: int, actor: String) -> String:
	if not _active.call() or not _facts.read(actor, ["identity"]).has("facts") or action.is_empty():
		return "unavailable"
	var key := JSON.stringify([actor, action])
	if revision <= _delegations.get(key, {}).get("revision", -1):
		return "obsolete"
	if not preload("../world/contract.gd").plain([limits, advance]):
		return "invalid_request"
	var scope := limits.duplicate(true)
	scope.erase("advance")
	if not advance.is_empty():
		if until < _facts.cursor().at or not advance.get("rooms") is Array or not advance.has("risk") or not advance.has("delay"):
			return "invalid_request"
		scope.advance = advance.duplicate(true)
		scope.advance.by_agent = true
	_delegations[key] = {"revision": revision, "until": until, "scope": scope}
	return "recorded"

func authorized_scope(actor: String, action: String, choice: Dictionary, through: int) -> Dictionary:
	var base: Dictionary = choice.get("scope", {}).duplicate(true)
	base.erase("advance")
	var record: Dictionary = _delegations.get(JSON.stringify([actor, action]), {})
	if record.is_empty() or through > record.until or record.revision != choice.get("delegation"):
		return base
	var selected: Dictionary = record.scope.duplicate(true)
	selected.erase("advance")
	return record.scope.duplicate(true) if selected == base else base

func capture() -> Dictionary:
	return {"votes": _votes.duplicate(true), "delegations": _delegations.duplicate(true)}

func restore(state: Dictionary) -> bool:
	if not state.get("votes") is Dictionary or not state.get("delegations") is Dictionary:
		return false
	_votes = state.votes.duplicate(true)
	_delegations = state.delegations.duplicate(true)
	return true
