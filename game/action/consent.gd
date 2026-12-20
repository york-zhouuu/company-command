extends RefCounted
## D1 issues a non-transferable input at actor binding. No request may name its
## own signer or carry an "approved" boolean.
var _votes := {}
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

func capture() -> Dictionary:
	return _votes.duplicate(true)

func restore(state: Dictionary) -> bool:
	_votes = state.duplicate(true)
	return true
